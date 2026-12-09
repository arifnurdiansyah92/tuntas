package main

import (
	"fmt"
	"strings"
)

const (
	defaultPort       = "8090"
	defaultWebhookURL = "http://rails:3000/webhooks/whatsapp_web"
	defaultDeviceName = "Tuntas"
)

// Config is the gateway configuration, read from the environment.
type Config struct {
	Port        string // PORT
	Secret      string // WHATSAPP_WEB_GATEWAY_SECRET: bearer token for the API and HMAC key for webhooks
	DatabaseURL string // DATABASE_URL: Postgres database holding whatsmeow sessions and gw_* tables
	WebhookURL  string // WEBHOOK_URL: webhooks go to <WebhookURL>/<session id>
	DeviceName  string // DEVICE_NAME: shown under "Linked devices" on the phone
}

func loadConfig(getenv func(string) string) (Config, error) {
	cfg := Config{
		Port:        envOr(getenv, "PORT", defaultPort),
		Secret:      getenv("WHATSAPP_WEB_GATEWAY_SECRET"), // used verbatim, exactly as Rails reads it
		DatabaseURL: strings.TrimSpace(getenv("DATABASE_URL")),
		WebhookURL:  strings.TrimRight(envOr(getenv, "WEBHOOK_URL", defaultWebhookURL), "/"),
		DeviceName:  envOr(getenv, "DEVICE_NAME", defaultDeviceName),
	}
	var missing []string
	if strings.TrimSpace(cfg.Secret) == "" {
		missing = append(missing, "WHATSAPP_WEB_GATEWAY_SECRET")
	}
	if cfg.DatabaseURL == "" {
		missing = append(missing, "DATABASE_URL")
	}
	if len(missing) > 0 {
		return cfg, fmt.Errorf("missing required environment variable(s): %s", strings.Join(missing, ", "))
	}
	return cfg, nil
}

func envOr(getenv func(string) string, key, fallback string) string {
	if v := strings.TrimSpace(getenv(key)); v != "" {
		return v
	}
	return fallback
}
