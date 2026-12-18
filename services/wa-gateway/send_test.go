package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"log/slog"
	"mime/multipart"
	"net/http"
	"net/textproto"
	"strings"
	"sync"
	"testing"
	"time"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
)

func TestParseRecipient(t *testing.T) {
	ok := map[string]types.JID{
		"6281234567890":       types.NewJID("6281234567890", types.DefaultUserServer),
		"12345":               types.NewJID("12345", types.DefaultUserServer),
		"123456789012345@lid": types.NewJID("123456789012345", types.HiddenUserServer),
	}
	for in, want := range ok {
		got, valid := parseRecipient(in)
		if !valid || got != want {
			t.Errorf("parseRecipient(%q) = %v, %v; want %v", in, got, valid, want)
		}
	}
	for _, in := range []string{"+6281234567890", "abc", "", "1234", "1234567890123456", "6281234567890@s.whatsapp.net",
		"@lid", "123456789012345678901@lid", "12a@lid", " 6281234567890"} {
		if _, valid := parseRecipient(in); valid {
			t.Errorf("parseRecipient(%q) accepted", in)
		}
	}
}

func sendJSON(t *testing.T, h *harness, session, body string) map[string]any {
	t.Helper()
	rec := h.do(t, http.MethodPost, "/sessions/"+session+"/messages", strings.NewReader(body), map[string]string{"Content-Type": "application/json"})
	out := decodeJSON(t, rec)
	out["_status"] = float64(rec.Code)
	return out
}

func TestSendOutsideWindowIsRejected(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	got := sendJSON(t, h, "s1", `{"to":"6281234567890","text":"promo!"}`)
	if got["_status"] != float64(422) || got["error"] != "outside_window" {
		t.Fatalf("response = %v, want 422 outside_window", got)
	}
	// An inbound message older than 24 h + 5 min does not count either.
	_ = h.st.TouchChats(context.Background(), "s1", []string{customerPhone + "@s.whatsapp.net"}, time.Now().Add(-24*time.Hour-6*time.Minute))
	got = sendJSON(t, h, "s1", `{"to":"6281234567890","text":"promo!"}`)
	if got["_status"] != float64(422) || got["error"] != "outside_window" {
		t.Fatalf("stale window: %v", got)
	}
	if n := len(c.sentMessages()); n != 0 {
		t.Fatalf("sender called %d times", n)
	}
}

func TestSendWithinWindowSends(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	_ = h.st.TouchChats(context.Background(), "s1", []string{customerPhone + "@s.whatsapp.net"}, time.Now().Add(-time.Hour))
	got := sendJSON(t, h, "s1", `{"to":"6281234567890","text":"Baik kak"}`)
	if got["_status"] != float64(200) {
		t.Fatalf("response = %v", got)
	}
	sent := c.sentMessages()
	if len(sent) != 1 {
		t.Fatalf("sent = %d", len(sent))
	}
	if got["id"] != sent[0].id || got["timestamp"] != float64(1765260300000) {
		t.Fatalf("response = %v, sent id %s", got, sent[0].id)
	}
	if sent[0].to != types.NewJID(customerPhone, types.DefaultUserServer) || sent[0].msg.GetConversation() != "Baik kak" {
		t.Fatalf("sent = %+v", sent[0])
	}
	if !h.m.session("s1").recent.contains(sent[0].id) {
		t.Fatal("sent id not remembered for echo suppression")
	}
}

func TestWindowAcceptsAlternateIdentity(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	c.pnToLID[customerPhone] = customerLID
	_ = h.st.TouchChats(context.Background(), "s1", []string{customerLID + "@lid"}, time.Now().Add(-time.Hour))
	if got := sendJSON(t, h, "s1", `{"to":"6281234567890","text":"halo"}`); got["_status"] != float64(200) {
		t.Fatalf("phone of a LID-recorded chat: %v", got)
	}
	// And the other way round.
	_ = h.st.TouchChats(context.Background(), "s1", []string{"6289876543210@s.whatsapp.net"}, time.Now().Add(-time.Hour))
	c.pnToLID["6289876543210"] = "999999999999999"
	if got := sendJSON(t, h, "s1", `{"to":"999999999999999@lid","text":"halo"}`); got["_status"] != float64(200) {
		t.Fatalf("LID of a phone-recorded chat: %v", got)
	}
	if n := len(c.sentMessages()); n != 2 {
		t.Fatalf("sent = %d", n)
	}
}

func TestSendWhenDisconnected(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	_ = h.st.TouchChats(context.Background(), "s1", []string{customerPhone + "@s.whatsapp.net"}, time.Now())
	c.emit(&events.Disconnected{})
	got := sendJSON(t, h, "s1", `{"to":"6281234567890","text":"halo"}`)
	if got["_status"] != float64(409) || got["error"] != "not_connected" {
		t.Fatalf("response = %v, want 409 not_connected", got)
	}
	if got := sendJSON(t, h, "nobody", `{"to":"6281234567890","text":"halo"}`); got["_status"] != float64(404) || got["error"] != "session_not_found" {
		t.Fatalf("unknown session: %v", got)
	}
}

func TestSendErrors(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	_ = h.st.TouchChats(context.Background(), "s1", []string{customerPhone + "@s.whatsapp.net"}, time.Now())
	if got := sendJSON(t, h, "s1", `{"to":"+6281234567890","text":"halo"}`); got["_status"] != float64(422) || got["error"] != "invalid_recipient" {
		t.Fatalf("invalid recipient: %v", got)
	}
	if got := sendJSON(t, h, "s1", `{"to":"6281234567890","text":"  "}`); got["_status"] != float64(400) {
		t.Fatalf("empty text: %v", got)
	}
	c.sendErr = errors.New("server returned error 479")
	if got := sendJSON(t, h, "s1", `{"to":"6281234567890","text":"halo"}`); got["_status"] != float64(502) || got["error"] != "send_failed" {
		t.Fatalf("send failure: %v", got)
	}
}

func TestReplyToBuildsQuotedContext(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	_ = h.st.TouchChats(context.Background(), "s1", []string{customerPhone + "@s.whatsapp.net"}, time.Now())

	sendJSON(t, h, "s1", `{"to":"6281234567890","text":"Sudah dikirim","reply_to":{"id":"3EB0QUOTED01","from_me":false,"text":"Pesanan saya mana?"}}`)
	sendJSON(t, h, "s1", `{"to":"6281234567890","text":"Ya, ini","reply_to":{"id":"3EB0QUOTED02","from_me":true,"text":"Total Rp50.000"}}`)
	sent := c.sentMessages()
	if len(sent) != 2 {
		t.Fatalf("sent = %d", len(sent))
	}
	check := func(i int, text, stanza, participant, quoted string) {
		t.Helper()
		ext := sent[i].msg.GetExtendedTextMessage()
		if sent[i].msg.GetConversation() != "" || ext == nil {
			t.Fatalf("message %d is not an extended text: %v", i, sent[i].msg)
		}
		ci := ext.GetContextInfo()
		if ext.GetText() != text || ci.GetStanzaID() != stanza || ci.GetParticipant() != participant ||
			ci.GetQuotedMessage().GetConversation() != quoted {
			t.Fatalf("message %d = %v", i, ext)
		}
	}
	check(0, "Sudah dikirim", "3EB0QUOTED01", customerPhone+"@s.whatsapp.net", "Pesanan saya mana?")
	check(1, "Ya, ini", "3EB0QUOTED02", businessPhone+"@s.whatsapp.net", "Total Rp50.000")
}

func TestMediaKindByMime(t *testing.T) {
	cases := []struct {
		mime, kind, sentMime string
		ptt                  bool
		mediaType            whatsmeow.MediaType
	}{
		{"image/jpeg", "image", "image/jpeg", false, whatsmeow.MediaImage},
		{"image/png", "image", "image/png", false, whatsmeow.MediaImage},
		{"image/webp", "image", "image/webp", false, whatsmeow.MediaImage},
		{"audio/ogg", "audio", "audio/ogg; codecs=opus", true, whatsmeow.MediaAudio},
		{"audio/ogg; codecs=opus", "audio", "audio/ogg; codecs=opus", true, whatsmeow.MediaAudio},
		{"audio/mpeg", "audio", "audio/mpeg", false, whatsmeow.MediaAudio},
		{"application/pdf", "document", "application/pdf", false, whatsmeow.MediaDocument},
		{"image/gif", "document", "image/gif", false, whatsmeow.MediaDocument},
		{"video/mp4", "video", "video/mp4", false, whatsmeow.MediaVideo},
		{"video/3gpp", "video", "video/3gpp", false, whatsmeow.MediaVideo},
		{"video/quicktime", "document", "video/quicktime", false, whatsmeow.MediaDocument},
		{"", "document", "application/octet-stream", false, whatsmeow.MediaDocument},
	}
	for _, tc := range cases {
		got := mediaKindByMime(tc.mime)
		if got.kind != tc.kind || got.ptt != tc.ptt || got.mimetype != tc.sentMime || got.mediaType != tc.mediaType {
			t.Errorf("mediaKindByMime(%q) = %+v", tc.mime, got)
		}
	}
}

func multipartSend(t *testing.T, h *harness, fields map[string]string, fileName, contentType string, data []byte) map[string]any {
	t.Helper()
	var buf bytes.Buffer
	w := multipart.NewWriter(&buf)
	for k, v := range fields {
		_ = w.WriteField(k, v)
	}
	if data != nil {
		hdr := textproto.MIMEHeader{}
		hdr.Set("Content-Disposition", `form-data; name="file"; filename="`+fileName+`"`)
		if contentType != "" {
			hdr.Set("Content-Type", contentType)
		}
		part, _ := w.CreatePart(hdr)
		_, _ = part.Write(data)
	}
	_ = w.Close()
	rec := h.do(t, http.MethodPost, "/sessions/s1/messages", &buf, map[string]string{"Content-Type": w.FormDataContentType()})
	out := decodeJSON(t, rec)
	out["_status"] = float64(rec.Code)
	return out
}

func TestSendAttachments(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	_ = h.st.TouchChats(context.Background(), "s1", []string{customerPhone + "@s.whatsapp.net"}, time.Now())

	got := multipartSend(t, h, map[string]string{"to": customerPhone, "caption": "Bukti kirim"}, "resi.jpg", "image/jpeg", []byte("\xff\xd8\xff\xe0jpeg"))
	if got["_status"] != float64(200) {
		t.Fatalf("image: %v", got)
	}
	got = multipartSend(t, h, map[string]string{"to": customerPhone}, "voice.ogg", "audio/ogg", oggWithGranule(48000*7))
	if got["_status"] != float64(200) {
		t.Fatalf("voice: %v", got)
	}
	got = multipartSend(t, h, map[string]string{"to": customerPhone, "caption": "Invoice"}, "Invoice 7.pdf", "application/pdf", []byte("%PDF-1.4"))
	if got["_status"] != float64(200) {
		t.Fatalf("document: %v", got)
	}
	got = multipartSend(t, h, map[string]string{"to": customerPhone}, "", "", nil)
	if got["_status"] != float64(400) {
		t.Fatalf("missing file: %v", got)
	}

	sent := c.sentMessages()
	if len(sent) != 3 {
		t.Fatalf("sent = %d", len(sent))
	}
	img := sent[0].msg.GetImageMessage()
	if img == nil || img.GetCaption() != "Bukti kirim" || img.GetMimetype() != "image/jpeg" || img.GetDirectPath() != "/v/x" ||
		img.GetFileLength() != 8 || string(img.GetMediaKey()) != "key" {
		t.Fatalf("image message = %v", sent[0].msg)
	}
	audio := sent[1].msg.GetAudioMessage()
	if audio == nil || !audio.GetPTT() || audio.GetMimetype() != "audio/ogg; codecs=opus" || audio.GetSeconds() != 7 {
		t.Fatalf("voice message = %v", sent[1].msg)
	}
	doc := sent[2].msg.GetDocumentMessage()
	if doc == nil || doc.GetFileName() != "Invoice 7.pdf" || doc.GetTitle() != "Invoice 7.pdf" || doc.GetCaption() != "Invoice" {
		t.Fatalf("document message = %v", sent[2].msg)
	}
	c.mu.Lock()
	uploads := c.uploads
	c.mu.Unlock()
	if len(uploads) != 3 || uploads[0].mediaType != whatsmeow.MediaImage || uploads[1].mediaType != whatsmeow.MediaAudio || uploads[2].mediaType != whatsmeow.MediaDocument {
		t.Fatalf("uploads = %+v", uploads)
	}
}

// syncBuffer collects log lines written from any goroutine.
type syncBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *syncBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

func (b *syncBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}

func captureLogs(t *testing.T) *syncBuffer {
	t.Helper()
	logs := &syncBuffer{}
	prev := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(logs, nil)))
	t.Cleanup(func() { slog.SetDefault(prev) })
	return logs
}

func TestRejectedSendsAreLogged(t *testing.T) {
	h := newHarness(t)
	h.pairSession(t, "s1", businessPhone)
	logs := captureLogs(t)

	// What httparty 0.24 streams for a file upload: no blank line after the header of a plain field.
	body := "--b\r\nContent-Disposition: form-data; name=\"to\"\r\n" + customerPhone + "\r\n" +
		"--b\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.jpg\"\r\nContent-Type: image/jpeg\r\n\r\njpeg\r\n--b--\r\n"
	rec := h.do(t, http.MethodPost, "/sessions/s1/messages", strings.NewReader(body),
		map[string]string{"Content-Type": "multipart/form-data; boundary=b"})
	if got := decodeJSON(t, rec); rec.Code != http.StatusBadRequest || got["error"] != "invalid_request" {
		t.Fatalf("malformed multipart: %d %v", rec.Code, got)
	}
	if got := sendJSON(t, h, "s1", `{"to":"6281234567890","text":"promo!"}`); got["error"] != "outside_window" {
		t.Fatalf("outside window: %v", got)
	}

	out := logs.String()
	if strings.Contains(out, customerPhone) {
		t.Errorf("logs leak the recipient:\n%s", out)
	}
	for _, want := range []string{
		`level=WARN msg="send rejected" session=s1 status=400 error=invalid_request message="invalid multipart body"`,
		`level=WARN msg="send rejected" session=s1 status=422 error=outside_window`,
	} {
		if !strings.Contains(out, want) {
			t.Errorf("logs miss %q:\n%s", want, out)
		}
	}
}

// oggWithGranule builds a minimal byte stream whose last Ogg page carries granule.
func oggWithGranule(granule uint64) []byte {
	page := make([]byte, 27)
	copy(page, "OggS")
	binary.LittleEndian.PutUint64(page[6:14], granule)
	return append([]byte("OggS\x00\x02"+strings.Repeat("\x00", 21)), page...)
}

func TestOggOpusSeconds(t *testing.T) {
	if got := oggOpusSeconds(oggWithGranule(48000 * 61)); got != 61 {
		t.Fatalf("61 s -> %d", got)
	}
	if got := oggOpusSeconds(oggWithGranule(1000)); got != 1 {
		t.Fatalf("short -> %d", got)
	}
	if got := oggOpusSeconds([]byte("not ogg")); got != 0 {
		t.Fatalf("garbage -> %d", got)
	}
}
