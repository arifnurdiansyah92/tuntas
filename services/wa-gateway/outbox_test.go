package main

import (
	"context"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strconv"
	"sync"
	"testing"
	"time"
)

func TestSignatureVector(t *testing.T) {
	got := signature([]byte("test-secret"), "1765260000", []byte(`{"event":"session"}`))
	want := "sha256=5297d079e42d769d3f8d4dcdf9c8d170c1237fd428d7e97e46338c5948493419"
	if got != want {
		t.Fatalf("signature = %s, want %s", got, want)
	}
}

func TestDeliverySignsAndPostsToSessionURL(t *testing.T) {
	var got *http.Request
	var body []byte
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		got = r
		body, _ = io.ReadAll(r.Body)
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()

	o := newOutbox(newMemStore(), srv.URL+"/webhooks/whatsapp_web", testSecret)
	o.now = func() time.Time { return time.Unix(1765260000, 0) }
	payload := []byte(`{"event":"session"}`)
	if res, detail := o.deliver(context.Background(), fixtureSID, payload); res != outcomeDone {
		t.Fatalf("outcome = %v (%s)", res, detail)
	}
	if got.Method != http.MethodPost || got.URL.Path != "/webhooks/whatsapp_web/"+fixtureSID {
		t.Fatalf("request = %s %s", got.Method, got.URL.Path)
	}
	if string(body) != string(payload) {
		t.Fatalf("body = %s", body)
	}
	h := got.Header
	if h.Get("Content-Type") != "application/json" || h.Get("X-Forwarded-Proto") != "https" || h.Get("X-Tuntas-Timestamp") != "1765260000" {
		t.Fatalf("headers = %v", h)
	}
	if h.Get("X-Tuntas-Signature") != "sha256=5297d079e42d769d3f8d4dcdf9c8d170c1237fd428d7e97e46338c5948493419" {
		t.Fatalf("signature header = %s", h.Get("X-Tuntas-Signature"))
	}
}

func TestDeliveryOutcome(t *testing.T) {
	cases := []struct {
		status int
		want   outcome
	}{
		{200, outcomeDone},
		{202, outcomeDone},
		{204, outcomeDone},
		{404, outcomeDrop},
		{410, outcomeDrop},
		{422, outcomeDrop},
		{400, outcomeDrop},
		{403, outcomeDrop},
		{401, outcomeRetry},
		{429, outcomeRetry},
		{500, outcomeRetry},
		{502, outcomeRetry},
		{503, outcomeRetry},
		{302, outcomeRetry}, // a redirect is never followed (it would turn the POST into a GET)
	}
	for _, tc := range cases {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if tc.status == 302 {
				http.Redirect(w, r, "https://example.invalid/", http.StatusFound)
				return
			}
			w.WriteHeader(tc.status)
		}))
		o := newOutbox(newMemStore(), srv.URL, testSecret)
		if got, detail := o.deliver(context.Background(), "s1", []byte(`{}`)); got != tc.want {
			t.Errorf("HTTP %d: outcome = %v (%s), want %v", tc.status, got, detail, tc.want)
		}
		srv.Close()
	}

	// Network error: nothing listens on the port any more.
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	addr := ln.Addr().String()
	_ = ln.Close()
	o := newOutbox(newMemStore(), "http://"+addr, testSecret)
	if got, _ := o.deliver(context.Background(), "s1", []byte(`{}`)); got != outcomeRetry {
		t.Errorf("network error: outcome = %v, want retry", got)
	}
}

func TestBackoffCapsAtFiveMinutes(t *testing.T) {
	cases := map[int]time.Duration{
		0: time.Second, 1: 2 * time.Second, 2: 4 * time.Second, 5: 32 * time.Second, 8: 256 * time.Second,
		9: 300 * time.Second, 10: 300 * time.Second, 64: 300 * time.Second, 1000: 300 * time.Second,
	}
	for attempts, want := range cases {
		if got := backoff(attempts); got != want {
			t.Errorf("backoff(%d) = %v, want %v", attempts, got, want)
		}
	}
}

// webhookSink records delivered bodies; failFirst makes the first N requests fail with status.
type webhookSink struct {
	mu        sync.Mutex
	failFirst int
	status    int
	seen      []string
	delivered []string
}

func (s *webhookSink) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	body, _ := io.ReadAll(r.Body)
	s.mu.Lock()
	defer s.mu.Unlock()
	s.seen = append(s.seen, r.URL.Path+" "+string(body))
	if s.failFirst > 0 {
		s.failFirst--
		w.WriteHeader(s.status)
		return
	}
	s.delivered = append(s.delivered, r.URL.Path+" "+string(body))
}

func (s *webhookSink) snapshot() (seen, delivered []string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return append([]string(nil), s.seen...), append([]string(nil), s.delivered...)
}

func TestOutboxKeepsOrderAfterRetry(t *testing.T) {
	db := testDatabase(t)
	st := &pgStore{db: db}
	sink := &webhookSink{failFirst: 1, status: http.StatusServiceUnavailable}
	srv := httptest.NewServer(sink)
	defer srv.Close()

	o := newOutbox(st, srv.URL+"/hooks", testSecret)
	o.backoff = func(int) time.Duration { return 150 * time.Millisecond }
	ctx := context.Background()
	// Queued while the outbox is stopped (e.g. Rails was down during a deploy).
	for i := 1; i <= 3; i++ {
		if err := o.Enqueue(ctx, "s1", webhookBody{Event: "message", SessionID: "s1", Data: map[string]int{"n": i}}); err != nil {
			t.Fatal(err)
		}
	}
	if err := o.Start(ctx); err != nil {
		t.Fatal(err)
	}
	defer o.Stop()
	// Arrives while the first one is waiting for its retry.
	waitFor(t, "first attempt", func() bool { seen, _ := sink.snapshot(); return len(seen) >= 1 })
	if err := o.Enqueue(ctx, "s1", webhookBody{Event: "message", SessionID: "s1", Data: map[string]int{"n": 4}}); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "all delivered", func() bool { _, d := sink.snapshot(); return len(d) == 4 })

	seen, delivered := sink.snapshot()
	for i, d := range delivered {
		want := `/hooks/s1 {"event":"message","session_id":"s1","data":{"n":` + strconv.Itoa(i+1) + `}}`
		if d != want {
			t.Fatalf("delivery %d = %s, want %s", i, d, want)
		}
	}
	if len(seen) != 5 || seen[0] != delivered[0] {
		t.Fatalf("attempts = %v, want the failed first webhook retried before the rest", seen)
	}
	// A row is deleted once Rails' response arrives, just after the sink saw it.
	waitFor(t, "outbox drained", func() bool {
		var left int
		return db.QueryRow(`SELECT count(*) FROM gw_outbox`).Scan(&left) == nil && left == 0
	})
}

func TestOutboxDropsAndKeepsGoing(t *testing.T) {
	st := newMemStore()
	sink := &webhookSink{failFirst: 1, status: http.StatusUnprocessableEntity}
	srv := httptest.NewServer(sink)
	defer srv.Close()
	o := newOutbox(st, srv.URL, testSecret)
	ctx := context.Background()
	if err := o.Start(ctx); err != nil {
		t.Fatal(err)
	}
	defer o.Stop()
	for i := 1; i <= 2; i++ {
		_ = o.Enqueue(ctx, "s1", webhookBody{Event: "status", SessionID: "s1", Data: i})
	}
	waitFor(t, "queue drained", func() bool { return st.outboxLen() == 0 })
	seen, delivered := sink.snapshot()
	if len(seen) != 2 || len(delivered) != 1 {
		t.Fatalf("seen %v delivered %v: a 422 must be dropped, not retried", seen, delivered)
	}
}

func TestOutboxGivesUpAfter48Hours(t *testing.T) {
	st := newMemStore()
	sink := &webhookSink{}
	srv := httptest.NewServer(sink)
	defer srv.Close()
	old := time.Now().Add(-49 * time.Hour)
	_, _ = st.EnqueueOutbox(context.Background(), "s1", []byte(`{"old":true}`), old)
	_, _ = st.EnqueueOutbox(context.Background(), "s1", []byte(`{"new":true}`), time.Now())
	o := newOutbox(st, srv.URL, testSecret)
	if err := o.Start(context.Background()); err != nil {
		t.Fatal(err)
	}
	defer o.Stop()
	waitFor(t, "queue drained", func() bool { return st.outboxLen() == 0 })
	if _, delivered := sink.snapshot(); len(delivered) != 1 || delivered[0] != `/s1 {"new":true}` {
		t.Fatalf("delivered = %v, want only the recent webhook", delivered)
	}
}

func TestOutboxSessionsAreIndependent(t *testing.T) {
	st := newMemStore()
	var mu sync.Mutex
	var order []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/stuck" {
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		mu.Lock()
		order = append(order, r.URL.Path)
		mu.Unlock()
	}))
	defer srv.Close()
	o := newOutbox(st, srv.URL, testSecret)
	o.backoff = func(int) time.Duration { return time.Hour }
	ctx := context.Background()
	if err := o.Start(ctx); err != nil {
		t.Fatal(err)
	}
	defer o.Stop()
	_ = o.Enqueue(ctx, "stuck", webhookBody{Event: "session", SessionID: "stuck"})
	_ = o.Enqueue(ctx, "fine", webhookBody{Event: "session", SessionID: "fine"})
	waitFor(t, "other session delivered", func() bool { mu.Lock(); defer mu.Unlock(); return len(order) == 1 })
}
