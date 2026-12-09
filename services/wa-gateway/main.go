// Command wa-gateway links WhatsApp numbers to Tuntas inboxes as WhatsApp
// "linked devices" (whatsmeow), one session per inbox. Rails drives it over an
// internal HTTP API and receives signed webhooks back.
package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"go.mau.fi/whatsmeow/proto/waCompanionReg"
	"go.mau.fi/whatsmeow/store"
	"go.mau.fi/whatsmeow/store/sqlstore"
	waLog "go.mau.fi/whatsmeow/util/log"
	"google.golang.org/protobuf/proto"
)

func main() {
	slog.SetDefault(slog.New(slog.NewTextHandler(os.Stdout, &slog.HandlerOptions{Level: slog.LevelInfo})))
	cfg, err := loadConfig(os.Getenv)
	if err != nil {
		slog.Error("invalid configuration", "err", err)
		os.Exit(1)
	}
	if err := run(cfg); err != nil {
		slog.Error("wa-gateway failed", "err", err)
		os.Exit(1)
	}
}

func run(cfg Config) error {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	startCtx, cancelStart := context.WithTimeout(ctx, time.Minute)
	defer cancelStart()

	db, err := openDatabase(startCtx, cfg.DatabaseURL)
	if err != nil {
		return fmt.Errorf("open database: %w", err)
	}
	defer func() { _ = db.Close() }()

	container := sqlstore.NewWithDB(db, "postgres", waLog.Stdout("DB", "WARN", false))
	if err := container.Upgrade(startCtx); err != nil {
		return fmt.Errorf("upgrade whatsmeow store: %w", err)
	}
	if err := migrateApp(startCtx, db); err != nil {
		return err
	}
	// Must be set before any pairing: this is what the phone lists under "Linked devices".
	store.DeviceProps.Os = proto.String(cfg.DeviceName)
	store.DeviceProps.PlatformType = waCompanionReg.DeviceProps_DESKTOP.Enum()

	st := &pgStore{db: db}
	outbox := newOutbox(st, cfg.WebhookURL, cfg.Secret)
	if err := outbox.Start(ctx); err != nil {
		return fmt.Errorf("start outbox: %w", err)
	}
	mgr := newManager(st, &waFactory{container: container}, outbox)
	if err := mgr.Start(startCtx); err != nil {
		outbox.Stop()
		return fmt.Errorf("start sessions: %w", err)
	}
	go runCleanup(ctx, st, mgr)

	srv := &http.Server{
		Addr:              ":" + cfg.Port,
		Handler:           newAPI(mgr, cfg.Secret).Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       5 * time.Minute, // uploads up to 100 MB
		WriteTimeout:      10 * time.Minute,
		IdleTimeout:       2 * time.Minute,
	}
	serveErr := make(chan error, 1)
	go func() {
		slog.Info("wa-gateway listening", "addr", srv.Addr, "webhook_url", cfg.WebhookURL)
		serveErr <- srv.ListenAndServe()
	}()

	var runErr error
	select {
	case <-ctx.Done():
	case err := <-serveErr:
		if !errors.Is(err, http.ErrServerClosed) {
			runErr = fmt.Errorf("http server: %w", err)
		}
	}
	slog.Info("shutting down")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	if err := srv.Shutdown(shutdownCtx); err != nil {
		slog.Warn("http shutdown", "err", err)
	}
	mgr.Shutdown(shutdownCtx)
	outbox.Stop()
	return runErr
}

// runCleanup prunes old media and chat-window rows at start and then hourly.
func runCleanup(ctx context.Context, st *pgStore, mgr *Manager) {
	ticker := time.NewTicker(time.Hour)
	defer ticker.Stop()
	for {
		if err := st.Cleanup(ctx, time.Now()); err != nil && ctx.Err() == nil {
			slog.Error("cleanup failed", "err", err)
		}
		mgr.pruneRecent()
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}
