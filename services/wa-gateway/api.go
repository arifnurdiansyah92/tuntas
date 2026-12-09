package main

import (
	"crypto/subtle"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/url"
	"strings"
	"time"
)

// mediaReconnectWait bounds how long a media request waits for a session
// that whatsmeow is reconnecting (Rails fetches media right after the webhook).
const mediaReconnectWait = 15 * time.Second

// API is the internal HTTP API Rails calls.
type API struct {
	mgr       *Manager
	secret    []byte
	mediaWait time.Duration
}

func newAPI(mgr *Manager, secret string) *API {
	return &API{mgr: mgr, secret: []byte(secret), mediaWait: mediaReconnectWait}
}

// Handler routes requests. Everything except GET /healthz needs the bearer
// token, and every /sessions/{id} path needs a valid session id.
func (a *API) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", a.handleHealthz)
	mux.HandleFunc("GET /sessions/{id}", a.handleStatus)
	mux.HandleFunc("POST /sessions/{id}/connect", a.handleConnect)
	mux.HandleFunc("POST /sessions/{id}/logout", a.handleLogout)
	mux.HandleFunc("DELETE /sessions/{id}", a.handleDelete)
	mux.HandleFunc("POST /sessions/{id}/messages", a.handleSend)
	mux.HandleFunc("GET /sessions/{id}/media/{message_id}", a.handleMedia)

	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/healthz" {
			mux.ServeHTTP(w, r)
			return
		}
		if !a.authorized(r) {
			writeError(w, http.StatusUnauthorized, "unauthorized", "missing or invalid bearer token")
			return
		}
		// Validate the raw id segment before the mux cleans "../" paths.
		if rest, ok := strings.CutPrefix(r.URL.EscapedPath(), "/sessions/"); ok {
			seg, _, _ := strings.Cut(rest, "/")
			id, err := url.PathUnescape(seg)
			if err != nil || !validSessionID(id) {
				writeError(w, http.StatusBadRequest, "invalid_session", "session id must match ^[A-Za-z0-9_-]{1,64}$")
				return
			}
		}
		mux.ServeHTTP(w, r)
	})
}

func (a *API) authorized(r *http.Request) bool {
	token, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	return ok && token != "" && subtle.ConstantTimeCompare([]byte(token), a.secret) == 1
}

func (a *API) handleHealthz(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

func (a *API) handleStatus(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, a.mgr.Status(r.PathValue("id")))
}

type connectRequest struct {
	ExpectedPhone string `json:"expected_phone"`
}

func (a *API) handleConnect(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req connectRequest
	r.Body = http.MaxBytesReader(w, r.Body, maxJSONBodyBytes)
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_request", `body must be JSON {"expected_phone":"<digits>"}`)
		return
	}
	phone := strings.TrimPrefix(strings.TrimSpace(req.ExpectedPhone), "+")
	if !phoneRecipientPattern.MatchString(phone) {
		writeError(w, http.StatusBadRequest, "invalid_request", "expected_phone must be 5-15 digits")
		return
	}
	st, err := a.mgr.Connect(r.Context(), id, phone)
	if err != nil {
		slog.Error("connect failed", "session", id, "err", err)
		writeError(w, http.StatusInternalServerError, "internal_error", "cannot store the session")
		return
	}
	writeJSON(w, http.StatusOK, st)
}

func (a *API) handleLogout(w http.ResponseWriter, r *http.Request) {
	st, err := a.mgr.Logout(r.Context(), r.PathValue("id"))
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal_error", "logout failed")
		return
	}
	writeJSON(w, http.StatusOK, st)
}

func (a *API) handleDelete(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	if err := a.mgr.Delete(r.Context(), id); err != nil {
		slog.Error("delete failed", "session", id, "err", err)
		writeError(w, http.StatusInternalServerError, "internal_error", "cannot delete the session")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(v); err != nil {
		slog.Warn("cannot write response", "err", err)
	}
}

func writeError(w http.ResponseWriter, status int, code, message string) {
	writeJSON(w, status, map[string]string{"error": code, "message": message})
}
