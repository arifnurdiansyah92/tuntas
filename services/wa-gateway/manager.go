package main

import (
	"context"
	"errors"
	"log/slog"
	"regexp"
	"sync"
	"time"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
)

// Session statuses.
const (
	statusNotPaired    = "not_paired"
	statusPairing      = "pairing"
	statusConnecting   = "connecting"
	statusConnected    = "connected"
	statusDisconnected = "disconnected"
)

// Session error codes: the last terminal event.
const (
	errQRTimeout      = "qr_timeout"
	errPhoneMismatch  = "phone_mismatch"
	errLoggedOut      = "logged_out"
	errStreamReplaced = "stream_replaced"
	errTemporaryBan   = "temporary_ban"
	errClientOutdated = "client_outdated"
	errConnectFailure = "connect_failure"
	errPairingFailed  = "pairing_failed"
)

const (
	echoTTL       = 10 * time.Minute
	replyWindow   = 24*time.Hour + 5*time.Minute
	logoutTimeout = 15 * time.Second
	// strayGrace bounds how long a device we must unlink may take to come
	// online for a proper logout before it is only deleted locally.
	strayGrace = time.Minute
	// After a message could not be queued we reconnect (WhatsApp redelivers
	// unacknowledged messages on connect), backing off while failures last.
	redeliverBase     = 15 * time.Second
	maxRedeliverDelay = 5 * time.Minute
)

var sessionIDPattern = regexp.MustCompile(`^[A-Za-z0-9_-]{1,64}$`)

func validSessionID(id string) bool { return sessionIDPattern.MatchString(id) }

// SessionStatus is returned by the session endpoints and is the data of session webhooks.
type SessionStatus struct {
	ID          string  `json:"id"`
	Status      string  `json:"status"`
	QR          *string `json:"qr"`
	QRExpiresAt *int64  `json:"qr_expires_at"`
	Phone       *string `json:"phone"`
	PushName    *string `json:"push_name"`
	Error       *string `json:"error"`
}

func notPairedStatus(id string) SessionStatus {
	return SessionStatus{ID: id, Status: statusNotPaired}
}

type sessionRow struct {
	ID            string
	JID           string
	ExpectedPhone string
	LastError     string
}

type sessionStore interface {
	UpsertSession(ctx context.Context, id, expectedPhone string) error
	LoadSessions(ctx context.Context) ([]sessionRow, error)
	SetSessionJID(ctx context.Context, id, jid string) error
	SetSessionError(ctx context.Context, id, code string) error
	DeleteSession(ctx context.Context, id string) error
	TouchChats(ctx context.Context, sessionID string, jids []string, at time.Time) error
	InWindow(ctx context.Context, sessionID string, jids []string, since time.Time) (bool, error)
	PutMedia(ctx context.Context, m mediaRow) error
	GetMedia(ctx context.Context, sessionID, messageID string) (mediaRow, bool, error)
}

// enqueuer queues a webhook for durable, in-order delivery.
type enqueuer interface {
	Enqueue(ctx context.Context, sessionID string, body webhookBody) error
}

// Manager owns all sessions. HTTP handlers and whatsmeow event handlers call
// into it concurrently.
type Manager struct {
	store         sessionStore
	factory       clientFactory
	notifier      enqueuer
	now           func() time.Time
	strayGrace    time.Duration
	redeliverBase time.Duration

	ctx    context.Context // cancelled by Shutdown
	cancel context.CancelFunc

	mu       sync.Mutex
	sessions map[string]*Session

	strayMu sync.Mutex
	strays  map[waClient]types.JID // paired devices that must be unlinked
}

func newManager(st sessionStore, f clientFactory, n enqueuer) *Manager {
	ctx, cancel := context.WithCancel(context.Background())
	return &Manager{
		store:         st,
		factory:       f,
		notifier:      n,
		now:           time.Now,
		strayGrace:    strayGrace,
		redeliverBase: redeliverBase,
		ctx:           ctx,
		cancel:        cancel,
		sessions:      make(map[string]*Session),
		strays:        make(map[waClient]types.JID),
	}
}

// Session is one WhatsApp number linked to one Tuntas inbox.
type Session struct {
	id string
	m  *Manager

	opMu   sync.Mutex // serializes connect/logout/delete and whatsmeow Connect calls
	syncMu sync.Mutex // serializes persistence of jid/error and session webhooks

	mu            sync.Mutex
	client        waClient
	status        string
	lastErr       string
	expectedPhone string
	jid           types.JID // paired device JID; empty when not paired
	qr            string
	qrExpires     time.Time
	qrRunning     bool
	qrCancel      context.CancelFunc
	deleted       bool

	redeliverTimer *time.Timer   // pending forced reconnect after a failed message
	redeliverDelay time.Duration // next delay; reset when a message is queued

	// guarded by syncMu
	savedJID   string
	savedErr   string
	sent       bool
	sentStatus string
	sentErr    string

	recent *recentSet // ids sent through the API, for echo suppression
}

func newSession(m *Manager, id string) *Session {
	return &Session{id: id, m: m, status: statusNotPaired, recent: newRecentSet(echoTTL, m.now)}
}

// --- lookup ---

func (m *Manager) session(id string) *Session {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.sessions[id]
}

// lockSession returns the live session for id (created when missing) with opMu held.
func (m *Manager) lockSession(id string) *Session {
	for {
		m.mu.Lock()
		s, ok := m.sessions[id]
		if !ok {
			s = newSession(m, id)
			m.sessions[id] = s
		}
		m.mu.Unlock()
		s.opMu.Lock()
		if !s.isDeleted() {
			return s
		}
		s.opMu.Unlock()
	}
}

// lockExisting is lockSession without creating; nil when the session is unknown.
func (m *Manager) lockExisting(id string) *Session {
	for {
		s := m.session(id)
		if s == nil {
			return nil
		}
		s.opMu.Lock()
		if !s.isDeleted() {
			return s
		}
		s.opMu.Unlock()
	}
}

// Status returns the session status; unknown ids are not_paired (no row is created).
func (m *Manager) Status(id string) SessionStatus {
	if s := m.session(id); s != nil {
		return s.statusSnapshot()
	}
	return notPairedStatus(id)
}

// --- lifecycle ---

// Start loads the session rows, reconnects every paired session and unlinks
// devices that no session owns. It must run before the API serves requests.
func (m *Manager) Start(ctx context.Context) error {
	rows, err := m.store.LoadSessions(ctx)
	if err != nil {
		return err
	}
	devices, err := m.factory.DeviceJIDs(ctx)
	if err != nil {
		return err
	}
	owned := make(map[string]bool)
	var paired []*Session
	m.mu.Lock()
	for _, r := range rows {
		s := newSession(m, r.ID)
		s.expectedPhone = r.ExpectedPhone
		s.lastErr = r.LastError
		s.savedErr = r.LastError
		if r.JID != "" {
			jid, err := types.ParseJID(r.JID)
			if err != nil {
				slog.Error("ignoring unparsable device jid", "session", r.ID, "err", err)
			} else {
				s.jid = jid
				s.savedJID = r.JID
				s.status = statusConnecting
				owned[jid.String()] = true
				paired = append(paired, s)
			}
		}
		m.sessions[r.ID] = s
	}
	m.mu.Unlock()

	for _, s := range paired {
		go s.resume()
	}
	for _, jid := range devices {
		if !owned[jid.String()] {
			slog.Warn("unlinking a WhatsApp device that no session owns")
			go m.unlinkOrphan(jid)
		}
	}
	slog.Info("sessions loaded", "sessions", len(rows), "paired", len(paired))
	return nil
}

// Shutdown stops pairing loops and disconnects every client.
func (m *Manager) Shutdown(ctx context.Context) {
	m.cancel()
	var clients []waClient
	m.mu.Lock()
	for _, s := range m.sessions {
		s.mu.Lock()
		if s.client != nil {
			clients = append(clients, s.client)
		}
		s.mu.Unlock()
	}
	m.mu.Unlock()
	m.strayMu.Lock()
	for cli := range m.strays {
		clients = append(clients, cli)
	}
	m.strayMu.Unlock()

	done := make(chan struct{})
	go func() {
		var wg sync.WaitGroup
		for _, cli := range clients {
			wg.Add(1)
			go func() {
				defer wg.Done()
				cli.Disconnect()
			}()
		}
		wg.Wait()
		close(done)
	}()
	select {
	case <-done:
	case <-ctx.Done():
		slog.Warn("timed out disconnecting WhatsApp clients")
	}
}

// pruneRecent drops expired echo-suppression ids.
func (m *Manager) pruneRecent() {
	m.mu.Lock()
	defer m.mu.Unlock()
	for _, s := range m.sessions {
		s.recent.prune()
	}
}

// --- API operations ---

// Connect stores expected_phone and (re)connects a paired session or starts
// the QR loop of an unpaired one. It returns without waiting for WhatsApp.
func (m *Manager) Connect(ctx context.Context, id, expectedPhone string) (SessionStatus, error) {
	s := m.lockSession(id)
	defer s.opMu.Unlock()
	if err := m.store.UpsertSession(ctx, id, expectedPhone); err != nil {
		return SessionStatus{}, err
	}
	s.mu.Lock()
	s.expectedPhone = expectedPhone
	s.lastErr = ""
	paired, cli, pairing := s.jid, s.client, s.qrRunning
	s.mu.Unlock()

	switch {
	case !paired.IsEmpty() && paired.User != expectedPhone:
		// The inbox number changed: the linked account does not belong here any more.
		slog.Warn("linked phone does not match the inbox number; unlinking", "session", id)
		m.unlinkLocked(ctx, s, errPhoneMismatch)
	case !paired.IsEmpty():
		m.reconnectLocked(ctx, s, cli, paired)
	case !pairing:
		m.startPairingLocked(ctx, s)
	}
	s.sync()
	return s.statusSnapshot(), nil
}

// Logout unlinks the device from the phone (best effort) and deletes it.
func (m *Manager) Logout(ctx context.Context, id string) (SessionStatus, error) {
	s := m.lockExisting(id)
	if s == nil {
		return notPairedStatus(id), nil
	}
	defer s.opMu.Unlock()
	m.unlinkLocked(ctx, s, "")
	return s.statusSnapshot(), nil
}

// Delete logs the session out and removes all of its rows.
func (m *Manager) Delete(ctx context.Context, id string) error {
	s := m.lockExisting(id)
	if s == nil {
		return m.store.DeleteSession(ctx, id)
	}
	defer s.opMu.Unlock()
	s.mu.Lock()
	s.deleted = true // no more webhooks or persistence for this session
	s.mu.Unlock()
	m.unlinkLocked(ctx, s, "")
	err := m.store.DeleteSession(context.WithoutCancel(ctx), id)
	m.mu.Lock()
	if m.sessions[id] == s {
		delete(m.sessions, id)
	}
	m.mu.Unlock()
	return err
}

// --- internals (callers hold s.opMu) ---

func (m *Manager) newClient(ctx context.Context, s *Session, device types.JID) (waClient, error) {
	var cli waClient
	c, err := m.factory.NewClient(ctx, s.id, device, clientHooks{
		OnEvent: func(evt any) bool { return m.dispatch(s, cli, evt) },
		PrePair: func(jid types.JID) bool { return s.acceptPair(cli, jid) },
	})
	if err != nil {
		return nil, err
	}
	cli = c // set before Connect, so before any event or pre-pair callback
	return cli, nil
}

func (m *Manager) startPairingLocked(ctx context.Context, s *Session) {
	cli, err := m.newClient(ctx, s, types.EmptyJID)
	if err != nil {
		slog.Error("cannot create a pairing client", "session", s.id, "err", err)
		s.mu.Lock()
		s.status, s.lastErr = statusNotPaired, errPairingFailed
		s.mu.Unlock()
		return
	}
	qrCtx, cancel := context.WithCancel(m.ctx)
	s.mu.Lock()
	s.client = cli
	s.status = statusPairing
	s.qr, s.qrExpires = "", time.Time{}
	s.qrRunning, s.qrCancel = true, cancel
	s.mu.Unlock()
	go s.runQR(qrCtx, cancel, cli)
}

func (m *Manager) reconnectLocked(ctx context.Context, s *Session, cli waClient, device types.JID) {
	if cli == nil {
		c, err := m.newClient(ctx, s, device)
		switch {
		case errors.Is(err, errDeviceNotFound):
			slog.Warn("device of a paired session is gone", "session", s.id)
			s.mu.Lock()
			s.jid = types.EmptyJID
			s.status, s.lastErr = statusNotPaired, errLoggedOut
			s.mu.Unlock()
			return
		case err != nil:
			slog.Error("cannot load the session device", "session", s.id, "err", err)
			s.mu.Lock()
			s.status, s.lastErr = statusDisconnected, errConnectFailure
			s.mu.Unlock()
			return
		}
		cli = c
		s.mu.Lock()
		s.client = cli
		s.mu.Unlock()
	}
	if cli.IsLoggedIn() {
		s.mu.Lock()
		if s.client == cli {
			s.status = statusConnected
		}
		s.mu.Unlock()
		return
	}
	s.mu.Lock()
	s.status = statusConnecting
	s.mu.Unlock()
	go s.connect(cli)
}

// unlinkLocked stops pairing, logs the device out on the phone when it is
// online, deletes it locally and leaves the session not_paired with code.
func (m *Manager) unlinkLocked(ctx context.Context, s *Session, code string) {
	s.mu.Lock()
	cli, device, cancelQR := s.client, s.jid, s.qrCancel
	s.client = nil
	s.jid = types.EmptyJID
	s.status, s.lastErr = statusNotPaired, code
	s.qr, s.qrExpires, s.qrRunning, s.qrCancel = "", time.Time{}, false, nil
	s.mu.Unlock()

	if cancelQR != nil {
		cancelQR()
	}
	cleanup, cancel := context.WithTimeout(context.WithoutCancel(ctx), logoutTimeout+5*time.Second)
	defer cancel()
	if cli != nil {
		if !device.IsEmpty() && cli.IsLoggedIn() {
			lctx, lcancel := context.WithTimeout(cleanup, logoutTimeout)
			if err := cli.Logout(lctx); err != nil {
				slog.Warn("unlinking on the phone failed; deleting the device locally", "session", s.id, "err", err)
			}
			lcancel()
		}
		cli.Disconnect()
	}
	if !device.IsEmpty() {
		if err := m.factory.DeleteDevice(cleanup, device); err != nil {
			slog.Error("cannot delete device", "session", s.id, "err", err)
		}
	}
	s.sync()
}

// --- stray devices: paired, but not ours to keep ---

func (m *Manager) addStray(cli waClient, jid types.JID) {
	m.strayMu.Lock()
	m.strays[cli] = jid
	m.strayMu.Unlock()
	time.AfterFunc(m.strayGrace, func() { m.unlinkStray(cli) })
}

func (m *Manager) isStray(cli waClient) bool {
	m.strayMu.Lock()
	defer m.strayMu.Unlock()
	_, ok := m.strays[cli]
	return ok
}

// unlinkStray logs a stray device out (when online), disconnects it and deletes it.
func (m *Manager) unlinkStray(cli waClient) {
	m.strayMu.Lock()
	jid, ok := m.strays[cli]
	delete(m.strays, cli)
	m.strayMu.Unlock()
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), logoutTimeout+5*time.Second)
	defer cancel()
	unlinked := false
	if cli.IsLoggedIn() {
		lctx, lcancel := context.WithTimeout(ctx, logoutTimeout)
		err := cli.Logout(lctx)
		lcancel()
		if err != nil {
			slog.Warn("logging out a device that does not belong to the inbox failed", "err", err)
		} else {
			unlinked = true
		}
	}
	cli.Disconnect()
	if err := m.factory.DeleteDevice(ctx, jid); err != nil {
		slog.Error("cannot delete a device that does not belong to the inbox", "err", err)
	}
	slog.Info("removed a device that does not belong to the inbox", "unlinked_on_phone", unlinked)
}

// unlinkOrphan connects a device left in the store without a session (e.g. a
// crash between pairing and saving the session) just long enough to log it out.
func (m *Manager) unlinkOrphan(jid types.JID) {
	var cli waClient
	c, err := m.factory.NewClient(m.ctx, "orphan", jid, clientHooks{
		OnEvent: func(evt any) bool {
			if _, ok := evt.(*events.Connected); ok {
				go m.unlinkStray(cli)
			}
			return true
		},
		PrePair: func(types.JID) bool { return false },
	})
	if err != nil {
		if !errors.Is(err, errDeviceNotFound) {
			slog.Error("cannot load orphaned device", "err", err)
		}
		if err := m.factory.DeleteDevice(m.ctx, jid); err != nil {
			slog.Error("cannot delete orphaned device", "err", err)
		}
		return
	}
	cli = c
	m.addStray(cli, jid)
	if err := cli.Connect(); err != nil {
		m.unlinkStray(cli)
	}
}

// --- event handling ---

// dispatch handles one whatsmeow event. It returns false only when an
// inbound message could not be recorded, which makes whatsmeow withhold the
// receipt so WhatsApp redelivers the message.
func (m *Manager) dispatch(s *Session, cli waClient, evt any) bool {
	if m.isStray(cli) {
		if _, ok := evt.(*events.Connected); ok {
			go m.unlinkStray(cli)
		}
		return true
	}
	return s.handleEvent(cli, evt)
}

func (s *Session) handleEvent(cli waClient, evt any) bool {
	switch e := evt.(type) {
	case *events.PairSuccess:
		s.onPairSuccess(cli, e)
	case *events.Connected:
		s.onConnected(cli)
	case *events.Disconnected:
		s.onDisconnected(cli)
	case *events.LoggedOut:
		s.onLoggedOut(cli, e)
	case *events.StreamReplaced:
		s.onTerminal(cli, errStreamReplaced, "another client connected with this session")
	case *events.TemporaryBan:
		s.onTerminal(cli, errTemporaryBan, e.String())
	case *events.ClientOutdated:
		s.onTerminal(cli, errClientOutdated, "WhatsApp rejected the client version")
	case *events.ConnectFailure:
		s.onTerminal(cli, errConnectFailure, e.Reason.String())
	case *events.Message:
		return s.onMessage(cli, e)
	case *events.Receipt:
		return s.onReceipt(cli, e)
	}
	// events.HistorySync is deliberately not forwarded.
	return true
}

// acceptPair is whatsmeow's PrePairCallback: only the inbox's own number may
// finish pairing, so another phone is refused before the device is linked.
func (s *Session) acceptPair(cli waClient, jid types.JID) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	ok := s.client == cli && s.qrRunning && !s.deleted && s.expectedPhone != "" && jid.User == s.expectedPhone
	if !ok {
		slog.Warn("refusing to pair a phone that is not the inbox number", "session", s.id)
	}
	return ok
}

func (s *Session) onPairSuccess(cli waClient, e *events.PairSuccess) {
	s.mu.Lock()
	if s.client != cli || s.deleted {
		s.mu.Unlock()
		// Paired after the session moved on (logout/new QR): never keep it.
		s.m.addStray(cli, e.ID)
		return
	}
	// The QR loop reads the "success" item and finishes itself; cancelling its
	// context here would make whatsmeow disconnect the freshly paired client.
	s.qr, s.qrExpires, s.qrRunning = "", time.Time{}, false
	if e.ID.User != s.expectedPhone {
		s.client = nil
		s.status, s.lastErr = statusNotPaired, errPhoneMismatch
		s.mu.Unlock()
		slog.Warn("a phone other than the inbox number was paired; unlinking it", "session", s.id)
		s.m.addStray(cli, e.ID) // logged out on Connected, or deleted locally after strayGrace
		s.sync()
		return
	}
	s.jid = e.ID
	s.status, s.lastErr = statusConnecting, ""
	s.mu.Unlock()
	slog.Info("paired", "session", s.id)
	s.sync()
}

func (s *Session) onConnected(cli waClient) {
	s.mu.Lock()
	if s.client != cli || s.deleted {
		s.mu.Unlock()
		return
	}
	if own := cli.OwnJID(); own.User != s.expectedPhone {
		// Last line of defence: never report a foreign account as connected.
		s.client = nil
		s.jid = types.EmptyJID
		s.status, s.lastErr = statusNotPaired, errPhoneMismatch
		s.mu.Unlock()
		slog.Warn("connected account is not the inbox number; unlinking it", "session", s.id)
		s.m.addStray(cli, own)
		go s.m.unlinkStray(cli)
		s.sync()
		return
	}
	if s.jid.IsEmpty() {
		s.jid = cli.OwnJID()
	}
	s.status, s.lastErr = statusConnected, ""
	s.qr, s.qrExpires = "", time.Time{}
	s.mu.Unlock()
	slog.Info("connected", "session", s.id)
	s.sync()
}

func (s *Session) onDisconnected(cli waClient) {
	s.mu.Lock()
	if s.client == cli && s.status == statusConnected {
		s.status = statusConnecting // whatsmeow reconnects by itself; no webhook
	}
	s.mu.Unlock()
}

func (s *Session) onLoggedOut(cli waClient, e *events.LoggedOut) {
	s.mu.Lock()
	if s.client != cli || s.jid.IsEmpty() || s.deleted {
		s.mu.Unlock()
		return
	}
	device := s.jid
	s.client = nil
	s.jid = types.EmptyJID
	s.status, s.lastErr = statusNotPaired, errLoggedOut
	s.qr, s.qrExpires = "", time.Time{}
	s.mu.Unlock()
	slog.Warn("logged out by WhatsApp", "session", s.id, "reason", e.Reason.String(), "on_connect", e.OnConnect)
	s.sync()
	go func() {
		cli.Disconnect()
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		// whatsmeow deletes the device too; this makes sure it is gone.
		if err := s.m.factory.DeleteDevice(ctx, device); err != nil {
			slog.Error("cannot delete logged-out device", "session", s.id, "err", err)
		}
	}()
}

// onTerminal handles events after which whatsmeow does not reconnect by itself.
func (s *Session) onTerminal(cli waClient, code, detail string) {
	s.mu.Lock()
	if s.client != cli || s.jid.IsEmpty() || s.deleted {
		// Unpaired clients are handled by the QR loop.
		s.mu.Unlock()
		return
	}
	s.status, s.lastErr = statusDisconnected, code
	s.mu.Unlock()
	slog.Warn("disconnected", "session", s.id, "error", code, "detail", detail)
	s.sync()
	go s.stopClient(cli)
}

// stopClient makes sure the socket of a client that hit a terminal error is
// closed, unless a reconnect (which also takes opMu) changed the state meanwhile.
func (s *Session) stopClient(cli waClient) {
	s.opMu.Lock()
	defer s.opMu.Unlock()
	s.mu.Lock()
	stop := s.client == cli && s.status == statusDisconnected
	s.mu.Unlock()
	if stop {
		cli.Disconnect()
	}
}

// --- pairing ---

func (s *Session) runQR(ctx context.Context, cancel context.CancelFunc, cli waClient) {
	defer cancel()
	s.opMu.Lock()
	if !s.isCurrent(cli) {
		s.opMu.Unlock()
		return
	}
	ch, err := cli.GetQRChannel(ctx) // must come before Connect
	if err == nil {
		err = cli.Connect()
	}
	s.opMu.Unlock()
	if err != nil {
		slog.Error("pairing could not start", "session", s.id, "err", err)
		s.endPairing(cli, errPairingFailed)
		return
	}
	for {
		select {
		case <-ctx.Done():
			return // logout, delete or shutdown already updated the session
		case item, ok := <-ch:
			if !ok {
				s.endPairing(cli, errPairingFailed)
				return
			}
			if item.Event == whatsmeow.QRChannelEventCode {
				s.setQR(cli, item.Code, item.Timeout)
				continue
			}
			s.finishQR(cli, item)
			return
		}
	}
}

func (s *Session) setQR(cli waClient, code string, timeout time.Duration) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.client == cli && s.qrRunning {
		s.qr = code
		s.qrExpires = s.m.now().Add(timeout)
	}
}

func (s *Session) finishQR(cli waClient, item whatsmeow.QRChannelItem) {
	switch item.Event {
	case whatsmeow.QRChannelSuccess.Event:
		// PairSuccess has already updated the session.
	case whatsmeow.QRChannelTimeout.Event:
		s.endPairing(cli, errQRTimeout)
	case whatsmeow.QRChannelClientOutdated.Event:
		s.endPairing(cli, errClientOutdated)
	case whatsmeow.QRChannelEventError:
		if errors.Is(item.Error, whatsmeow.ErrPairRejectedLocally) {
			s.endPairing(cli, errPhoneMismatch)
		} else {
			slog.Warn("pairing failed", "session", s.id, "err", item.Error)
			s.endPairing(cli, errPairingFailed)
		}
	default: // err-unexpected-state, err-scanned-without-multidevice, passkey requests
		slog.Warn("pairing stopped", "session", s.id, "event", item.Event)
		s.endPairing(cli, errPairingFailed)
	}
}

// endPairing finishes an unsuccessful QR loop. The loop is not restarted.
func (s *Session) endPairing(cli waClient, code string) {
	s.mu.Lock()
	active := s.client == cli && s.qrRunning
	var cancel context.CancelFunc
	if active {
		cancel = s.qrCancel
		s.client = nil
		s.status, s.lastErr = statusNotPaired, code
		s.qr, s.qrExpires, s.qrRunning, s.qrCancel = "", time.Time{}, false, nil
	}
	s.mu.Unlock()
	if !active {
		return
	}
	if cancel != nil {
		cancel()
	}
	cli.Disconnect()
	slog.Info("pairing ended", "session", s.id, "error", code)
	s.sync()
}

// --- connecting paired sessions ---

// resume reconnects a session that was paired before the gateway started.
func (s *Session) resume() {
	s.opMu.Lock()
	s.mu.Lock()
	device, deleted := s.jid, s.deleted
	s.mu.Unlock()
	if device.IsEmpty() || deleted {
		s.opMu.Unlock()
		return
	}
	ctx, cancel := context.WithTimeout(s.m.ctx, 30*time.Second)
	s.m.reconnectLocked(ctx, s, nil, device)
	cancel()
	s.opMu.Unlock()
	s.sync()
}

func (s *Session) connect(cli waClient) {
	s.opMu.Lock()
	if !s.isCurrent(cli) {
		s.opMu.Unlock()
		return
	}
	err := cli.Connect()
	s.opMu.Unlock()
	if err == nil || errors.Is(err, whatsmeow.ErrAlreadyConnected) {
		return
	}
	slog.Warn("connect failed", "session", s.id, "err", err)
	s.mu.Lock()
	changed := s.client == cli && s.status == statusConnecting
	if changed {
		s.status, s.lastErr = statusDisconnected, errConnectFailure
	}
	s.mu.Unlock()
	if changed {
		s.sync()
	}
}

// --- state helpers ---

func (s *Session) isDeleted() bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.deleted
}

func (s *Session) isCurrent(cli waClient) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.client == cli && !s.deleted
}

func (s *Session) statusSnapshot() SessionStatus {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.snapshotLocked()
}

func (s *Session) snapshotLocked() SessionStatus {
	st := SessionStatus{ID: s.id, Status: s.status}
	if s.status == statusPairing && s.qr != "" && s.m.now().Before(s.qrExpires) {
		qr, exp := s.qr, s.qrExpires.UnixMilli()
		st.QR, st.QRExpiresAt = &qr, &exp
	}
	if !s.jid.IsEmpty() {
		phone := s.jid.User
		st.Phone = &phone
		if s.client != nil {
			if name := s.client.PushName(); name != "" {
				st.PushName = &name
			}
		}
	}
	if s.lastErr != "" {
		code := s.lastErr
		st.Error = &code
	}
	return st
}

// pairedClient returns the session's client while a device is paired, whatever
// its connection state (media downloads work without a live socket as long as
// whatsmeow's media host list is cached).
func (s *Session) pairedClient() waClient {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.deleted || s.client == nil || s.jid.IsEmpty() {
		return nil
	}
	return s.client
}

// waitConnected waits up to max while whatsmeow reconnects the session; it
// reports whether the session is connected.
func (s *Session) waitConnected(ctx context.Context, max time.Duration) bool {
	deadline := time.NewTimer(max)
	defer deadline.Stop()
	tick := time.NewTicker(50 * time.Millisecond)
	defer tick.Stop()
	for {
		s.mu.Lock()
		status, deleted := s.status, s.deleted
		s.mu.Unlock()
		switch {
		case deleted:
			return false
		case status == statusConnected:
			return true
		case status != statusConnecting:
			return false
		}
		select {
		case <-ctx.Done():
			return false
		case <-deadline.C:
			return false
		case <-tick.C:
		}
	}
}

// connectedClient returns the client and own device JID when the session can send.
func (s *Session) connectedClient() (waClient, types.JID) {
	s.mu.Lock()
	cli, own := s.client, s.jid
	ok := !s.deleted && cli != nil && s.status == statusConnected && !own.IsEmpty()
	s.mu.Unlock()
	if !ok || !cli.IsLoggedIn() {
		return nil, types.EmptyJID
	}
	return cli, own
}

// sync persists jid/last_error when they changed and queues a session
// webhook when (status, error) changed, except for the transient connecting.
func (s *Session) sync() {
	s.syncMu.Lock()
	defer s.syncMu.Unlock()
	s.mu.Lock()
	if s.deleted {
		s.mu.Unlock()
		return
	}
	snap := s.snapshotLocked()
	jid := ""
	if !s.jid.IsEmpty() {
		jid = s.jid.String()
	}
	code := s.lastErr
	s.mu.Unlock()

	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	if jid != s.savedJID {
		if err := s.m.store.SetSessionJID(ctx, s.id, jid); err != nil {
			slog.Error("cannot save session device", "session", s.id, "err", err)
		} else {
			s.savedJID = jid
		}
	}
	if code != s.savedErr {
		if err := s.m.store.SetSessionError(ctx, s.id, code); err != nil {
			slog.Error("cannot save session error", "session", s.id, "err", err)
		} else {
			s.savedErr = code
		}
	}
	if snap.Status == statusConnecting {
		return
	}
	if s.sent && snap.Status == s.sentStatus && code == s.sentErr {
		return
	}
	if err := s.m.notifier.Enqueue(ctx, s.id, sessionWebhook(snap)); err != nil {
		slog.Error("cannot queue session webhook", "session", s.id, "err", err)
		return
	}
	s.sent, s.sentStatus, s.sentErr = true, snap.Status, code
}

// --- messages and receipts ---

// liveClient reports whether events of cli should be forwarded, with the own phone and LID.
func (s *Session) liveClient(cli waClient) (ownPhone string, ok bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.client != cli || s.deleted || s.jid.IsEmpty() {
		return "", false
	}
	return s.jid.User, true
}

// onMessage forwards one message. It returns false when a write needed to
// forward it failed (reply window, media reference, outbox), so the message is
// not acknowledged to WhatsApp and comes back after a reconnect.
func (s *Session) onMessage(cli waClient, evt *events.Message) bool {
	ownPhone, ok := s.liveClient(cli)
	if !ok {
		return true
	}
	info := evt.Info
	ownLID := cli.OwnLID().User
	if !isCustomerChat(info.Chat, info.IsGroup, ownPhone, ownLID) {
		return true
	}
	if info.IsFromMe && s.recent.contains(info.ID) {
		slog.Debug("echo of an own send suppressed", "session", s.id, "id", info.ID)
		return true
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	e := *evt
	if e.Info.Timestamp.IsZero() {
		e.Info.Timestamp = s.m.now()
	}
	peer := resolvePeer(ctx, info.MessageSource, cli)
	name := ""
	if !info.IsFromMe {
		name = resolveContactName(ctx, cli, peer, info)
	}
	out, ok := buildMessageWebhook(messageInput{
		SessionID: s.id, Event: &e, Peer: peer, ContactName: name, OwnPhone: ownPhone, OwnLID: ownLID,
	})
	if !ok {
		return true
	}
	// Window and media rows first: Rails may reply or fetch media as soon as the webhook lands.
	if !info.IsFromMe {
		if err := s.m.store.TouchChats(ctx, s.id, peer.chatJIDs(), s.m.now()); err != nil {
			return s.messageFailed(cli, info.ID, "cannot record the reply window", err)
		}
	}
	if out.Media != nil {
		if err := s.m.store.PutMedia(ctx, *out.Media); err != nil {
			return s.messageFailed(cli, info.ID, "cannot store the media reference", err)
		}
	}
	if err := s.m.notifier.Enqueue(ctx, s.id, out.Body); err != nil {
		if errors.Is(err, errUnencodable) { // would fail the same way on every redelivery
			slog.Error("dropping a message that cannot be encoded", "session", s.id, "id", info.ID, "err", err)
			return true
		}
		return s.messageFailed(cli, info.ID, "cannot queue the message webhook", err)
	}
	s.mu.Lock()
	s.redeliverDelay = 0
	s.mu.Unlock()
	slog.Info("message queued", "session", s.id, "id", info.ID, "type", out.Type, "echo", info.IsFromMe)
	return true
}

func (s *Session) messageFailed(cli waClient, id, what string, err error) bool {
	slog.Error(what+"; WhatsApp will redeliver the message", "session", s.id, "id", id, "err", err)
	s.scheduleRedelivery(cli)
	return false
}

// scheduleRedelivery forces a reconnect after a message was left
// unacknowledged: WhatsApp only re-sends pending messages when the device
// connects again. One reconnect covers every message of a failure burst.
func (s *Session) scheduleRedelivery(cli waClient) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.redeliverTimer != nil || s.client != cli || s.deleted {
		return
	}
	delay := s.redeliverDelay
	if delay == 0 {
		delay = s.m.redeliverBase
	}
	s.redeliverDelay = min(2*delay, maxRedeliverDelay)
	s.redeliverTimer = time.AfterFunc(delay, func() {
		s.mu.Lock()
		s.redeliverTimer = nil
		reconnect := s.client == cli && !s.deleted && s.status == statusConnected
		s.mu.Unlock()
		if reconnect { // while connecting, the reconnect is already under way
			slog.Warn("reconnecting so WhatsApp redelivers unacknowledged messages", "session", s.id)
			cli.ResetConnection()
		}
	})
}

// onReceipt forwards a delivered/read receipt. whatsmeow acknowledges
// receipts before handlers run, so a failure here only loses that status update.
func (s *Session) onReceipt(cli waClient, evt *events.Receipt) bool {
	ownPhone, ok := s.liveClient(cli)
	if !ok || evt.IsFromMe {
		return true
	}
	switch evt.Type {
	case types.ReceiptTypeDelivered, types.ReceiptTypeRead, types.ReceiptTypePlayed:
	default:
		return true
	}
	ownLID := cli.OwnLID().User
	if !isCustomerChat(evt.Chat, evt.IsGroup, ownPhone, ownLID) {
		return true
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	e := *evt
	if e.Timestamp.IsZero() {
		e.Timestamp = s.m.now()
	}
	peer := resolvePeer(ctx, evt.MessageSource, cli)
	body, ok := buildStatusWebhook(s.id, &e, peer, ownPhone, ownLID)
	if !ok {
		return true
	}
	if err := s.m.notifier.Enqueue(ctx, s.id, body); err != nil {
		slog.Error("cannot queue status webhook", "session", s.id, "err", err)
		return false
	}
	return true
}

// inWindow reports whether the recipient (in either identity form) sent an
// inbound message within the reply window.
func (m *Manager) inWindow(ctx context.Context, sessionID string, cli waClient, to types.JID) (bool, error) {
	jids := []string{to.String()}
	switch to.Server {
	case types.DefaultUserServer:
		if lid := cli.LIDForPN(ctx, to); !lid.IsEmpty() {
			jids = append(jids, lid.ToNonAD().String())
		}
	case types.HiddenUserServer:
		if pn := cli.PNForLID(ctx, to); !pn.IsEmpty() {
			jids = append(jids, pn.ToNonAD().String())
		}
	}
	return m.store.InWindow(ctx, sessionID, jids, m.now().Add(-replyWindow))
}

// recentSet remembers message ids for a TTL (echo suppression).
type recentSet struct {
	mu  sync.Mutex
	ttl time.Duration
	now func() time.Time
	ids map[string]time.Time
}

func newRecentSet(ttl time.Duration, now func() time.Time) *recentSet {
	return &recentSet{ttl: ttl, now: now, ids: make(map[string]time.Time)}
}

func (r *recentSet) add(id string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.pruneLocked()
	r.ids[id] = r.now().Add(r.ttl)
}

func (r *recentSet) contains(id string) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	exp, ok := r.ids[id]
	if ok && !r.now().Before(exp) {
		delete(r.ids, id)
		return false
	}
	return ok
}

func (r *recentSet) prune() {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.pruneLocked()
}

func (r *recentSet) pruneLocked() {
	now := r.now()
	for id, exp := range r.ids {
		if !now.Before(exp) {
			delete(r.ids, id)
		}
	}
}
