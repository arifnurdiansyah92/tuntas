package main

import (
	"context"
	"errors"
	"testing"
	"time"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
	"google.golang.org/protobuf/proto"
)

func TestPairSuccessWithOtherNumberIsRejected(t *testing.T) {
	h := newHarness(t)
	if _, err := h.m.Connect(context.Background(), "s1", businessPhone); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "pairing client", func() bool { return h.ff.clientCount() == 1 })
	c := h.ff.client(0)
	waitFor(t, "pairing connect", func() bool { n, _, _ := c.counts(); return n == 1 })

	// A pairing with another number that got past PrePairCallback.
	other := types.NewADJID("6289999999999", 0, 7)
	h.ff.mu.Lock()
	h.ff.devices[other.String()] = true // whatsmeow saved the device during pairing
	h.ff.mu.Unlock()
	c.forcePair(other)

	st := h.m.Status("s1")
	if st.Status != statusNotPaired || st.Error == nil || *st.Error != errPhoneMismatch || st.Phone != nil {
		t.Fatalf("status after pair = %+v, want not_paired/phone_mismatch without phone", st)
	}
	// Logged out right after the reconnect completes.
	c.login()
	waitFor(t, "logout of the foreign device", func() bool { _, _, l := c.counts(); return l == 1 })
	waitFor(t, "device deleted", func() bool { return h.ff.wasDeleted(other.String()) })
	_, disconnects, _ := c.counts()
	if disconnects == 0 {
		t.Fatal("foreign client was not disconnected")
	}

	st = h.m.Status("s1")
	if st.Status != statusNotPaired || st.Error == nil || *st.Error != errPhoneMismatch {
		t.Fatalf("final status = %+v", st)
	}
	if row, _ := h.st.row("s1"); row.JID != "" || row.LastError != errPhoneMismatch {
		t.Fatalf("row = %+v, want no jid and last_error phone_mismatch", row)
	}
	for _, s := range h.rec.sessionStatuses() {
		if s.Status == statusConnected {
			t.Fatal("a connected webhook was sent for the foreign account")
		}
	}
	// Its messages are never forwarded.
	c.emit(textMessage("6281111111111", "", "M1", "halo", false))
	if len(h.rec.ofEvent("message")) != 0 {
		t.Fatal("message of the foreign account was forwarded")
	}
}

func TestPairSuccessWithExpectedNumberIsKept(t *testing.T) {
	h := newHarness(t)
	ctx := context.Background()
	// A first attempt that timed out leaves an error behind.
	if _, err := h.m.Connect(ctx, "s1", businessPhone); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "first client", func() bool { return h.ff.clientCount() == 1 })
	first := h.ff.client(0)
	first.qr <- whatsmeow.QRChannelTimeout
	waitFor(t, "qr_timeout", func() bool { e := h.m.Status("s1").Error; return e != nil && *e == errQRTimeout })
	waitFor(t, "qr_timeout persisted", func() bool { row, _ := h.st.row("s1"); return row.LastError == errQRTimeout })

	c := h.pairSession(t, "s1", businessPhone)
	device := types.NewADJID(businessPhone, 0, 1)
	row, _ := h.st.row("s1")
	if row.JID != device.String() {
		t.Fatalf("stored jid = %q, want %q", row.JID, device.String())
	}
	if row.LastError != "" {
		t.Fatalf("last_error = %q, want cleared", row.LastError)
	}
	st := h.m.Status("s1")
	if st.Status != statusConnected || st.Error != nil || st.Phone == nil || *st.Phone != businessPhone {
		t.Fatalf("status = %+v", st)
	}
	if _, _, logouts := c.counts(); logouts != 0 {
		t.Fatal("the inbox's own phone was logged out")
	}
}

func TestPrePairRefusesOtherNumber(t *testing.T) {
	h := newHarness(t)
	if _, err := h.m.Connect(context.Background(), "s1", businessPhone); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "pairing client", func() bool { return h.ff.clientCount() == 1 })
	c := h.ff.client(0)
	waitFor(t, "pairing connect", func() bool { n, _, _ := c.counts(); return n == 1 })
	if c.pair(types.NewADJID("6289999999999", 0, 3)) {
		t.Fatal("PrePairCallback accepted another number")
	}
	waitFor(t, "phone_mismatch", func() bool { e := h.m.Status("s1").Error; return e != nil && *e == errPhoneMismatch })
	if st := h.m.Status("s1"); st.Status != statusNotPaired {
		t.Fatalf("status = %s", st.Status)
	}
}

func TestQRCodesAndTimeout(t *testing.T) {
	h := newHarness(t)
	now := time.UnixMilli(1765260000000)
	h.m.now = func() time.Time { return now }
	st, err := h.m.Connect(context.Background(), "s1", businessPhone)
	if err != nil || st.Status != statusPairing || st.QR != nil {
		t.Fatalf("connect = %+v, %v", st, err)
	}
	waitFor(t, "pairing client", func() bool { return h.ff.clientCount() == 1 })
	c := h.ff.client(0)
	c.qr <- whatsmeow.QRChannelItem{Event: whatsmeow.QRChannelEventCode, Code: "2@abc,def", Timeout: 60 * time.Second}
	waitFor(t, "qr shown", func() bool { return h.m.Status("s1").QR != nil })
	st = h.m.Status("s1")
	if *st.QR != "2@abc,def" || *st.QRExpiresAt != 1765260060000 {
		t.Fatalf("qr = %v / %v", *st.QR, *st.QRExpiresAt)
	}
	c.qr <- whatsmeow.QRChannelTimeout
	waitFor(t, "not_paired", func() bool { return h.m.Status("s1").Status == statusNotPaired })
	st = h.m.Status("s1")
	if st.QR != nil || st.QRExpiresAt != nil || st.Error == nil || *st.Error != errQRTimeout {
		t.Fatalf("status = %+v", st)
	}
	// Not restarted automatically.
	time.Sleep(20 * time.Millisecond)
	if h.ff.clientCount() != 1 {
		t.Fatal("QR loop restarted by itself")
	}
	// The next connect clears the error and starts a new loop.
	st, _ = h.m.Connect(context.Background(), "s1", businessPhone)
	if st.Status != statusPairing || st.Error != nil {
		t.Fatalf("reconnect = %+v", st)
	}
}

func TestPairingErrorCodes(t *testing.T) {
	cases := map[string]struct {
		item whatsmeow.QRChannelItem
		want string
	}{
		"client outdated":   {whatsmeow.QRChannelClientOutdated, errClientOutdated},
		"unexpected state":  {whatsmeow.QRChannelErrUnexpectedEvent, errPairingFailed},
		"no multidevice":    {whatsmeow.QRChannelScannedWithoutMultidevice, errPairingFailed},
		"pair error":        {whatsmeow.QRChannelItem{Event: whatsmeow.QRChannelEventError, Error: errors.New("boom")}, errPairingFailed},
		"passkey requested": {whatsmeow.QRChannelItem{Event: whatsmeow.QRChannelEventPasskeyRequest}, errPairingFailed},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			h := newHarness(t)
			if _, err := h.m.Connect(context.Background(), "s1", businessPhone); err != nil {
				t.Fatal(err)
			}
			waitFor(t, "client", func() bool { return h.ff.clientCount() == 1 })
			h.ff.client(0).qr <- tc.item
			waitFor(t, tc.want, func() bool { e := h.m.Status("s1").Error; return e != nil && *e == tc.want })
			if st := h.m.Status("s1"); st.Status != statusNotPaired {
				t.Fatalf("status = %s", st.Status)
			}
			_, disconnects, _ := h.ff.client(0).counts()
			if disconnects == 0 {
				t.Fatal("pairing client not disconnected")
			}
		})
	}
}

func TestConnectionEventsSetStatus(t *testing.T) {
	cases := []struct {
		evt        any
		wantStatus string
		wantErr    string
	}{
		{&events.StreamReplaced{}, statusDisconnected, errStreamReplaced},
		{&events.TemporaryBan{Code: events.TempBanBlockedByUsers}, statusDisconnected, errTemporaryBan},
		{&events.ClientOutdated{}, statusDisconnected, errClientOutdated},
		{&events.ConnectFailure{Reason: events.ConnectFailureBadUserAgent}, statusDisconnected, errConnectFailure},
		{&events.LoggedOut{Reason: events.ConnectFailureLoggedOut}, statusNotPaired, errLoggedOut},
	}
	for _, tc := range cases {
		t.Run(tc.wantErr, func(t *testing.T) {
			h := newHarness(t)
			c := h.pairSession(t, "s1", businessPhone)
			c.emit(tc.evt)
			waitFor(t, tc.wantErr, func() bool { e := h.m.Status("s1").Error; return e != nil && *e == tc.wantErr })
			st := h.m.Status("s1")
			if st.Status != tc.wantStatus {
				t.Fatalf("status = %s, want %s", st.Status, tc.wantStatus)
			}
			last := h.rec.sessionStatuses()
			if got := last[len(last)-1]; got.Status != tc.wantStatus || *got.Error != tc.wantErr {
				t.Fatalf("last webhook = %+v", got)
			}
			if row, _ := h.st.row("s1"); row.LastError != tc.wantErr {
				t.Fatalf("last_error = %q", row.LastError)
			}
			if tc.wantStatus == statusNotPaired {
				waitFor(t, "device deleted", func() bool { return h.ff.wasDeleted(businessPhone + ":1@s.whatsapp.net") })
				if row, _ := h.st.row("s1"); row.JID != "" || st.Phone != nil {
					t.Fatalf("logged-out session still has a device: %+v", row)
				}
			}
		})
	}
}

func TestDisconnectedIsTransientAndSendsNoWebhook(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	before := len(h.rec.sessionStatuses())
	c.emit(&events.Disconnected{})
	if st := h.m.Status("s1"); st.Status != statusConnecting || st.Phone == nil {
		t.Fatalf("status = %+v, want connecting with phone", st)
	}
	c.login() // whatsmeow reconnected by itself
	if st := h.m.Status("s1"); st.Status != statusConnected {
		t.Fatalf("status = %s", st.Status)
	}
	if after := len(h.rec.sessionStatuses()); after != before {
		t.Fatalf("session webhooks %d -> %d, want none for a reconnect", before, after)
	}
}

func TestStatusTransitionsQueueSessionWebhooks(t *testing.T) {
	h := newHarness(t)
	h.pairSession(t, "s1", businessPhone)
	var got []string
	for _, s := range h.rec.sessionStatuses() {
		code := ""
		if s.Error != nil {
			code = *s.Error
		}
		got = append(got, s.Status+"/"+code)
	}
	want := []string{"pairing/", "connected/"}
	if len(got) != len(want) || got[0] != want[0] || got[1] != want[1] {
		t.Fatalf("session webhooks = %v, want %v (connecting is never sent)", got, want)
	}
}

func TestStartReconnectsPairedSessions(t *testing.T) {
	h := newHarness(t)
	device := types.NewADJID(businessPhone, 0, 4)
	h.ff.devices[device.String()] = true
	h.st.sessions["s1"] = sessionRow{ID: "s1", JID: device.String(), ExpectedPhone: businessPhone, LastError: errStreamReplaced}
	h.st.sessions["s2"] = sessionRow{ID: "s2", JID: types.NewADJID("6285000000002", 0, 2).String(), ExpectedPhone: "6285000000002"}
	h.st.sessions["s3"] = sessionRow{ID: "s3", ExpectedPhone: "6285000000003", LastError: errQRTimeout}
	h.ff.configure = func(c *fakeClient) { c.pushName = "Toko" }

	if err := h.m.Start(context.Background()); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "client for s1", func() bool { return h.ff.clientCount() == 1 })
	c := h.ff.client(0)
	waitFor(t, "s1 connecting", func() bool { n, _, _ := c.counts(); return n == 1 })
	if st := h.m.Status("s1"); st.Status != statusConnecting || *st.Error != errStreamReplaced {
		t.Fatalf("s1 = %+v", st)
	}
	c.login()
	if st := h.m.Status("s1"); st.Status != statusConnected || st.Error != nil || *st.PushName != "Toko" {
		t.Fatalf("s1 = %+v", st)
	}
	// s2's device is gone: logged out.
	waitFor(t, "s2 logged out", func() bool { e := h.m.Status("s2").Error; return e != nil && *e == errLoggedOut })
	// Persisted right after the in-memory state changes.
	waitFor(t, "s2 device cleared in gw_sessions", func() bool {
		row, _ := h.st.row("s2")
		return row.JID == "" && row.LastError == errLoggedOut
	})
	// s3 keeps its last error, no QR loop.
	if st := h.m.Status("s3"); st.Status != statusNotPaired || *st.Error != errQRTimeout {
		t.Fatalf("s3 = %+v", st)
	}
}

func TestStartUnlinksOrphanedDevices(t *testing.T) {
	h := newHarness(t)
	orphan := types.NewADJID("6287777777777", 0, 9)
	h.ff.devices[orphan.String()] = true
	if err := h.m.Start(context.Background()); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "orphan client", func() bool { return h.ff.clientCount() == 1 })
	c := h.ff.client(0)
	waitFor(t, "orphan connecting", func() bool { n, _, _ := c.counts(); return n == 1 })
	c.login()
	waitFor(t, "orphan logged out", func() bool { _, _, l := c.counts(); return l == 1 })
	waitFor(t, "orphan deleted", func() bool { return h.ff.wasDeleted(orphan.String()) })
}

func TestStrayDeviceIsDeletedWhenItNeverConnects(t *testing.T) {
	h := newHarness(t)
	h.m.strayGrace = 20 * time.Millisecond
	if _, err := h.m.Connect(context.Background(), "s1", businessPhone); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "client", func() bool { return h.ff.clientCount() == 1 })
	c := h.ff.client(0)
	waitFor(t, "connect", func() bool { n, _, _ := c.counts(); return n == 1 })
	other := types.NewADJID("6289999999999", 0, 7)
	c.forcePair(other)
	waitFor(t, "device deleted after grace", func() bool { return h.ff.wasDeleted(other.String()) })
	if _, _, logouts := c.counts(); logouts != 0 {
		t.Fatal("logout attempted on a client that never logged in")
	}
}

func TestConnectWithChangedInboxNumberUnlinks(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	st, err := h.m.Connect(context.Background(), "s1", "6285000000099")
	if err != nil {
		t.Fatal(err)
	}
	if st.Status != statusNotPaired || st.Error == nil || *st.Error != errPhoneMismatch {
		t.Fatalf("status = %+v", st)
	}
	if _, _, logouts := c.counts(); logouts != 1 {
		t.Fatal("linked phone not logged out")
	}
}

func TestEchoTTL(t *testing.T) {
	now := time.Unix(1765260000, 0)
	r := newRecentSet(echoTTL, func() time.Time { return now })
	r.add("A")
	if !r.contains("A") || r.contains("B") {
		t.Fatal("membership")
	}
	now = now.Add(echoTTL - time.Second)
	if !r.contains("A") {
		t.Fatal("expired too early")
	}
	now = now.Add(2 * time.Second)
	if r.contains("A") {
		t.Fatal("not expired after 10 minutes")
	}
}

func TestMessageHandlerReportsQueueFailure(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)

	h.rec.setFail(errors.New("gw_outbox insert failed: connection refused"))
	if c.emit(textMessage(customerPhone, "", "M1", "halo", false)) {
		t.Fatal("handler reported success although the webhook was not queued")
	}
	h.rec.setFail(nil)
	if !c.emit(textMessage(customerPhone, "", "M1", "halo", false)) {
		t.Fatal("handler reported failure for a queued message")
	}
	if got := len(h.rec.ofEvent("message")); got != 1 {
		t.Fatalf("queued messages = %d, want 1", got)
	}
}

func TestMessageHandlerReportsWindowAndMediaWriteFailures(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)

	h.st.mu.Lock()
	h.st.failTouch = errors.New("gw_chats upsert failed")
	h.st.mu.Unlock()
	if c.emit(textMessage(customerPhone, "", "M1", "halo", false)) {
		t.Fatal("handler reported success although the reply window was not recorded")
	}
	if len(h.rec.ofEvent("message")) != 0 {
		t.Fatal("message queued although its reply window could not be recorded")
	}
	h.st.mu.Lock()
	h.st.failTouch, h.st.failMedia = nil, errors.New("gw_media insert failed")
	h.st.mu.Unlock()
	img := &events.Message{
		Info: types.MessageInfo{
			MessageSource: types.MessageSource{Chat: pnJID(customerPhone), Sender: pnJID(customerPhone)},
			ID:            "IMG1", Timestamp: time.Unix(1765260000, 0),
		},
		Message: &waE2E.Message{ImageMessage: &waE2E.ImageMessage{Mimetype: proto.String("image/jpeg")}},
	}
	if c.emit(img) {
		t.Fatal("handler reported success although the media reference was not stored")
	}
	if len(h.rec.ofEvent("message")) != 0 {
		t.Fatal("media message queued without its media row")
	}
}

func TestEventsThatNeedNoWriteReportSuccess(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	h.rec.setFail(errors.New("db down")) // nothing below may depend on the outbox
	group := textMessage(customerPhone, "", "G1", "halo grup", false)
	group.Info.Chat, group.Info.IsGroup = types.NewJID("120363000000000000", types.GroupServer), true
	reaction := textMessage(customerPhone, "", "R1", "", false)
	reaction.Message = &waE2E.Message{ReactionMessage: &waE2E.ReactionMessage{Text: proto.String("👍")}}
	for name, evt := range map[string]any{
		"group message": group,
		"reaction":      reaction,
		"disconnected":  &events.Disconnected{},
		"history sync":  &events.HistorySync{},
	} {
		if !c.emit(evt) {
			t.Fatalf("%s: handler reported failure", name)
		}
	}
	// Messages of a client that is not the session's (e.g. a foreign phone being unlinked) are not held back.
	old := h.ff.client(0)
	h.pairSession(t, "s2", "6285000000002")
	if _, err := h.m.Logout(context.Background(), "s1"); err != nil {
		t.Fatal(err)
	}
	if !old.emit(textMessage(customerPhone, "", "M9", "halo", false)) {
		t.Fatal("event of a detached client reported failure")
	}
}

func TestFailedMessageForcesReconnectForRedelivery(t *testing.T) {
	h := newHarness(t)
	h.m.redeliverBase = 20 * time.Millisecond
	c := h.pairSession(t, "s1", businessPhone)

	h.rec.setFail(errors.New("db down"))
	c.emit(textMessage(customerPhone, "", "M1", "halo", false))
	c.emit(textMessage(customerPhone, "", "M2", "halo lagi", false)) // one pending reconnect covers both
	waitFor(t, "reconnect to get the message redelivered", func() bool { return c.resetCount() == 1 })
	time.Sleep(60 * time.Millisecond)
	if n := c.resetCount(); n != 1 {
		t.Fatalf("resets = %d, want 1 for one failure burst", n)
	}

	// WhatsApp redelivers after the reconnect; the outbox works again.
	h.rec.setFail(nil)
	if !c.emit(textMessage(customerPhone, "", "M1", "halo", false)) {
		t.Fatal("redelivered message failed")
	}
	h.m.session("s1").mu.Lock()
	backoff := h.m.session("s1").redeliverDelay
	h.m.session("s1").mu.Unlock()
	if backoff != 0 {
		t.Fatalf("redelivery backoff not reset after success: %v", backoff)
	}

	// No reconnect is forced while whatsmeow is already reconnecting.
	h.rec.setFail(errors.New("db down"))
	c.emit(textMessage(customerPhone, "", "M3", "halo", false))
	c.emit(&events.Disconnected{})
	time.Sleep(80 * time.Millisecond)
	if n := c.resetCount(); n != 1 {
		t.Fatalf("resets = %d, want no extra reconnect while connecting", n)
	}
}
