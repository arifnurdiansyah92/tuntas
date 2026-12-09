package main

import (
	"errors"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
	"google.golang.org/protobuf/proto"
)

func TestMediaEndpoint(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	c.emit(&events.Message{
		Info: types.MessageInfo{
			MessageSource: types.MessageSource{Chat: pnJID(customerPhone), Sender: pnJID(customerPhone)},
			ID:            "DOC1", Timestamp: time.Unix(1765260000, 0),
		},
		Message: &waE2E.Message{DocumentMessage: &waE2E.DocumentMessage{
			Mimetype: proto.String("application/pdf"), FileName: proto.String("Nota C++ 100%.pdf"), DirectPath: proto.String("/v/doc"),
		}},
	})

	if rec := h.do(t, http.MethodGet, "/sessions/s1/media/NOPE", nil, nil); rec.Code != http.StatusNotFound || decodeJSON(t, rec)["error"] != "media_not_found" {
		t.Fatalf("unknown media: %d %s", rec.Code, rec.Body)
	}

	c.mu.Lock()
	c.dlData = []byte("%PDF-1.7 hello")
	c.mu.Unlock()
	rec := h.do(t, http.MethodGet, "/sessions/s1/media/DOC1", nil, nil)
	if rec.Code != http.StatusOK || rec.Body.String() != "%PDF-1.7 hello" {
		t.Fatalf("download: %d %q", rec.Code, rec.Body)
	}
	if ct := rec.Header().Get("Content-Type"); ct != "application/pdf" {
		t.Fatalf("content-type = %s", ct)
	}
	cd := rec.Header().Get("Content-Disposition")
	if !strings.HasPrefix(cd, `attachment; filename="Nota C++ 100_.pdf"`) || !strings.Contains(cd, `filename*=UTF-8''Nota%20C%2B%2B%20100%25.pdf`) {
		t.Fatalf("content-disposition = %s", cd)
	}

	for _, gone := range []error{whatsmeow.ErrMediaDownloadFailedWith404, whatsmeow.ErrMediaDownloadFailedWith410,
		fmt.Errorf("failed to download media from last host: %w", whatsmeow.ErrMediaDownloadFailedWith403), whatsmeow.ErrNoURLPresent} {
		c.mu.Lock()
		c.dlErr = gone
		c.mu.Unlock()
		rec = h.do(t, http.MethodGet, "/sessions/s1/media/DOC1", nil, nil)
		if rec.Code != http.StatusGone || decodeJSON(t, rec)["error"] != "media_gone" {
			t.Fatalf("%v: %d %s", gone, rec.Code, rec.Body)
		}
	}
	c.mu.Lock()
	c.dlErr = errors.New("connection reset")
	c.mu.Unlock()
	if rec = h.do(t, http.MethodGet, "/sessions/s1/media/DOC1", nil, nil); rec.Code != http.StatusBadGateway || decodeJSON(t, rec)["error"] != "download_failed" {
		t.Fatalf("download failure: %d %s", rec.Code, rec.Body)
	}
}

// mediaSession pairs s1 and stores one image message for it.
func mediaSession(t *testing.T, h *harness) *fakeClient {
	t.Helper()
	c := h.pairSession(t, "s1", businessPhone)
	c.emit(&events.Message{
		Info: types.MessageInfo{
			MessageSource: types.MessageSource{Chat: pnJID(customerPhone), Sender: pnJID(customerPhone)},
			ID:            "IMG1", Timestamp: time.Unix(1765260000, 0),
		},
		Message: &waE2E.Message{ImageMessage: &waE2E.ImageMessage{Mimetype: proto.String("image/jpeg"), DirectPath: proto.String("/v/img")}},
	})
	c.mu.Lock()
	c.dlData = []byte("\xff\xd8jpeg")
	c.mu.Unlock()
	return c
}

func TestMediaDownloadWhileConnecting(t *testing.T) {
	h := newHarness(t)
	c := mediaSession(t, h)
	c.emit(&events.Disconnected{}) // reconnect blip: whatsmeow is reconnecting
	if st := h.m.Status("s1"); st.Status != statusConnecting {
		t.Fatalf("status = %s", st.Status)
	}
	rec := h.do(t, http.MethodGet, "/sessions/s1/media/IMG1", nil, nil)
	if rec.Code != http.StatusOK || rec.Body.String() != "\xff\xd8jpeg" || rec.Header().Get("Content-Type") != "image/jpeg" {
		t.Fatalf("download while connecting: %d %q", rec.Code, rec.Body)
	}
}

func TestMediaDownloadWaitsForReconnect(t *testing.T) {
	h := newHarness(t)
	c := mediaSession(t, h)
	c.emit(&events.Disconnected{})
	c.mu.Lock()
	// The media host list had to be refreshed over the (down) websocket.
	c.dlErrs = []error{fmt.Errorf("failed to refresh media connections: %w", whatsmeow.ErrNotConnected)}
	c.mu.Unlock()
	go func() {
		time.Sleep(50 * time.Millisecond)
		c.login()
	}()
	rec := h.do(t, http.MethodGet, "/sessions/s1/media/IMG1", nil, nil)
	if rec.Code != http.StatusOK || rec.Body.String() != "\xff\xd8jpeg" {
		t.Fatalf("download after reconnect: %d %q", rec.Code, rec.Body)
	}
	if n := c.downloadCount(); n != 2 {
		t.Fatalf("downloads = %d, want a retry after the reconnect", n)
	}
}

func TestMediaDownloadNeedsPairedClient(t *testing.T) {
	h := newHarness(t)
	c := mediaSession(t, h)

	// Still reconnecting when the wait runs out.
	h.api = (&API{mgr: h.m, secret: []byte(testSecret), mediaWait: 30 * time.Millisecond}).Handler()
	c.emit(&events.Disconnected{})
	c.mu.Lock()
	c.dlErr = &whatsmeow.DisconnectedError{Action: "info query"}
	c.mu.Unlock()
	rec := h.do(t, http.MethodGet, "/sessions/s1/media/IMG1", nil, nil)
	if rec.Code != http.StatusConflict || decodeJSON(t, rec)["error"] != "not_connected" {
		t.Fatalf("no connection for the media host list: %d %s", rec.Code, rec.Body)
	}

	// No paired client at all (logged out); the media row is still there.
	if rec := h.do(t, http.MethodPost, "/sessions/s1/logout", nil, nil); rec.Code != http.StatusOK {
		t.Fatalf("logout: %d", rec.Code)
	}
	rec = h.do(t, http.MethodGet, "/sessions/s1/media/IMG1", nil, nil)
	if rec.Code != http.StatusConflict || decodeJSON(t, rec)["error"] != "not_connected" {
		t.Fatalf("not paired: %d %s", rec.Code, rec.Body)
	}
}

func TestContentDisposition(t *testing.T) {
	cases := map[string]string{
		"a.jpg":            `attachment; filename="a.jpg"; filename*=UTF-8''a.jpg`,
		"résumé \"x\".pdf": `attachment; filename="r_sum_ _x_.pdf"; filename*=UTF-8''r%C3%A9sum%C3%A9%20%22x%22.pdf`,
		"":                 `attachment; filename="file"; filename*=UTF-8''file`,
	}
	for in, want := range cases {
		if got := contentDisposition(in); got != want {
			t.Errorf("contentDisposition(%q) = %s\nwant %s", in, got, want)
		}
	}
}
