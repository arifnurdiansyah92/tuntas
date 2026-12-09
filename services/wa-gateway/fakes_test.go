package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"sort"
	"strings"
	"sync"
	"testing"
	"time"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
)

const (
	testSecret    = "test-secret"
	fixtureSID    = "8d7d2c1e-0000-4000-8000-000000000001"
	businessPhone = "6285000000001"
	customerPhone = "6281234567890"
	customerLID   = "123456789012345"
)

func TestMain(m *testing.M) {
	flag.Parse()
	if !testing.Verbose() {
		slog.SetDefault(slog.New(slog.NewTextHandler(io.Discard, nil)))
	}
	os.Exit(m.Run())
}

// --- fake whatsmeow client ---

type fakeSent struct {
	to  types.JID
	msg *waE2E.Message
	id  string
}

type fakeUpload struct {
	data      []byte
	mediaType whatsmeow.MediaType
}

type fakeClient struct {
	mu    sync.Mutex
	hooks clientHooks
	qr    chan whatsmeow.QRChannelItem

	own      types.JID
	ownLID   types.JID
	pushName string
	loggedIn bool

	connectErr error
	logoutErr  error
	sendErr    error
	sendTime   time.Time
	dlData     []byte
	dlErr      error
	dlErrs     []error // returned by the next downloads, in order, before dlErr

	connects, disconnects, logouts int
	resets, downloads              int
	pnToLID                        map[string]string
	contacts                       map[string]types.ContactInfo
	sent                           []fakeSent
	uploads                        []fakeUpload
	idSeq                          int
}

func newFakeClient(hooks clientHooks) *fakeClient {
	return &fakeClient{
		hooks:    hooks,
		qr:       make(chan whatsmeow.QRChannelItem, 8),
		pnToLID:  map[string]string{},
		contacts: map[string]types.ContactInfo{},
		sendTime: time.UnixMilli(1765260300000),
	}
}

func (c *fakeClient) Connect() error {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.connects++
	return c.connectErr
}

func (c *fakeClient) Disconnect() {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.disconnects++
	c.loggedIn = false
}

func (c *fakeClient) IsLoggedIn() bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.loggedIn
}

func (c *fakeClient) GetQRChannel(context.Context) (<-chan whatsmeow.QRChannelItem, error) {
	return c.qr, nil
}

func (c *fakeClient) Logout(context.Context) error {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.logouts++
	if c.logoutErr != nil {
		return c.logoutErr
	}
	c.loggedIn = false
	return nil
}

func (c *fakeClient) OwnJID() types.JID {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.own
}

func (c *fakeClient) OwnLID() types.JID {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.ownLID
}

func (c *fakeClient) PushName() string {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.pushName
}

func (c *fakeClient) PNForLID(_ context.Context, lid types.JID) types.JID {
	c.mu.Lock()
	defer c.mu.Unlock()
	for pn, l := range c.pnToLID {
		if l == lid.User {
			return types.NewJID(pn, types.DefaultUserServer)
		}
	}
	return types.EmptyJID
}

func (c *fakeClient) LIDForPN(_ context.Context, pn types.JID) types.JID {
	c.mu.Lock()
	defer c.mu.Unlock()
	if l, ok := c.pnToLID[pn.User]; ok {
		return types.NewJID(l, types.HiddenUserServer)
	}
	return types.EmptyJID
}

func (c *fakeClient) Contact(_ context.Context, jid types.JID) types.ContactInfo {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.contacts[jid.String()]
}

func (c *fakeClient) GenerateMessageID() string {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.idSeq++
	return fmt.Sprintf("3EB0SENT%012d", c.idSeq)
}

func (c *fakeClient) SendMessage(_ context.Context, to types.JID, msg *waE2E.Message, id string) (whatsmeow.SendResponse, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.sendErr != nil {
		return whatsmeow.SendResponse{}, c.sendErr
	}
	c.sent = append(c.sent, fakeSent{to: to, msg: msg, id: id})
	return whatsmeow.SendResponse{ID: id, Timestamp: c.sendTime}, nil
}

func (c *fakeClient) Upload(_ context.Context, data []byte, mt whatsmeow.MediaType) (whatsmeow.UploadResponse, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.uploads = append(c.uploads, fakeUpload{data: data, mediaType: mt})
	return whatsmeow.UploadResponse{
		URL: "https://mmg.whatsapp.net/x", DirectPath: "/v/x", MediaKey: []byte("key"),
		FileEncSHA256: []byte("enc"), FileSHA256: []byte("sha"), FileLength: uint64(len(data)),
	}, nil
}

func (c *fakeClient) ResetConnection() {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.resets++
}

func (c *fakeClient) DownloadToFile(_ context.Context, _ *waE2E.Message, f *os.File) error {
	c.mu.Lock()
	c.downloads++
	data, err := c.dlData, c.dlErr
	if len(c.dlErrs) > 0 {
		err, c.dlErrs = c.dlErrs[0], c.dlErrs[1:]
	}
	c.mu.Unlock()
	if err != nil {
		return err
	}
	_, werr := f.Write(data)
	return werr
}

// emit delivers an event like whatsmeow's dispatcher does and returns the
// handler's success status (false makes whatsmeow withhold the message receipt).
func (c *fakeClient) emit(evt any) bool {
	if c.hooks.OnEvent != nil {
		return c.hooks.OnEvent(evt)
	}
	return true
}

// pair simulates a scan the way whatsmeow handles it: PrePairCallback first,
// then either PairError ("error" QR item) or PairSuccess ("success" QR item).
func (c *fakeClient) pair(jid types.JID) bool {
	if c.hooks.PrePair != nil && !c.hooks.PrePair(jid) {
		c.emit(&events.PairError{ID: jid, Error: whatsmeow.ErrPairRejectedLocally})
		c.qr <- whatsmeow.QRChannelItem{Event: whatsmeow.QRChannelEventError, Error: whatsmeow.ErrPairRejectedLocally}
		return false
	}
	c.forcePair(jid)
	return true
}

// forcePair simulates a PairSuccess that got past PrePairCallback.
func (c *fakeClient) forcePair(jid types.JID) {
	c.mu.Lock()
	c.own = jid
	c.mu.Unlock()
	c.emit(&events.PairSuccess{ID: jid})
	c.qr <- whatsmeow.QRChannelSuccess
}

// login simulates the reconnect after pairing (or a resumed session) completing.
func (c *fakeClient) login() {
	c.mu.Lock()
	c.loggedIn = true
	c.mu.Unlock()
	c.emit(&events.Connected{})
}

func (c *fakeClient) counts() (connects, disconnects, logouts int) {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.connects, c.disconnects, c.logouts
}

func (c *fakeClient) resetCount() int {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.resets
}

func (c *fakeClient) downloadCount() int {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.downloads
}

func (c *fakeClient) sentMessages() []fakeSent {
	c.mu.Lock()
	defer c.mu.Unlock()
	return append([]fakeSent(nil), c.sent...)
}

// --- fake factory ---

type fakeFactory struct {
	mu        sync.Mutex
	devices   map[string]bool
	clients   []*fakeClient
	deleted   []string
	configure func(*fakeClient)
}

func newFakeFactory() *fakeFactory {
	return &fakeFactory{devices: map[string]bool{}}
}

func (f *fakeFactory) NewClient(_ context.Context, _ string, device types.JID, hooks clientHooks) (waClient, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if !device.IsEmpty() && !f.devices[device.String()] {
		return nil, errDeviceNotFound
	}
	c := newFakeClient(hooks)
	c.own = device
	if f.configure != nil {
		f.configure(c)
	}
	f.clients = append(f.clients, c)
	return c, nil
}

func (f *fakeFactory) DeleteDevice(_ context.Context, device types.JID) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.deleted = append(f.deleted, device.String())
	delete(f.devices, device.String())
	return nil
}

func (f *fakeFactory) DeviceJIDs(context.Context) ([]types.JID, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	var out []types.JID
	for s := range f.devices {
		jid, _ := types.ParseJID(s)
		out = append(out, jid)
	}
	return out, nil
}

func (f *fakeFactory) clientCount() int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return len(f.clients)
}

func (f *fakeFactory) client(i int) *fakeClient {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.clients[i]
}

func (f *fakeFactory) wasDeleted(jid string) bool {
	f.mu.Lock()
	defer f.mu.Unlock()
	for _, d := range f.deleted {
		if d == jid {
			return true
		}
	}
	return false
}

// --- in-memory store ---

type memStore struct {
	mu        sync.Mutex
	failTouch error // injected TouchChats failure
	failMedia error // injected PutMedia failure
	sessions  map[string]sessionRow
	chats     map[string]time.Time
	media     map[string]mediaRow
	outbox    []outboxRow
	nextID    int64
}

func newMemStore() *memStore {
	return &memStore{sessions: map[string]sessionRow{}, chats: map[string]time.Time{}, media: map[string]mediaRow{}}
}

func (s *memStore) UpsertSession(_ context.Context, id, expectedPhone string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	r := s.sessions[id]
	r.ID, r.ExpectedPhone = id, expectedPhone
	s.sessions[id] = r
	return nil
}

func (s *memStore) LoadSessions(context.Context) ([]sessionRow, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	var out []sessionRow
	for _, r := range s.sessions {
		out = append(out, r)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].ID < out[j].ID })
	return out, nil
}

func (s *memStore) SetSessionJID(_ context.Context, id, jid string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if r, ok := s.sessions[id]; ok {
		r.JID = jid
		s.sessions[id] = r
	}
	return nil
}

func (s *memStore) SetSessionError(_ context.Context, id, code string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if r, ok := s.sessions[id]; ok {
		r.LastError = code
		s.sessions[id] = r
	}
	return nil
}

func (s *memStore) DeleteSession(_ context.Context, id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.sessions, id)
	for k := range s.chats {
		if strings.HasPrefix(k, id+"|") {
			delete(s.chats, k)
		}
	}
	for k := range s.media {
		if strings.HasPrefix(k, id+"|") {
			delete(s.media, k)
		}
	}
	kept := s.outbox[:0]
	for _, r := range s.outbox {
		if r.SessionID != id {
			kept = append(kept, r)
		}
	}
	s.outbox = kept
	return nil
}

func (s *memStore) row(id string) (sessionRow, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	r, ok := s.sessions[id]
	return r, ok
}

func (s *memStore) TouchChats(_ context.Context, sessionID string, jids []string, at time.Time) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.failTouch != nil {
		return s.failTouch
	}
	for _, j := range jids {
		if at.After(s.chats[sessionID+"|"+j]) {
			s.chats[sessionID+"|"+j] = at
		}
	}
	return nil
}

func (s *memStore) InWindow(_ context.Context, sessionID string, jids []string, since time.Time) (bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, j := range jids {
		if at, ok := s.chats[sessionID+"|"+j]; ok && !at.Before(since) {
			return true, nil
		}
	}
	return false, nil
}

func (s *memStore) chatAt(sessionID, jid string) (time.Time, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	at, ok := s.chats[sessionID+"|"+jid]
	return at, ok
}

func (s *memStore) PutMedia(_ context.Context, m mediaRow) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.failMedia != nil {
		return s.failMedia
	}
	if _, ok := s.media[m.SessionID+"|"+m.MessageID]; !ok {
		s.media[m.SessionID+"|"+m.MessageID] = m
	}
	return nil
}

func (s *memStore) GetMedia(_ context.Context, sessionID, messageID string) (mediaRow, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	m, ok := s.media[sessionID+"|"+messageID]
	return m, ok, nil
}

func (s *memStore) EnqueueOutbox(_ context.Context, sessionID string, payload []byte, at time.Time) (int64, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.nextID++
	s.outbox = append(s.outbox, outboxRow{ID: s.nextID, SessionID: sessionID, Payload: payload, NextAttemptAt: at, CreatedAt: at})
	return s.nextID, nil
}

func (s *memStore) HeadOutbox(_ context.Context, sessionID string) (outboxRow, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, r := range s.outbox {
		if r.SessionID == sessionID {
			return r, true, nil
		}
	}
	return outboxRow{}, false, nil
}

func (s *memStore) DeleteOutbox(_ context.Context, id int64) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	for i, r := range s.outbox {
		if r.ID == id {
			s.outbox = append(s.outbox[:i], s.outbox[i+1:]...)
			break
		}
	}
	return nil
}

func (s *memStore) RescheduleOutbox(_ context.Context, id int64, attempts int, next time.Time) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	for i := range s.outbox {
		if s.outbox[i].ID == id {
			s.outbox[i].Attempts, s.outbox[i].NextAttemptAt = attempts, next
		}
	}
	return nil
}

func (s *memStore) OutboxSessions(context.Context) ([]string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	seen := map[string]bool{}
	var out []string
	for _, r := range s.outbox {
		if !seen[r.SessionID] {
			seen[r.SessionID] = true
			out = append(out, r.SessionID)
		}
	}
	return out, nil
}

func (s *memStore) outboxLen() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.outbox)
}

// --- webhook recorder ---

type recorder struct {
	mu     sync.Mutex
	fail   error // injected Enqueue failure (gw_outbox insert)
	bodies []webhookBody
}

func (r *recorder) Enqueue(_ context.Context, _ string, body webhookBody) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.fail != nil {
		return r.fail
	}
	r.bodies = append(r.bodies, body)
	return nil
}

func (r *recorder) setFail(err error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.fail = err
}

func (r *recorder) all() []webhookBody {
	r.mu.Lock()
	defer r.mu.Unlock()
	return append([]webhookBody(nil), r.bodies...)
}

func (r *recorder) ofEvent(event string) []webhookBody {
	var out []webhookBody
	for _, b := range r.all() {
		if b.Event == event {
			out = append(out, b)
		}
	}
	return out
}

func (r *recorder) sessionStatuses() []SessionStatus {
	var out []SessionStatus
	for _, b := range r.ofEvent("session") {
		out = append(out, b.Data.(SessionStatus))
	}
	return out
}

// --- harness ---

type harness struct {
	m   *Manager
	ff  *fakeFactory
	st  *memStore
	rec *recorder
	api http.Handler
}

func newHarness(t *testing.T) *harness {
	t.Helper()
	h := &harness{ff: newFakeFactory(), st: newMemStore(), rec: &recorder{}}
	h.m = newManager(h.st, h.ff, h.rec)
	h.api = newAPI(h.m, testSecret).Handler()
	t.Cleanup(h.m.cancel)
	return h
}

// pairSession runs the real connect → QR → PairSuccess → Connected flow.
func (h *harness) pairSession(t *testing.T, id, phone string) *fakeClient {
	t.Helper()
	n := h.ff.clientCount()
	if _, err := h.m.Connect(context.Background(), id, phone); err != nil {
		t.Fatalf("connect: %v", err)
	}
	waitFor(t, "pairing client created", func() bool { return h.ff.clientCount() == n+1 })
	c := h.ff.client(n)
	waitFor(t, "pairing client connected", func() bool { c1, _, _ := c.counts(); return c1 == 1 })
	if !c.pair(types.NewADJID(phone, 0, 1)) {
		t.Fatalf("pairing with the expected phone was refused")
	}
	waitFor(t, "status connecting", func() bool { return h.m.Status(id).Status == statusConnecting })
	c.login()
	waitFor(t, "status connected", func() bool { return h.m.Status(id).Status == statusConnected })
	return c
}

func (h *harness) do(t *testing.T, method, path string, body io.Reader, headers map[string]string) *httptest.ResponseRecorder {
	t.Helper()
	req := httptest.NewRequest(method, path, body)
	req.Header.Set("Authorization", "Bearer "+testSecret)
	for k, v := range headers {
		if v == "" {
			req.Header.Del(k)
		} else {
			req.Header.Set(k, v)
		}
	}
	rec := httptest.NewRecorder()
	h.api.ServeHTTP(rec, req)
	return rec
}

func waitFor(t *testing.T, what string, cond func() bool) {
	t.Helper()
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		if cond() {
			return
		}
		time.Sleep(2 * time.Millisecond)
	}
	t.Fatalf("timed out waiting for: %s", what)
}

// --- JSON helpers ---

func loadFixture(t *testing.T, name string) any {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join("testdata", "contract", name+".json"))
	if err != nil {
		t.Fatalf("read fixture: %v", err)
	}
	var v any
	if err := json.Unmarshal(raw, &v); err != nil {
		t.Fatalf("parse fixture %s: %v", name, err)
	}
	return v
}

func toJSONValue(t *testing.T, v any) any {
	t.Helper()
	var raw []byte
	var err error
	if b, ok := v.(webhookBody); ok {
		raw, err = marshalBody(b)
	} else {
		raw, err = json.Marshal(v)
	}
	if err != nil {
		t.Fatalf("marshal: %v", err)
	}
	var out any
	if err := json.Unmarshal(raw, &out); err != nil {
		t.Fatalf("unmarshal: %v", err)
	}
	return out
}

func assertMatchesFixture(t *testing.T, name string, got any) {
	t.Helper()
	want := loadFixture(t, name)
	gotV := toJSONValue(t, got)
	if !reflect.DeepEqual(want, gotV) {
		w, _ := json.MarshalIndent(want, "", "  ")
		g, _ := json.MarshalIndent(gotV, "", "  ")
		t.Fatalf("payload does not match %s.json\nwant:\n%s\ngot:\n%s", name, w, g)
	}
}

func decodeJSON(t *testing.T, rec *httptest.ResponseRecorder) map[string]any {
	t.Helper()
	var v map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &v); err != nil {
		t.Fatalf("response is not JSON (%d): %q", rec.Code, rec.Body.String())
	}
	return v
}
