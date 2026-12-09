package main

import (
	"errors"
	"io"
	"log/slog"
	"net/http"
	"os"
	"strconv"
	"strings"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"google.golang.org/protobuf/proto"
)

// handleMedia implements GET /sessions/{id}/media/{message_id}.
func (a *API) handleMedia(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	messageID := r.PathValue("message_id")
	ctx := r.Context()
	if messageID == "" || len(messageID) > 256 {
		writeError(w, http.StatusNotFound, "media_not_found", "unknown media")
		return
	}
	row, ok, err := a.mgr.store.GetMedia(ctx, id, messageID)
	if err != nil {
		slog.Error("media lookup failed", "session", id, "id", messageID, "err", err)
		writeError(w, http.StatusInternalServerError, "internal_error", "media lookup failed")
		return
	}
	if !ok {
		writeError(w, http.StatusNotFound, "media_not_found", "unknown media")
		return
	}
	// Any paired client will do: the file itself comes from WhatsApp's media
	// CDN over HTTPS. Only refreshing whatsmeow's cached media host list needs
	// the websocket, which is handled below.
	s := a.mgr.session(id)
	var cli waClient
	if s != nil {
		cli = s.pairedClient()
	}
	if cli == nil {
		writeError(w, http.StatusConflict, "not_connected", "the WhatsApp session is not paired")
		return
	}
	var msg waE2E.Message
	if err := proto.Unmarshal(row.Raw, &msg); err != nil {
		slog.Error("stored media message is unreadable", "session", id, "id", messageID, "err", err)
		writeError(w, http.StatusBadGateway, "download_failed", "stored media reference is unreadable")
		return
	}

	// Download to a temporary file so large documents do not sit in memory.
	f, err := os.CreateTemp("", "wa-media-*")
	if err != nil {
		slog.Error("cannot create temp file", "err", err)
		writeError(w, http.StatusInternalServerError, "internal_error", "cannot buffer media")
		return
	}
	defer func() {
		_ = f.Close()
		_ = os.Remove(f.Name())
	}()
	err = cli.DownloadToFile(ctx, &msg, f)
	if needsConnection(err) && s.waitConnected(ctx, a.mediaWait) {
		// The media host list had to be refreshed while the socket was down;
		// whatsmeow has reconnected, so try once more.
		if cli = s.pairedClient(); cli != nil {
			if err = rewind(f); err == nil {
				err = cli.DownloadToFile(ctx, &msg, f)
			}
		}
	}
	switch {
	case err == nil:
	case needsConnection(err):
		writeError(w, http.StatusConflict, "not_connected", "the WhatsApp session is reconnecting")
		return
	case isMediaGone(err):
		writeError(w, http.StatusGone, "media_gone", "the media is no longer available on WhatsApp")
		return
	default:
		slog.Error("media download failed", "session", id, "id", messageID, "err", err)
		writeError(w, http.StatusBadGateway, "download_failed", "media download failed")
		return
	}
	size, err := f.Seek(0, io.SeekEnd)
	if err == nil {
		_, err = f.Seek(0, io.SeekStart)
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal_error", "cannot read media")
		return
	}
	mimeType := row.MimeType
	if mimeType == "" {
		head := make([]byte, 512)
		n, _ := io.ReadFull(f, head)
		mimeType = http.DetectContentType(head[:n])
		if _, err := f.Seek(0, io.SeekStart); err != nil {
			writeError(w, http.StatusInternalServerError, "internal_error", "cannot read media")
			return
		}
	}
	h := w.Header()
	h.Set("Content-Type", mimeType)
	h.Set("Content-Length", strconv.FormatInt(size, 10))
	h.Set("Content-Disposition", contentDisposition(row.FileName))
	h.Set("Cache-Control", "private, no-store")
	w.WriteHeader(http.StatusOK)
	if _, err := io.Copy(w, f); err != nil {
		slog.Warn("media response interrupted", "session", id, "id", messageID, "err", err)
	}
}

// needsConnection reports a download that failed only because whatsmeow had to
// fetch its media host list over a websocket that is down.
func needsConnection(err error) bool {
	return err != nil && (errors.Is(err, whatsmeow.ErrNotConnected) || errors.Is(err, whatsmeow.ErrIQDisconnected))
}

func rewind(f *os.File) error {
	if err := f.Truncate(0); err != nil {
		return err
	}
	_, err := f.Seek(0, io.SeekStart)
	return err
}

// isMediaGone reports WhatsApp errors meaning the media will never be downloadable again.
func isMediaGone(err error) bool {
	return errors.Is(err, whatsmeow.ErrMediaDownloadFailedWith403) ||
		errors.Is(err, whatsmeow.ErrMediaDownloadFailedWith404) ||
		errors.Is(err, whatsmeow.ErrMediaDownloadFailedWith410) ||
		errors.Is(err, whatsmeow.ErrNoURLPresent) ||
		errors.Is(err, whatsmeow.ErrNothingDownloadableFound)
}

// contentDisposition renders `attachment; filename="…"` with an ASCII-safe
// fallback plus the exact name as RFC 5987 filename* (which Rails' Down gem
// prefers; everything but unreserved characters is percent-encoded so its
// CGI.unescape cannot turn '+' into a space).
func contentDisposition(name string) string {
	if name == "" {
		name = "file"
	}
	ascii := strings.Map(func(r rune) rune {
		switch {
		case r < 0x20 || r > 0x7e, r == '"', r == '\\', r == '%':
			return '_'
		}
		return r
	}, name)
	var enc strings.Builder
	for _, b := range []byte(name) {
		switch {
		case b >= 'A' && b <= 'Z', b >= 'a' && b <= 'z', b >= '0' && b <= '9', b == '-', b == '.', b == '_', b == '~':
			enc.WriteByte(b)
		default:
			enc.WriteString("%" + strings.ToUpper(strconv.FormatInt(int64(b)|0x100, 16)[1:]))
		}
	}
	return `attachment; filename="` + ascii + `"; filename*=UTF-8''` + enc.String()
}
