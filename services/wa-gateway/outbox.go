package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"strconv"
	"sync"
	"time"
)

const (
	outboxMaxAge     = 48 * time.Hour
	maxBackoff       = 5 * time.Minute
	deliveryTimeout  = 30 * time.Second
	storeRetryDelay  = 5 * time.Second
	enqueueAttempts  = 3
	enqueueRetryWait = 200 * time.Millisecond
)

// errUnencodable marks a webhook that can never be encoded; retrying is pointless.
var errUnencodable = errors.New("webhook payload cannot be encoded")

type outboxRow struct {
	ID            int64
	SessionID     string
	Payload       []byte
	Attempts      int
	NextAttemptAt time.Time
	CreatedAt     time.Time
}

type outboxStore interface {
	EnqueueOutbox(ctx context.Context, sessionID string, payload []byte, at time.Time) (int64, error)
	HeadOutbox(ctx context.Context, sessionID string) (outboxRow, bool, error)
	DeleteOutbox(ctx context.Context, id int64) error
	RescheduleOutbox(ctx context.Context, id int64, attempts int, next time.Time) error
	OutboxSessions(ctx context.Context) ([]string, error)
}

type outcome int

const (
	outcomeDone outcome = iota
	outcomeDrop
	outcomeRetry
)

func (o outcome) String() string {
	switch o {
	case outcomeDone:
		return "done"
	case outcomeDrop:
		return "drop"
	default:
		return "retry"
	}
}

// Outbox delivers webhooks durably and in order per session: rows live in
// gw_outbox until Rails accepted them (or they are dropped), and a session's
// next row is only sent after the previous one is finished.
type Outbox struct {
	store   outboxStore
	baseURL string
	secret  []byte
	client  *http.Client
	now     func() time.Time
	backoff func(attempts int) time.Duration
	maxAge  time.Duration

	mu      sync.Mutex
	ctx     context.Context
	cancel  context.CancelFunc
	workers map[string]chan struct{} // session id -> wake-up signal
	wg      sync.WaitGroup
}

func newOutbox(store outboxStore, baseURL, secret string) *Outbox {
	return &Outbox{
		store:   store,
		baseURL: baseURL,
		secret:  []byte(secret),
		client: &http.Client{
			Timeout: deliveryTimeout,
			// A redirect means a misconfigured URL; following it would turn the POST into a GET.
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		},
		now:     time.Now,
		backoff: backoff,
		maxAge:  outboxMaxAge,
		workers: make(map[string]chan struct{}),
	}
}

// backoff is min(2^attempts s, 300 s).
func backoff(attempts int) time.Duration {
	if attempts < 0 {
		attempts = 0
	}
	if attempts >= 9 { // 2^9 s > 300 s; also avoids overflow
		return maxBackoff
	}
	return min(time.Duration(1<<attempts)*time.Second, maxBackoff)
}

// signature is "sha256=" + hex(HMAC-SHA256(secret, "<timestamp>.<raw body>")).
func signature(secret []byte, timestamp string, body []byte) string {
	mac := hmac.New(sha256.New, secret)
	mac.Write([]byte(timestamp))
	mac.Write([]byte{'.'})
	mac.Write(body)
	return "sha256=" + hex.EncodeToString(mac.Sum(nil))
}

// classifyStatus maps Rails' response: 2xx done; 404/410 drop (inbox gone);
// 401, 429, 5xx retry; any other 4xx drop. Redirects are retried (misconfiguration).
func classifyStatus(code int) outcome {
	switch {
	case code >= 200 && code < 300:
		return outcomeDone
	case code == http.StatusUnauthorized, code == http.StatusTooManyRequests:
		return outcomeRetry
	case code >= 400 && code < 500:
		return outcomeDrop
	default:
		return outcomeRetry
	}
}

func marshalBody(body webhookBody) ([]byte, error) {
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	if err := enc.Encode(body); err != nil {
		return nil, err
	}
	return bytes.TrimRight(buf.Bytes(), "\n"), nil
}

// Start launches workers for sessions with undelivered rows.
func (o *Outbox) Start(parent context.Context) error {
	o.mu.Lock()
	o.ctx, o.cancel = context.WithCancel(parent)
	o.mu.Unlock()
	ids, err := o.store.OutboxSessions(parent)
	if err != nil {
		return err
	}
	for _, id := range ids {
		o.kick(id)
	}
	return nil
}

// Stop stops the workers; undelivered rows stay in the table for the next start.
func (o *Outbox) Stop() {
	o.mu.Lock()
	if o.cancel != nil {
		o.cancel()
	}
	o.mu.Unlock()
	o.wg.Wait()
}

// Enqueue stores a webhook and wakes the session's worker.
func (o *Outbox) Enqueue(ctx context.Context, sessionID string, body webhookBody) error {
	payload, err := marshalBody(body)
	if err != nil {
		return fmt.Errorf("%w: %v", errUnencodable, err)
	}
	for attempt := 1; ; attempt++ {
		_, err = o.store.EnqueueOutbox(ctx, sessionID, payload, o.now())
		if err == nil {
			o.kick(sessionID)
			return nil
		}
		if attempt == enqueueAttempts {
			return err
		}
		select {
		case <-ctx.Done():
			return err
		case <-time.After(time.Duration(attempt) * enqueueRetryWait):
		}
	}
}

func (o *Outbox) kick(sessionID string) {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.ctx == nil || o.ctx.Err() != nil {
		return // not running; the row is picked up by the next Start
	}
	if wake, ok := o.workers[sessionID]; ok {
		select {
		case wake <- struct{}{}:
		default:
		}
		return
	}
	wake := make(chan struct{}, 1)
	o.workers[sessionID] = wake
	o.wg.Add(1)
	go o.run(o.ctx, sessionID, wake)
}

func (o *Outbox) run(ctx context.Context, sessionID string, wake chan struct{}) {
	defer o.wg.Done()
	for {
		if ctx.Err() != nil {
			o.removeWorker(sessionID)
			return
		}
		row, ok, err := o.store.HeadOutbox(ctx, sessionID)
		if err != nil {
			if ctx.Err() == nil {
				slog.Error("outbox read failed", "session", sessionID, "err", err)
			}
			o.wait(ctx, storeRetryDelay, wake)
			continue
		}
		if !ok {
			o.mu.Lock()
			select {
			case <-wake: // enqueued while we looked: go again
				o.mu.Unlock()
				continue
			default:
			}
			delete(o.workers, sessionID)
			o.mu.Unlock()
			return
		}
		now := o.now()
		if now.Sub(row.CreatedAt) > o.maxAge {
			slog.Error("dropping webhook not delivered within 48 h", "session", sessionID, "outbox_id", row.ID, "attempts", row.Attempts)
			o.finish(ctx, row)
			continue
		}
		if wait := row.NextAttemptAt.Sub(now); wait > 0 {
			o.wait(ctx, wait, wake)
			continue
		}
		result, detail := o.deliver(ctx, sessionID, row.Payload)
		if ctx.Err() != nil {
			continue // shutting down: this attempt does not count
		}
		switch result {
		case outcomeDone:
			o.finish(ctx, row)
		case outcomeDrop:
			slog.Error("webhook rejected; dropping it", "session", sessionID, "outbox_id", row.ID, "response", detail)
			o.finish(ctx, row)
		case outcomeRetry:
			attempts := row.Attempts + 1
			delay := o.backoff(attempts)
			slog.Warn("webhook delivery failed; will retry", "session", sessionID, "outbox_id", row.ID,
				"attempts", attempts, "retry_in", delay.String(), "response", detail)
			if err := o.store.RescheduleOutbox(ctx, row.ID, attempts, now.Add(delay)); err != nil && ctx.Err() == nil {
				slog.Error("outbox update failed", "session", sessionID, "err", err)
				o.wait(ctx, storeRetryDelay, wake)
			}
		}
	}
}

func (o *Outbox) finish(ctx context.Context, row outboxRow) {
	if err := o.store.DeleteOutbox(ctx, row.ID); err != nil && ctx.Err() == nil {
		slog.Error("outbox delete failed", "session", row.SessionID, "err", err)
		select {
		case <-ctx.Done():
		case <-time.After(storeRetryDelay):
		}
	}
}

// wait sleeps for d, until a wake-up (which only re-checks the head row) or shutdown.
func (o *Outbox) wait(ctx context.Context, d time.Duration, wake chan struct{}) {
	t := time.NewTimer(d)
	defer t.Stop()
	select {
	case <-ctx.Done():
	case <-t.C:
	case <-wake:
	}
}

func (o *Outbox) removeWorker(sessionID string) {
	o.mu.Lock()
	delete(o.workers, sessionID)
	o.mu.Unlock()
}

// deliver POSTs one signed webhook to <base>/<session id>.
func (o *Outbox) deliver(ctx context.Context, sessionID string, payload []byte) (outcome, string) {
	target := o.baseURL + "/" + url.PathEscape(sessionID)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, target, bytes.NewReader(payload))
	if err != nil {
		return outcomeRetry, err.Error()
	}
	ts := strconv.FormatInt(o.now().Unix(), 10)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Tuntas-Timestamp", ts)
	req.Header.Set("X-Tuntas-Signature", signature(o.secret, ts, payload))
	req.Header.Set("X-Forwarded-Proto", "https") // keeps FORCE_SSL from redirecting the internal call
	req.Header.Set("User-Agent", "tuntas-wa-gateway")
	resp, err := o.client.Do(req)
	if err != nil {
		return outcomeRetry, err.Error()
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 64<<10))
	_ = resp.Body.Close()
	return classifyStatus(resp.StatusCode), fmt.Sprintf("HTTP %d", resp.StatusCode)
}
