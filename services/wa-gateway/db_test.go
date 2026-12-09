package main

import (
	"context"
	"database/sql"
	"fmt"
	"math/rand/v2"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/stdlib"
	"go.mau.fi/whatsmeow/store/sqlstore"
	"go.mau.fi/whatsmeow/types"
)

// testDatabaseURL returns TEST_DATABASE_URL or skips the test.
func testDatabaseURL(t *testing.T) string {
	t.Helper()
	u := os.Getenv("TEST_DATABASE_URL")
	if u == "" {
		t.Skip("TEST_DATABASE_URL not set; skipping database test")
	}
	return u
}

func uniqueDBName() string {
	return fmt.Sprintf("wa_gw_test_%d_%d", time.Now().UnixNano(), rand.IntN(1_000_000))
}

// dropDatabaseLater drops the named database when the test ends.
func dropDatabaseLater(t *testing.T, baseURL, name string) {
	t.Cleanup(func() {
		cfg, err := pgx.ParseConfig(baseURL)
		if err != nil {
			t.Errorf("parse url: %v", err)
			return
		}
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		conn, err := pgx.ConnectConfig(ctx, cfg)
		if err != nil {
			t.Errorf("drop %s: %v", name, err)
			return
		}
		defer conn.Close(ctx)
		if _, err := conn.Exec(ctx, "DROP DATABASE IF EXISTS "+pgx.Identifier{name}.Sanitize()+" WITH (FORCE)"); err != nil {
			t.Errorf("drop %s: %v", name, err)
		}
	})
}

// testDatabase creates an isolated database with the gateway tables; it is dropped after the test.
func testDatabase(t *testing.T) *sql.DB {
	t.Helper()
	base := testDatabaseURL(t)
	cfg, err := pgx.ParseConfig(base)
	if err != nil {
		t.Fatal(err)
	}
	ctx := context.Background()
	name := uniqueDBName()
	conn, err := pgx.ConnectConfig(ctx, cfg)
	if err != nil {
		t.Fatalf("connect TEST_DATABASE_URL: %v", err)
	}
	_, err = conn.Exec(ctx, "CREATE DATABASE "+pgx.Identifier{name}.Sanitize())
	_ = conn.Close(ctx)
	if err != nil {
		t.Fatal(err)
	}
	dropDatabaseLater(t, base, name)
	dbCfg := cfg.Copy()
	dbCfg.Database = name
	db := stdlib.OpenDB(*dbCfg)
	t.Cleanup(func() { _ = db.Close() })
	if err := migrateApp(ctx, db); err != nil {
		t.Fatal(err)
	}
	return db
}

func TestOpenDatabaseCreatesMissingDatabase(t *testing.T) {
	base := testDatabaseURL(t)
	u, err := url.Parse(base)
	if err != nil {
		t.Fatal(err)
	}
	name := uniqueDBName()
	u.Path = "/" + name
	dropDatabaseLater(t, base, name)

	ctx := context.Background()
	db, err := openDatabase(ctx, u.String())
	if err != nil {
		t.Fatalf("openDatabase: %v", err)
	}
	defer func() { _ = db.Close() }()
	var current string
	if err := db.QueryRowContext(ctx, `SELECT current_database()`).Scan(&current); err != nil || current != name {
		t.Fatalf("current_database = %q, %v", current, err)
	}
	// whatsmeow's schema and ours both install on it, twice (restart).
	for i := 0; i < 2; i++ {
		container := sqlstore.NewWithDB(db, "postgres", nil)
		if err := container.Upgrade(ctx); err != nil {
			t.Fatalf("whatsmeow upgrade: %v", err)
		}
		if err := migrateApp(ctx, db); err != nil {
			t.Fatal(err)
		}
		f := &waFactory{container: container}
		jids, err := f.DeviceJIDs(ctx)
		if err != nil || len(jids) != 0 {
			t.Fatalf("devices = %v, %v", jids, err)
		}
		cli, err := f.NewClient(ctx, "s1", types.EmptyJID, clientHooks{})
		if err != nil || !cli.OwnJID().IsEmpty() || cli.IsLoggedIn() {
			t.Fatalf("new unpaired client: %v", err)
		}
		if _, err := f.NewClient(ctx, "s1", types.NewADJID("6285000000001", 0, 3), clientHooks{}); err != errDeviceNotFound {
			t.Fatalf("missing device: err = %v", err)
		}
		if err := f.DeleteDevice(ctx, types.NewADJID("6285000000001", 0, 3)); err != nil {
			t.Fatalf("delete missing device: %v", err)
		}
	}
	// Opening an existing database does not try to create it again.
	db2, err := openDatabase(ctx, u.String())
	if err != nil {
		t.Fatal(err)
	}
	_ = db2.Close()
}

func TestPgStoreRoundTrip(t *testing.T) {
	db := testDatabase(t)
	st := &pgStore{db: db}
	ctx := context.Background()

	// sessions
	if err := st.UpsertSession(ctx, "s1", "6285000000001"); err != nil {
		t.Fatal(err)
	}
	if err := st.UpsertSession(ctx, "s1", "6285000000002"); err != nil {
		t.Fatal(err)
	}
	if err := st.SetSessionJID(ctx, "s1", "6285000000002:3@s.whatsapp.net"); err != nil {
		t.Fatal(err)
	}
	if err := st.SetSessionError(ctx, "s1", errQRTimeout); err != nil {
		t.Fatal(err)
	}
	_ = st.UpsertSession(ctx, "s2", "6285000000009")
	rows, err := st.LoadSessions(ctx)
	if err != nil || len(rows) != 2 {
		t.Fatalf("rows = %+v, %v", rows, err)
	}
	if r := rows[0]; r.ID != "s1" || r.JID != "6285000000002:3@s.whatsapp.net" || r.ExpectedPhone != "6285000000002" || r.LastError != errQRTimeout {
		t.Fatalf("s1 = %+v", r)
	}
	_ = st.SetSessionJID(ctx, "s1", "")
	_ = st.SetSessionError(ctx, "s1", "")
	var jid, lastErr sql.NullString
	_ = db.QueryRow(`SELECT jid, last_error FROM gw_sessions WHERE id = 's1'`).Scan(&jid, &lastErr)
	if jid.Valid || lastErr.Valid {
		t.Fatalf("cleared values stored as %v / %v, want NULL", jid, lastErr)
	}

	// chats / reply window
	now := time.Now()
	if err := st.TouchChats(ctx, "s1", []string{"6281234567890@s.whatsapp.net", "123@lid"}, now.Add(-time.Hour)); err != nil {
		t.Fatal(err)
	}
	_ = st.TouchChats(ctx, "s1", []string{"123@lid"}, now.Add(-3*time.Hour)) // never moves backwards
	for _, tc := range []struct {
		jids []string
		ok   bool
	}{
		{[]string{"123@lid"}, true},
		{[]string{"999@s.whatsapp.net", "6281234567890@s.whatsapp.net"}, true},
		{[]string{"999@s.whatsapp.net"}, false},
		{nil, false},
	} {
		got, err := st.InWindow(ctx, "s1", tc.jids, now.Add(-2*time.Hour))
		if err != nil || got != tc.ok {
			t.Fatalf("InWindow(%v) = %v, %v", tc.jids, got, err)
		}
	}
	if ok, _ := st.InWindow(ctx, "s2", []string{"123@lid"}, now.Add(-2*time.Hour)); ok {
		t.Fatal("window leaked across sessions")
	}
	if ok, _ := st.InWindow(ctx, "s1", []string{"123@lid"}, now.Add(-30*time.Minute)); ok {
		t.Fatal("stale inbound counted")
	}

	// media
	m := mediaRow{SessionID: "s1", MessageID: "M1", Raw: []byte{1, 2, 3}, MimeType: "image/jpeg", FileName: "M1.jpg"}
	if err := st.PutMedia(ctx, m); err != nil {
		t.Fatal(err)
	}
	if err := st.PutMedia(ctx, m); err != nil { // duplicate delivery
		t.Fatal(err)
	}
	got, ok, err := st.GetMedia(ctx, "s1", "M1")
	if err != nil || !ok || string(got.Raw) != "\x01\x02\x03" || got.MimeType != "image/jpeg" || got.FileName != "M1.jpg" {
		t.Fatalf("media = %+v, %v, %v", got, ok, err)
	}
	if _, ok, _ := st.GetMedia(ctx, "s2", "M1"); ok {
		t.Fatal("media leaked across sessions")
	}

	// outbox
	id1, _ := st.EnqueueOutbox(ctx, "s1", []byte("a"), now)
	_, _ = st.EnqueueOutbox(ctx, "s1", []byte("b"), now)
	_, _ = st.EnqueueOutbox(ctx, "s2", []byte("c"), now)
	head, ok, err := st.HeadOutbox(ctx, "s1")
	if err != nil || !ok || head.ID != id1 || string(head.Payload) != "a" || head.Attempts != 0 {
		t.Fatalf("head = %+v, %v, %v", head, ok, err)
	}
	if err := st.RescheduleOutbox(ctx, id1, 3, now.Add(time.Minute)); err != nil {
		t.Fatal(err)
	}
	head, _, _ = st.HeadOutbox(ctx, "s1")
	if head.Attempts != 3 || head.NextAttemptAt.Sub(now.Add(time.Minute)).Abs() > time.Millisecond {
		t.Fatalf("rescheduled head = %+v", head)
	}
	sessions, _ := st.OutboxSessions(ctx)
	if len(sessions) != 2 {
		t.Fatalf("outbox sessions = %v", sessions)
	}
	_ = st.DeleteOutbox(ctx, id1)
	if head, _, _ = st.HeadOutbox(ctx, "s1"); string(head.Payload) != "b" {
		t.Fatalf("head after delete = %s", head.Payload)
	}

	// cleanup
	_, _ = db.Exec(`UPDATE gw_media SET created_at = now() - interval '8 days'`)
	_, _ = db.Exec(`INSERT INTO gw_chats (session_id, chat_jid, last_inbound_at) VALUES ('s1', 'old@lid', now() - interval '3 days')`)
	if err := st.Cleanup(ctx, time.Now()); err != nil {
		t.Fatal(err)
	}
	var mediaLeft, oldChats, freshChats int
	_ = db.QueryRow(`SELECT count(*) FROM gw_media`).Scan(&mediaLeft)
	_ = db.QueryRow(`SELECT count(*) FROM gw_chats WHERE chat_jid = 'old@lid'`).Scan(&oldChats)
	_ = db.QueryRow(`SELECT count(*) FROM gw_chats WHERE chat_jid = '123@lid'`).Scan(&freshChats)
	if mediaLeft != 0 || oldChats != 0 || freshChats != 1 {
		t.Fatalf("after cleanup: media %d, old chats %d, fresh chats %d", mediaLeft, oldChats, freshChats)
	}

	// delete everything of one session
	if err := st.DeleteSession(ctx, "s1"); err != nil {
		t.Fatal(err)
	}
	for table, want := range map[string]int{"gw_sessions": 1, "gw_chats": 0, "gw_outbox": 1} {
		var n int
		_ = db.QueryRow(`SELECT count(*) FROM ` + table).Scan(&n)
		if n != want {
			t.Fatalf("%s rows = %d, want %d", table, n, want)
		}
	}
}

// TestOpenDatabaseTakesPasswordFromPGPASSWORD: compose passes DATABASE_URL
// without a password plus PGPASSWORD, so the password never has to be URL-safe.
// Both the main connection and the maintenance connection that creates the
// database must use it.
func TestOpenDatabaseTakesPasswordFromPGPASSWORD(t *testing.T) {
	base := testDatabaseURL(t)
	cfg, err := pgx.ParseConfig(base)
	if err != nil {
		t.Fatal(err)
	}
	ctx := context.Background()
	admin, err := pgx.ConnectConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = admin.Close(ctx) }()

	role := fmt.Sprintf("wa_gw_pw_%d", rand.IntN(1_000_000_000))
	password := `p/a#s%s@w o:r?d&'x"y\z %41`
	quoted := "'" + strings.ReplaceAll(password, "'", "''") + "'"
	if _, err := admin.Exec(ctx, "CREATE ROLE "+pgx.Identifier{role}.Sanitize()+" LOGIN CREATEDB PASSWORD "+quoted); err != nil {
		t.Skipf("cannot create a test role: %v", err)
	}
	t.Cleanup(func() { // registered first, runs last: after the database is dropped
		c, err := pgx.ConnectConfig(context.Background(), cfg)
		if err == nil {
			_, _ = c.Exec(context.Background(), "DROP ROLE IF EXISTS "+pgx.Identifier{role}.Sanitize())
			_ = c.Close(context.Background())
		}
	})
	name := uniqueDBName()
	dropDatabaseLater(t, base, name)

	target := (&url.URL{
		Scheme:   "postgres",
		User:     url.User(role), // no password in the URL
		Host:     fmt.Sprintf("%s:%d", cfg.Host, cfg.Port),
		Path:     "/" + name,
		RawQuery: "sslmode=disable",
	}).String()

	t.Setenv("PGPASSWORD", "not-the-password")
	if db, err := openDatabase(ctx, target); err == nil {
		_ = db.Close()
		t.Skip("the TEST_DATABASE_URL server does not check passwords; PGPASSWORD handling cannot be verified")
	}

	t.Setenv("PGPASSWORD", password)
	db, err := openDatabase(ctx, target) // the database is missing: exercises the CREATE DATABASE path
	if err != nil {
		t.Fatalf("openDatabase with PGPASSWORD: %v", err)
	}
	defer func() { _ = db.Close() }()
	var user, current string
	if err := db.QueryRowContext(ctx, `SELECT current_user, current_database()`).Scan(&user, &current); err != nil {
		t.Fatal(err)
	}
	if user != role || current != name {
		t.Fatalf("connected as %s to %s, want %s to %s", user, current, role, name)
	}
	if err := migrateApp(ctx, db); err != nil {
		t.Fatalf("migrate as the new role: %v", err)
	}
}
