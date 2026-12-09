package main

import (
	"strings"
	"testing"
)

func TestConfigDefaultsAndRequiredVariables(t *testing.T) {
	env := map[string]string{
		"WHATSAPP_WEB_GATEWAY_SECRET": "s3cret",
		"DATABASE_URL":                "postgres://u:p@db:5432/tuntas_whatsapp_web?sslmode=disable",
	}
	cfg, err := loadConfig(func(k string) string { return env[k] })
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Port != "8090" || cfg.WebhookURL != "http://rails:3000/webhooks/whatsapp_web" || cfg.DeviceName != "Tuntas" || cfg.Secret != "s3cret" {
		t.Fatalf("cfg = %+v", cfg)
	}
	env["WEBHOOK_URL"] = "http://rails:3000/webhooks/whatsapp_web/"
	env["DEVICE_NAME"] = "Toko"
	env["PORT"] = "9000"
	cfg, _ = loadConfig(func(k string) string { return env[k] })
	if cfg.WebhookURL != "http://rails:3000/webhooks/whatsapp_web" || cfg.DeviceName != "Toko" || cfg.Port != "9000" {
		t.Fatalf("cfg = %+v", cfg)
	}
	for _, missing := range []string{"WHATSAPP_WEB_GATEWAY_SECRET", "DATABASE_URL"} {
		saved := env[missing]
		env[missing] = "  "
		if _, err := loadConfig(func(k string) string { return env[k] }); err == nil || !strings.Contains(err.Error(), missing) {
			t.Fatalf("missing %s: err = %v", missing, err)
		}
		env[missing] = saved
	}
}
