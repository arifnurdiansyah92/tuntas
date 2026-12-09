package main

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/stdlib"
)

const (
	sqlstateInvalidCatalogName = "3D000" // database does not exist
	sqlstateDuplicateDatabase  = "42P04"

	mediaRetention = 7 * 24 * time.Hour
	chatRetention  = 2 * 24 * time.Hour
)

// openDatabase connects to databaseURL. When the server reports that the
// database does not exist, it is created through the "postgres" maintenance
// database on the same server and the connection is retried.
//
// pgx fills settings missing from the URL from the PG* environment, so the
// password can come from PGPASSWORD and never has to be URL-encoded. Both the
// main and the maintenance connection derive from the same parsed config.
func openDatabase(ctx context.Context, databaseURL string) (*sql.DB, error) {
	cfg, err := pgx.ParseConfig(databaseURL)
	if err != nil {
		return nil, fmt.Errorf("parse DATABASE_URL: %w", err)
	}
	db, err := pingDB(ctx, cfg)
	if err == nil {
		return db, nil
	}
	if !hasSQLState(err, sqlstateInvalidCatalogName) {
		return nil, err
	}
	if err := createDatabase(ctx, cfg); err != nil {
		return nil, err
	}
	return pingDB(ctx, cfg)
}

func pingDB(ctx context.Context, cfg *pgx.ConnConfig) (*sql.DB, error) {
	db := stdlib.OpenDB(*cfg)
	db.SetMaxOpenConns(16)
	db.SetMaxIdleConns(4)
	db.SetConnMaxIdleTime(5 * time.Minute)
	if err := db.PingContext(ctx); err != nil {
		_ = db.Close()
		return nil, err
	}
	return db, nil
}

func createDatabase(ctx context.Context, cfg *pgx.ConnConfig) error {
	admin := cfg.Copy()
	admin.Database = "postgres"
	conn, err := pgx.ConnectConfig(ctx, admin)
	if err != nil {
		return fmt.Errorf("connect to maintenance database: %w", err)
	}
	defer conn.Close(context.WithoutCancel(ctx))
	_, err = conn.Exec(ctx, "CREATE DATABASE "+pgx.Identifier{cfg.Database}.Sanitize())
	if err != nil && !hasSQLState(err, sqlstateDuplicateDatabase) {
		return fmt.Errorf("create database %q: %w", cfg.Database, err)
	}
	return nil
}

func hasSQLState(err error, code string) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == code
}

var appSchema = []string{
	`CREATE TABLE IF NOT EXISTS gw_sessions (
		id             text PRIMARY KEY,
		jid            text,
		expected_phone text NOT NULL DEFAULT '',
		last_error     text,
		created_at     timestamptz NOT NULL DEFAULT now(),
		updated_at     timestamptz NOT NULL DEFAULT now()
	)`,
	`CREATE TABLE IF NOT EXISTS gw_chats (
		session_id      text NOT NULL,
		chat_jid        text NOT NULL,
		last_inbound_at timestamptz NOT NULL,
		PRIMARY KEY (session_id, chat_jid)
	)`,
	`CREATE INDEX IF NOT EXISTS gw_chats_last_inbound_at_idx ON gw_chats (last_inbound_at)`,
	`CREATE TABLE IF NOT EXISTS gw_media (
		session_id text NOT NULL,
		message_id text NOT NULL,
		raw        bytea NOT NULL,
		mime_type  text NOT NULL DEFAULT '',
		file_name  text NOT NULL DEFAULT '',
		created_at timestamptz NOT NULL DEFAULT now(),
		PRIMARY KEY (session_id, message_id)
	)`,
	`CREATE INDEX IF NOT EXISTS gw_media_created_at_idx ON gw_media (created_at)`,
	`CREATE TABLE IF NOT EXISTS gw_outbox (
		id              bigserial PRIMARY KEY,
		session_id      text NOT NULL,
		payload         bytea NOT NULL,
		attempts        integer NOT NULL DEFAULT 0,
		next_attempt_at timestamptz NOT NULL DEFAULT now(),
		created_at      timestamptz NOT NULL DEFAULT now()
	)`,
	`CREATE INDEX IF NOT EXISTS gw_outbox_session_id_idx ON gw_outbox (session_id, id)`,
}

// migrateApp creates the gateway's own tables (whatsmeow manages its own).
func migrateApp(ctx context.Context, db *sql.DB) error {
	for _, stmt := range appSchema {
		if _, err := db.ExecContext(ctx, stmt); err != nil {
			return fmt.Errorf("migrate gateway tables: %w", err)
		}
	}
	return nil
}

// pgStore implements sessionStore and outboxStore on Postgres.
type pgStore struct {
	db *sql.DB
}

func (s *pgStore) UpsertSession(ctx context.Context, id, expectedPhone string) error {
	_, err := s.db.ExecContext(ctx, `
		INSERT INTO gw_sessions (id, expected_phone) VALUES ($1, $2)
		ON CONFLICT (id) DO UPDATE SET expected_phone = EXCLUDED.expected_phone, updated_at = now()`,
		id, expectedPhone)
	return err
}

func (s *pgStore) LoadSessions(ctx context.Context) ([]sessionRow, error) {
	rows, err := s.db.QueryContext(ctx, `
		SELECT id, COALESCE(jid, ''), expected_phone, COALESCE(last_error, '')
		FROM gw_sessions ORDER BY created_at, id`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []sessionRow
	for rows.Next() {
		var r sessionRow
		if err := rows.Scan(&r.ID, &r.JID, &r.ExpectedPhone, &r.LastError); err != nil {
			return nil, err
		}
		out = append(out, r)
	}
	return out, rows.Err()
}

func (s *pgStore) SetSessionJID(ctx context.Context, id, jid string) error {
	_, err := s.db.ExecContext(ctx,
		`UPDATE gw_sessions SET jid = NULLIF($2, ''), updated_at = now() WHERE id = $1`, id, jid)
	return err
}

func (s *pgStore) SetSessionError(ctx context.Context, id, code string) error {
	_, err := s.db.ExecContext(ctx,
		`UPDATE gw_sessions SET last_error = NULLIF($2, ''), updated_at = now() WHERE id = $1`, id, code)
	return err
}

// DeleteSession removes every row that belongs to the session.
func (s *pgStore) DeleteSession(ctx context.Context, id string) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback() }()
	for _, table := range []string{"gw_outbox", "gw_media", "gw_chats"} {
		if _, err := tx.ExecContext(ctx, `DELETE FROM `+table+` WHERE session_id = $1`, id); err != nil {
			return err
		}
	}
	if _, err := tx.ExecContext(ctx, `DELETE FROM gw_sessions WHERE id = $1`, id); err != nil {
		return err
	}
	return tx.Commit()
}

func (s *pgStore) TouchChats(ctx context.Context, sessionID string, jids []string, at time.Time) error {
	for _, jid := range jids {
		_, err := s.db.ExecContext(ctx, `
			INSERT INTO gw_chats (session_id, chat_jid, last_inbound_at) VALUES ($1, $2, $3)
			ON CONFLICT (session_id, chat_jid)
			DO UPDATE SET last_inbound_at = GREATEST(gw_chats.last_inbound_at, EXCLUDED.last_inbound_at)`,
			sessionID, jid, at)
		if err != nil {
			return err
		}
	}
	return nil
}

func (s *pgStore) InWindow(ctx context.Context, sessionID string, jids []string, since time.Time) (bool, error) {
	if len(jids) == 0 {
		return false, nil
	}
	var ok bool
	err := s.db.QueryRowContext(ctx, `
		SELECT EXISTS (
			SELECT 1 FROM gw_chats
			WHERE session_id = $1 AND chat_jid = ANY($2) AND last_inbound_at >= $3
		)`, sessionID, jids, since).Scan(&ok)
	return ok, err
}

func (s *pgStore) PutMedia(ctx context.Context, m mediaRow) error {
	_, err := s.db.ExecContext(ctx, `
		INSERT INTO gw_media (session_id, message_id, raw, mime_type, file_name) VALUES ($1, $2, $3, $4, $5)
		ON CONFLICT (session_id, message_id) DO NOTHING`,
		m.SessionID, m.MessageID, m.Raw, m.MimeType, m.FileName)
	return err
}

func (s *pgStore) GetMedia(ctx context.Context, sessionID, messageID string) (mediaRow, bool, error) {
	m := mediaRow{SessionID: sessionID, MessageID: messageID}
	err := s.db.QueryRowContext(ctx,
		`SELECT raw, mime_type, file_name FROM gw_media WHERE session_id = $1 AND message_id = $2`,
		sessionID, messageID).Scan(&m.Raw, &m.MimeType, &m.FileName)
	if errors.Is(err, sql.ErrNoRows) {
		return mediaRow{}, false, nil
	}
	if err != nil {
		return mediaRow{}, false, err
	}
	return m, true, nil
}

// Cleanup drops media rows older than 7 days and chat-window rows older than 2 days.
func (s *pgStore) Cleanup(ctx context.Context, now time.Time) error {
	if _, err := s.db.ExecContext(ctx, `DELETE FROM gw_media WHERE created_at < $1`, now.Add(-mediaRetention)); err != nil {
		return err
	}
	_, err := s.db.ExecContext(ctx, `DELETE FROM gw_chats WHERE last_inbound_at < $1`, now.Add(-chatRetention))
	return err
}

func (s *pgStore) EnqueueOutbox(ctx context.Context, sessionID string, payload []byte, at time.Time) (int64, error) {
	var id int64
	err := s.db.QueryRowContext(ctx, `
		INSERT INTO gw_outbox (session_id, payload, next_attempt_at, created_at) VALUES ($1, $2, $3, $3)
		RETURNING id`, sessionID, payload, at).Scan(&id)
	return id, err
}

func (s *pgStore) HeadOutbox(ctx context.Context, sessionID string) (outboxRow, bool, error) {
	var r outboxRow
	err := s.db.QueryRowContext(ctx, `
		SELECT id, session_id, payload, attempts, next_attempt_at, created_at
		FROM gw_outbox WHERE session_id = $1 ORDER BY id LIMIT 1`, sessionID).
		Scan(&r.ID, &r.SessionID, &r.Payload, &r.Attempts, &r.NextAttemptAt, &r.CreatedAt)
	if errors.Is(err, sql.ErrNoRows) {
		return outboxRow{}, false, nil
	}
	if err != nil {
		return outboxRow{}, false, err
	}
	return r, true, nil
}

func (s *pgStore) DeleteOutbox(ctx context.Context, id int64) error {
	_, err := s.db.ExecContext(ctx, `DELETE FROM gw_outbox WHERE id = $1`, id)
	return err
}

func (s *pgStore) RescheduleOutbox(ctx context.Context, id int64, attempts int, next time.Time) error {
	_, err := s.db.ExecContext(ctx,
		`UPDATE gw_outbox SET attempts = $2, next_attempt_at = $3 WHERE id = $1`, id, attempts, next)
	return err
}

func (s *pgStore) OutboxSessions(ctx context.Context) ([]string, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT DISTINCT session_id FROM gw_outbox`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		out = append(out, id)
	}
	return out, rows.Err()
}
