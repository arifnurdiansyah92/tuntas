package main

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"mime"
	"net/http"
	"path/filepath"
	"regexp"
	"strings"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/types"
	"google.golang.org/protobuf/proto"
)

const (
	maxUploadBytes   = 100 << 20
	maxJSONBodyBytes = 1 << 20
)

var (
	phoneRecipientPattern = regexp.MustCompile(`^\d{5,15}$`)
	lidRecipientPattern   = regexp.MustCompile(`^(\d{1,20})@lid$`)
)

// parseRecipient accepts phone digits or "<lid>@lid".
func parseRecipient(to string) (types.JID, bool) {
	if phoneRecipientPattern.MatchString(to) {
		return types.NewJID(to, types.DefaultUserServer), true
	}
	if m := lidRecipientPattern.FindStringSubmatch(to); m != nil {
		return types.NewJID(m[1], types.HiddenUserServer), true
	}
	return types.EmptyJID, false
}

type replyTo struct {
	ID     string `json:"id"`
	FromMe bool   `json:"from_me"`
	Text   string `json:"text"`
}

type sendRequest struct {
	To      string   `json:"to"`
	Text    string   `json:"text"`
	ReplyTo *replyTo `json:"reply_to"`

	// multipart only
	Caption  string `json:"-"`
	File     []byte `json:"-"`
	FileName string `json:"-"`
	MimeType string `json:"-"`
}

type sendResponse struct {
	ID        string `json:"id"`
	Timestamp int64  `json:"timestamp"` // unix ms
}

type apiError struct {
	status  int
	code    string
	message string
}

func (e *apiError) Error() string { return e.code + ": " + e.message }

// handleSend implements POST /sessions/{id}/messages.
func (a *API) handleSend(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	// Rails only shows agents a generic "not sent", so every refusal is logged with its code (never the message text).
	reject := func(status int, code, message string) {
		slog.Warn("send rejected", "session", id, "status", status, "error", code, "message", message)
		writeError(w, status, code, message)
	}
	s := a.mgr.session(id)
	if s == nil {
		reject(http.StatusNotFound, "session_not_found", "unknown session")
		return
	}
	req, aerr := readSendRequest(w, r)
	if aerr != nil {
		reject(aerr.status, aerr.code, aerr.message)
		return
	}
	to, ok := parseRecipient(req.To)
	if !ok {
		reject(http.StatusUnprocessableEntity, "invalid_recipient", "to must be phone digits or <lid>@lid")
		return
	}
	cli, own := s.connectedClient()
	if cli == nil {
		reject(http.StatusConflict, "not_connected", "the WhatsApp session is not connected")
		return
	}
	ctx := r.Context()
	allowed, err := a.mgr.inWindow(ctx, id, cli, to)
	if err != nil {
		slog.Error("reply window check failed", "session", id, "err", err)
		writeError(w, http.StatusInternalServerError, "internal_error", "reply window check failed")
		return
	}
	if !allowed {
		reject(http.StatusUnprocessableEntity, "outside_window", "the customer has not written in the last 24 hours")
		return
	}

	var msg *waE2E.Message
	kind := "text"
	if req.File != nil {
		mk := mediaKindByMime(req.MimeType)
		kind = mk.kind
		up, err := cli.Upload(ctx, req.File, mk.mediaType)
		if err != nil {
			slog.Error("media upload failed", "session", id, "kind", kind, "err", err)
			writeError(w, http.StatusBadGateway, "send_failed", "media upload failed")
			return
		}
		seconds := uint32(0)
		if mk.ptt {
			seconds = oggOpusSeconds(req.File)
		}
		msg = buildMediaMessage(mk, up, req.Caption, req.FileName, seconds)
	} else {
		msg = buildTextMessage(req.Text, req.ReplyTo, own, to)
	}

	msgID := cli.GenerateMessageID()
	s.recent.add(msgID) // before sending, so an echo racing the response is still suppressed
	resp, err := cli.SendMessage(ctx, to, msg, msgID)
	if err != nil {
		slog.Error("send failed", "session", id, "id", msgID, "kind", kind, "err", err)
		writeError(w, http.StatusBadGateway, "send_failed", "WhatsApp did not accept the message")
		return
	}
	if resp.ID != "" && resp.ID != msgID {
		s.recent.add(resp.ID)
		msgID = resp.ID
	}
	ts := resp.Timestamp
	if ts.IsZero() {
		ts = a.mgr.now()
	}
	slog.Info("message sent", "session", id, "id", msgID, "kind", kind)
	writeJSON(w, http.StatusOK, sendResponse{ID: msgID, Timestamp: ts.UnixMilli()})
}

func readSendRequest(w http.ResponseWriter, r *http.Request) (sendRequest, *apiError) {
	mediaType, _, _ := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if mediaType == "multipart/form-data" {
		return readMultipartSend(w, r)
	}
	var req sendRequest
	r.Body = http.MaxBytesReader(w, r.Body, maxJSONBodyBytes)
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		return req, &apiError{http.StatusBadRequest, "invalid_request", "body must be JSON {to, text, reply_to?}"}
	}
	if strings.TrimSpace(req.Text) == "" {
		return req, &apiError{http.StatusBadRequest, "invalid_request", "text is required"}
	}
	return req, nil
}

func readMultipartSend(w http.ResponseWriter, r *http.Request) (sendRequest, *apiError) {
	var req sendRequest
	r.Body = http.MaxBytesReader(w, r.Body, maxUploadBytes+(1<<20))
	if err := r.ParseMultipartForm(32 << 20); err != nil {
		var tooLarge *http.MaxBytesError
		if errors.As(err, &tooLarge) {
			return req, &apiError{http.StatusRequestEntityTooLarge, "file_too_large", "files are limited to 100 MB"}
		}
		return req, &apiError{http.StatusBadRequest, "invalid_request", "invalid multipart body"}
	}
	defer func() { _ = r.MultipartForm.RemoveAll() }()
	req.To = r.FormValue("to")
	req.Caption = r.FormValue("caption")
	file, hdr, err := r.FormFile("file")
	if err != nil {
		return req, &apiError{http.StatusBadRequest, "invalid_request", "file is required"}
	}
	defer func() { _ = file.Close() }()
	if hdr.Size > maxUploadBytes {
		return req, &apiError{http.StatusRequestEntityTooLarge, "file_too_large", "files are limited to 100 MB"}
	}
	data, err := io.ReadAll(io.LimitReader(file, maxUploadBytes+1))
	if err != nil {
		return req, &apiError{http.StatusBadRequest, "invalid_request", "cannot read file"}
	}
	if len(data) > maxUploadBytes {
		return req, &apiError{http.StatusRequestEntityTooLarge, "file_too_large", "files are limited to 100 MB"}
	}
	if len(data) == 0 {
		return req, &apiError{http.StatusBadRequest, "invalid_request", "file is empty"}
	}
	req.File = data
	req.FileName = sanitizeFileName(hdr.Filename)
	if req.FileName == "" {
		req.FileName = "file"
	}
	req.MimeType = detectMime(hdr.Header.Get("Content-Type"), req.FileName, data)
	return req, nil
}

// detectMime: declared part type, then content sniffing, then the file extension.
func detectMime(declared, fileName string, data []byte) string {
	normalize := func(ct string) string {
		if mt, params, err := mime.ParseMediaType(ct); err == nil {
			if len(params) > 0 {
				return mime.FormatMediaType(mt, params)
			}
			return mt
		}
		return strings.TrimSpace(ct)
	}
	if ct := normalize(declared); ct != "" && ct != "application/octet-stream" {
		return ct
	}
	ct := normalize(http.DetectContentType(data))
	if ct == "application/ogg" {
		return "audio/ogg"
	}
	if ct == "application/octet-stream" || strings.HasPrefix(ct, "text/plain") {
		if byExt := mime.TypeByExtension(strings.ToLower(filepath.Ext(fileName))); byExt != "" {
			return normalize(byExt)
		}
	}
	return ct
}

type mediaKind struct {
	kind      string // image|video|audio|document
	ptt       bool
	mimetype  string // as put in the message
	mediaType whatsmeow.MediaType
}

// mediaKindByMime picks how an attachment is sent: jpeg/png/webp images,
// mp4/3gpp videos, ogg as a voice note, other audio as audio, anything else
// as a document.
func mediaKindByMime(mimeType string) mediaKind {
	base := baseMime(mimeType)
	switch {
	case base == "image/jpeg", base == "image/png", base == "image/webp":
		return mediaKind{kind: "image", mimetype: base, mediaType: whatsmeow.MediaImage}
	case base == "video/mp4", base == "video/3gpp":
		return mediaKind{kind: "video", mimetype: base, mediaType: whatsmeow.MediaVideo}
	case base == "audio/ogg":
		return mediaKind{kind: "audio", ptt: true, mimetype: "audio/ogg; codecs=opus", mediaType: whatsmeow.MediaAudio}
	case strings.HasPrefix(base, "audio/"):
		return mediaKind{kind: "audio", mimetype: strings.TrimSpace(mimeType), mediaType: whatsmeow.MediaAudio}
	default:
		if base == "" {
			base = "application/octet-stream"
		}
		return mediaKind{kind: "document", mimetype: base, mediaType: whatsmeow.MediaDocument}
	}
}

func buildTextMessage(text string, reply *replyTo, own, to types.JID) *waE2E.Message {
	if reply == nil || reply.ID == "" {
		return &waE2E.Message{Conversation: proto.String(text)}
	}
	participant := to.ToNonAD()
	if reply.FromMe {
		participant = own.ToNonAD()
	}
	return &waE2E.Message{ExtendedTextMessage: &waE2E.ExtendedTextMessage{
		Text: proto.String(text),
		ContextInfo: &waE2E.ContextInfo{
			StanzaID:      proto.String(reply.ID),
			Participant:   proto.String(participant.String()),
			QuotedMessage: &waE2E.Message{Conversation: proto.String(reply.Text)},
		},
	}}
}

func optString(s string) *string {
	if s == "" {
		return nil
	}
	return proto.String(s)
}

func buildMediaMessage(k mediaKind, up whatsmeow.UploadResponse, caption, fileName string, seconds uint32) *waE2E.Message {
	switch k.kind {
	case "image":
		return &waE2E.Message{ImageMessage: &waE2E.ImageMessage{
			Caption: optString(caption), Mimetype: proto.String(k.mimetype),
			URL: proto.String(up.URL), DirectPath: proto.String(up.DirectPath),
			MediaKey: up.MediaKey, FileEncSHA256: up.FileEncSHA256, FileSHA256: up.FileSHA256,
			FileLength: proto.Uint64(up.FileLength),
		}}
	case "video":
		return &waE2E.Message{VideoMessage: &waE2E.VideoMessage{
			Caption: optString(caption), Mimetype: proto.String(k.mimetype),
			URL: proto.String(up.URL), DirectPath: proto.String(up.DirectPath),
			MediaKey: up.MediaKey, FileEncSHA256: up.FileEncSHA256, FileSHA256: up.FileSHA256,
			FileLength: proto.Uint64(up.FileLength),
		}}
	case "audio":
		am := &waE2E.AudioMessage{
			Mimetype: proto.String(k.mimetype), PTT: proto.Bool(k.ptt),
			URL: proto.String(up.URL), DirectPath: proto.String(up.DirectPath),
			MediaKey: up.MediaKey, FileEncSHA256: up.FileEncSHA256, FileSHA256: up.FileSHA256,
			FileLength: proto.Uint64(up.FileLength),
		}
		if seconds > 0 {
			am.Seconds = proto.Uint32(seconds)
		}
		return &waE2E.Message{AudioMessage: am}
	default:
		return &waE2E.Message{DocumentMessage: &waE2E.DocumentMessage{
			FileName: proto.String(fileName), Title: proto.String(fileName),
			Caption: optString(caption), Mimetype: proto.String(k.mimetype),
			URL: proto.String(up.URL), DirectPath: proto.String(up.DirectPath),
			MediaKey: up.MediaKey, FileEncSHA256: up.FileEncSHA256, FileSHA256: up.FileSHA256,
			FileLength: proto.Uint64(up.FileLength),
		}}
	}
}

// oggOpusSeconds reads the duration of an Ogg Opus file from the granule
// position (48 kHz samples) of its last page; 0 when it cannot tell.
func oggOpusSeconds(data []byte) uint32 {
	idx := bytes.LastIndex(data, []byte("OggS"))
	if idx < 0 || len(data) < idx+14 || data[idx+4] != 0 {
		return 0
	}
	granule := binary.LittleEndian.Uint64(data[idx+6 : idx+14])
	if granule == 0 || granule == ^uint64(0) {
		return 0
	}
	secs := (granule + 24000) / 48000
	if secs == 0 {
		secs = 1
	}
	if secs > 24*3600 {
		return 0
	}
	return uint32(secs)
}
