package main

import (
	"net/http"
	"strings"
	"testing"
)

func TestHealthzNeedsNoToken(t *testing.T) {
	h := newHarness(t)
	rec := h.do(t, http.MethodGet, "/healthz", nil, map[string]string{"Authorization": ""})
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200", rec.Code)
	}
	if body := decodeJSON(t, rec); body["ok"] != true {
		t.Fatalf("body = %v, want {ok:true}", body)
	}
}

func TestRequiresBearerToken(t *testing.T) {
	h := newHarness(t)
	for name, auth := range map[string]string{
		"missing":    "",
		"wrong":      "Bearer nope",
		"not bearer": "Basic " + testSecret,
		"empty":      "Bearer ",
	} {
		t.Run(name, func(t *testing.T) {
			for _, path := range []string{"/sessions/abc", "/sessions/abc/connect", "/nope"} {
				method := http.MethodGet
				if strings.HasSuffix(path, "/connect") {
					method = http.MethodPost
				}
				rec := h.do(t, method, path, strings.NewReader(`{"expected_phone":"6285000000001"}`), map[string]string{"Authorization": auth})
				if rec.Code != http.StatusUnauthorized {
					t.Fatalf("%s %s: status = %d, want 401", method, path, rec.Code)
				}
				if body := decodeJSON(t, rec); body["error"] != "unauthorized" {
					t.Fatalf("error = %v, want unauthorized", body["error"])
				}
			}
		})
	}
	if _, ok := h.st.row("abc"); ok {
		t.Fatal("an unauthorized connect created a session row")
	}
}

func TestInvalidSessionID(t *testing.T) {
	h := newHarness(t)
	for _, path := range []string{
		"/sessions/..%2Fx",
		"/sessions/../x",
		"/sessions/a.b",
		"/sessions/" + strings.Repeat("a", 65),
		"/sessions/%20x/connect",
		"/sessions/x%2Fy/messages",
	} {
		rec := h.do(t, http.MethodGet, path, nil, nil)
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("GET %s: status = %d, want 400", path, rec.Code)
		}
		if body := decodeJSON(t, rec); body["error"] != "invalid_session" {
			t.Fatalf("GET %s: error = %v, want invalid_session", path, body["error"])
		}
	}
	if rec := h.do(t, http.MethodGet, "/sessions/"+strings.Repeat("a", 64), nil, nil); rec.Code != http.StatusOK {
		t.Fatalf("64-char id: status = %d, want 200", rec.Code)
	}
}

func TestStatusOfUnknownSessionIsNotPaired(t *testing.T) {
	h := newHarness(t)
	rec := h.do(t, http.MethodGet, "/sessions/0d9f6a8e-1111-4000-8000-000000000009", nil, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200", rec.Code)
	}
	body := decodeJSON(t, rec)
	if body["id"] != "0d9f6a8e-1111-4000-8000-000000000009" || body["status"] != "not_paired" {
		t.Fatalf("body = %v", body)
	}
	for _, key := range []string{"qr", "qr_expires_at", "phone", "push_name", "error"} {
		v, present := body[key]
		if !present || v != nil {
			t.Fatalf("%s = %v (present %v), want null", key, v, present)
		}
	}
	if _, ok := h.st.row("0d9f6a8e-1111-4000-8000-000000000009"); ok {
		t.Fatal("GET created a session row")
	}
}

func TestConnectValidatesExpectedPhone(t *testing.T) {
	h := newHarness(t)
	for _, body := range []string{``, `{}`, `{"expected_phone":"abc"}`, `{"expected_phone":"123"}`} {
		rec := h.do(t, http.MethodPost, "/sessions/s1/connect", strings.NewReader(body), nil)
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("body %q: status = %d, want 400", body, rec.Code)
		}
	}
	if _, ok := h.st.row("s1"); ok {
		t.Fatal("invalid connect created a session row")
	}
}

func TestConnectStartsPairingAndReturnsImmediately(t *testing.T) {
	h := newHarness(t)
	rec := h.do(t, http.MethodPost, "/sessions/s1/connect", strings.NewReader(`{"expected_phone":"+6285000000001"}`), nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200: %s", rec.Code, rec.Body)
	}
	if body := decodeJSON(t, rec); body["status"] != "pairing" || body["error"] != nil {
		t.Fatalf("body = %v, want pairing without error", body)
	}
	row, ok := h.st.row("s1")
	if !ok || row.ExpectedPhone != businessPhone {
		t.Fatalf("row = %+v, want expected_phone %s", row, businessPhone)
	}
	// Idempotent: a second connect does not start another QR loop.
	rec = h.do(t, http.MethodPost, "/sessions/s1/connect", strings.NewReader(`{"expected_phone":"6285000000001"}`), nil)
	if rec.Code != http.StatusOK || decodeJSON(t, rec)["status"] != "pairing" {
		t.Fatalf("second connect: %d %s", rec.Code, rec.Body)
	}
	if n := h.ff.clientCount(); n != 1 {
		t.Fatalf("clients = %d, want 1", n)
	}
}

func TestLogoutUnlinksAndDeletesDevice(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	rec := h.do(t, http.MethodPost, "/sessions/s1/logout", nil, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d", rec.Code)
	}
	body := decodeJSON(t, rec)
	if body["status"] != "not_paired" || body["error"] != nil || body["phone"] != nil {
		t.Fatalf("body = %v, want not_paired with nulls", body)
	}
	if _, _, logouts := c.counts(); logouts != 1 {
		t.Fatalf("logouts = %d, want 1", logouts)
	}
	if !h.ff.wasDeleted(businessPhone + ":1@s.whatsapp.net") {
		t.Fatal("device not deleted")
	}
	if row, _ := h.st.row("s1"); row.JID != "" {
		t.Fatalf("jid still stored: %q", row.JID)
	}
}

func TestDeleteRemovesSessionRows(t *testing.T) {
	h := newHarness(t)
	h.pairSession(t, "s1", businessPhone)
	_ = h.st.TouchChats(t.Context(), "s1", []string{customerPhone + "@s.whatsapp.net"}, h.m.now())
	sessionWebhooks := len(h.rec.ofEvent("session"))
	rec := h.do(t, http.MethodDelete, "/sessions/s1", nil, nil)
	if rec.Code != http.StatusNoContent {
		t.Fatalf("status = %d, want 204", rec.Code)
	}
	if _, ok := h.st.row("s1"); ok {
		t.Fatal("session row survived delete")
	}
	if _, ok := h.st.chatAt("s1", customerPhone+"@s.whatsapp.net"); ok {
		t.Fatal("chat row survived delete")
	}
	if got := len(h.rec.ofEvent("session")); got != sessionWebhooks {
		t.Fatal("delete queued a session webhook")
	}
	if st := h.m.Status("s1"); st.Status != statusNotPaired {
		t.Fatalf("status after delete = %s", st.Status)
	}
	// Unknown sessions delete fine too.
	if rec := h.do(t, http.MethodDelete, "/sessions/never-seen", nil, nil); rec.Code != http.StatusNoContent {
		t.Fatalf("unknown delete status = %d", rec.Code)
	}
}
