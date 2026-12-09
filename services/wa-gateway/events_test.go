package main

import (
	"context"
	"net/http"
	"strings"
	"testing"
	"time"

	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
	"google.golang.org/protobuf/proto"
)

func pnJID(user string) types.JID  { return types.NewJID(user, types.DefaultUserServer) }
func lidJID(user string) types.JID { return types.NewJID(user, types.HiddenUserServer) }

// textMessage builds an inbound (or, fromMe, outbound) 1:1 text message event.
func textMessage(chatUser, altLID, id, text string, fromMe bool) *events.Message {
	src := types.MessageSource{Chat: pnJID(chatUser), Sender: types.NewADJID(chatUser, 0, 0), IsFromMe: fromMe}
	if fromMe {
		src.Sender = types.NewADJID(businessPhone, 0, 0)
		if altLID != "" {
			src.RecipientAlt = lidJID(altLID)
		}
	} else if altLID != "" {
		src.SenderAlt = lidJID(altLID)
	}
	return &events.Message{
		Info:    types.MessageInfo{MessageSource: src, ID: id, Timestamp: time.Unix(1765260000, 0)},
		Message: &waE2E.Message{Conversation: proto.String(text)},
	}
}

func lastWebhook(t *testing.T, h *harness, event string) webhookBody {
	t.Helper()
	got := h.rec.ofEvent(event)
	if len(got) == 0 {
		t.Fatalf("no %s webhook queued", event)
	}
	return got[len(got)-1]
}

func TestIncomingTextMatchesContract(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, fixtureSID, businessPhone)
	evt := textMessage(customerPhone, customerLID, "3EB0A1B2C3D4E5F60718", "Halo, pesanan saya belum sampai", false)
	evt.Info.Timestamp = time.Unix(1765260000, 0)
	evt.Info.PushName = "Budi Santoso"
	c.emit(evt)
	assertMatchesFixture(t, "message_text", lastWebhook(t, h, "message"))

	// Both identities open the reply window.
	for _, jid := range []string{customerPhone + "@s.whatsapp.net", customerLID + "@lid"} {
		if _, ok := h.st.chatAt(fixtureSID, jid); !ok {
			t.Fatalf("gw_chats has no row for %s", jid)
		}
	}
}

func TestIncomingImageMatchesContract(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, fixtureSID, businessPhone)
	c.contacts[pnJID(customerPhone).String()] = types.ContactInfo{Found: true, PushName: "Budi Santoso"}
	img := &waE2E.ImageMessage{
		Mimetype:    proto.String("image/jpeg"),
		Caption:     proto.String("Bukti transfer"),
		DirectPath:  proto.String("/v/t62/abc"),
		MediaKey:    []byte("k"),
		ContextInfo: &waE2E.ContextInfo{StanzaID: proto.String("3EB0A1B2C3D4E5F60718")},
	}
	c.emit(&events.Message{
		Info: types.MessageInfo{
			MessageSource: types.MessageSource{Chat: pnJID(customerPhone), Sender: pnJID(customerPhone)},
			ID:            "3EB0F00DFACE00000001",
			Timestamp:     time.Unix(1765260060, 0),
		},
		Message: &waE2E.Message{ImageMessage: img},
	})
	assertMatchesFixture(t, "message_image", lastWebhook(t, h, "message"))

	row, ok, _ := h.st.GetMedia(context.Background(), fixtureSID, "3EB0F00DFACE00000001")
	if !ok {
		t.Fatal("media row not stored")
	}
	if row.MimeType != "image/jpeg" || row.FileName != "3EB0F00DFACE00000001.jpg" {
		t.Fatalf("media row = %q %q", row.MimeType, row.FileName)
	}
	var stored waE2E.Message
	if err := proto.Unmarshal(row.Raw, &stored); err != nil || stored.GetImageMessage().GetDirectPath() != "/v/t62/abc" {
		t.Fatalf("stored proto = %v, %v", &stored, err)
	}
}

func TestIncomingLIDOnlyMatchesContract(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, fixtureSID, businessPhone)
	c.emit(&events.Message{
		Info: types.MessageInfo{
			MessageSource: types.MessageSource{Chat: lidJID("987654321098765"), Sender: types.NewADJID("987654321098765", 1, 0)},
			ID:            "3EB0C0FFEE0000000002",
			PushName:      "Sari",
			Timestamp:     time.Unix(1765260120, 0),
		},
		Message: &waE2E.Message{Conversation: proto.String("Kak, mau tanya stok")},
	})
	assertMatchesFixture(t, "message_lid_only", lastWebhook(t, h, "message"))
	if _, ok := h.st.chatAt(fixtureSID, "987654321098765@lid"); !ok {
		t.Fatal("gw_chats has no row for the LID")
	}
}

func TestEchoTextMatchesContract(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, fixtureSID, businessPhone)
	evt := textMessage(customerPhone, customerLID, "3EB0BEEF000000000003", "Baik kak, kami cek dulu ya", true)
	evt.Info.Timestamp = time.Unix(1765260180, 0)
	c.emit(evt)
	assertMatchesFixture(t, "message_echo_text", lastWebhook(t, h, "message"))
	if _, ok := h.st.chatAt(fixtureSID, customerPhone+"@s.whatsapp.net"); ok {
		t.Fatal("an echo opened the reply window")
	}
}

func TestReadReceiptMatchesContract(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, fixtureSID, businessPhone)
	c.emit(&events.Receipt{
		MessageSource: types.MessageSource{Chat: pnJID(customerPhone), Sender: types.NewADJID(customerPhone, 0, 0)},
		MessageIDs:    []types.MessageID{"3EB0D00D000000000004"},
		Timestamp:     time.Unix(1765260240, 0),
		Type:          types.ReceiptTypeRead,
	})
	assertMatchesFixture(t, "status_read", lastWebhook(t, h, "status"))
}

func TestReceiptMapping(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, fixtureSID, businessPhone)
	c.pnToLID[customerPhone] = customerLID
	base := func(typ types.ReceiptType) *events.Receipt {
		return &events.Receipt{
			MessageSource: types.MessageSource{Chat: lidJID(customerLID), Sender: lidJID(customerLID)},
			MessageIDs:    []types.MessageID{"A", "B"},
			Timestamp:     time.Unix(1765260240, 0),
			Type:          typ,
		}
	}
	c.emit(base(types.ReceiptTypeDelivered))
	body := lastWebhook(t, h, "status")
	statuses := body.Data.(statusData).Statuses
	if len(statuses) != 2 || statuses[0].Status != "delivered" || statuses[1].ID != "B" || statuses[0].RecipientID != customerPhone {
		t.Fatalf("statuses = %+v", statuses)
	}
	c.emit(base(types.ReceiptTypePlayed))
	if s := lastWebhook(t, h, "status").Data.(statusData).Statuses[0]; s.Status != "read" {
		t.Fatalf("played -> %s", s.Status)
	}
	n := len(h.rec.ofEvent("status"))
	ignored := []*events.Receipt{base(types.ReceiptTypeReadSelf), base(types.ReceiptTypeSender), base(types.ReceiptTypeRetry)}
	fromMe := base(types.ReceiptTypeRead)
	fromMe.IsFromMe = true
	group := base(types.ReceiptTypeRead)
	group.Chat, group.IsGroup = types.NewJID("120363000000000000", types.GroupServer), true
	ignored = append(ignored, fromMe, group)
	for _, r := range ignored {
		c.emit(r)
	}
	if got := len(h.rec.ofEvent("status")); got != n {
		t.Fatalf("%d receipts forwarded that should be ignored", got-n)
	}
	// A LID-only recipient is identified as <lid>@lid.
	lidOnly := base(types.ReceiptTypeRead)
	lidOnly.Chat = lidJID("555")
	c.emit(lidOnly)
	if s := lastWebhook(t, h, "status").Data.(statusData).Statuses[0]; s.RecipientID != "555@lid" {
		t.Fatalf("recipient_id = %s", s.RecipientID)
	}
}

func TestSessionStatusMatchesContract(t *testing.T) {
	h := newHarness(t)
	h.ff.configure = func(c *fakeClient) { c.pushName = "Toko Contoh" }
	c := h.pairSession(t, fixtureSID, businessPhone)
	assertMatchesFixture(t, "session_connected", lastWebhook(t, h, "session"))

	c.emit(&events.LoggedOut{OnConnect: false, Reason: events.ConnectFailureLoggedOut})
	waitFor(t, "logged out", func() bool { return h.m.Status(fixtureSID).Status == statusNotPaired })
	assertMatchesFixture(t, "session_logged_out", lastWebhook(t, h, "session"))
}

func TestSkipsGroupBroadcastNewsletterAndSelfChat(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	c.ownLID = lidJID("100000000000001")
	msg := func(src types.MessageSource) *events.Message {
		return &events.Message{
			Info:    types.MessageInfo{MessageSource: src, ID: "X", Timestamp: time.Unix(1765260000, 0)},
			Message: &waE2E.Message{Conversation: proto.String("hi")},
		}
	}
	someone := types.NewADJID(customerPhone, 0, 0)
	for name, src := range map[string]types.MessageSource{
		"group":          {Chat: types.NewJID("120363000000000000", types.GroupServer), Sender: someone, IsGroup: true},
		"status":         {Chat: types.StatusBroadcastJID, Sender: someone, IsGroup: true},
		"broadcast list": {Chat: types.NewJID("1765000000", types.BroadcastServer), Sender: someone, IsGroup: true},
		"newsletter":     {Chat: types.NewJID("120363111111111111", types.NewsletterServer), Sender: types.NewJID("120363111111111111", types.NewsletterServer)},
		"self chat":      {Chat: pnJID(businessPhone), Sender: types.NewADJID(businessPhone, 0, 2), IsFromMe: true},
		"self chat lid":  {Chat: lidJID("100000000000001"), Sender: types.NewADJID("100000000000001", 1, 2), IsFromMe: true},
		"meta ai":        {Chat: types.MetaAIJID, Sender: types.MetaAIJID},
		"whatsapp psa":   {Chat: types.PSAJID, Sender: types.PSAJID},
	} {
		c.emit(msg(src))
		if got := len(h.rec.ofEvent("message")); got != 0 {
			t.Fatalf("%s: message forwarded", name)
		}
	}
	c.emit(&events.Receipt{
		MessageSource: types.MessageSource{Chat: types.NewJID("120363000000000000", types.GroupServer), Sender: someone, IsGroup: true},
		MessageIDs:    []string{"X"}, Type: types.ReceiptTypeRead, Timestamp: time.Unix(1765260000, 0),
	})
	if len(h.rec.ofEvent("status")) != 0 {
		t.Fatal("group receipt forwarded")
	}
}

func TestSkipsReactionProtocolAndEdit(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	src := types.MessageSource{Chat: pnJID(customerPhone), Sender: types.NewADJID(customerPhone, 0, 0)}
	info := types.MessageInfo{MessageSource: src, ID: "X", Timestamp: time.Unix(1765260000, 0)}
	edit := info
	edit.Edit = types.EditAttributeMessageEdit
	revoke := info
	revoke.Edit = types.EditAttributeSenderRevoke
	pin := info
	pin.Edit = types.EditAttributePinInChat
	for name, evt := range map[string]*events.Message{
		"reaction": {Info: info, Message: &waE2E.Message{ReactionMessage: &waE2E.ReactionMessage{Text: proto.String("👍")}}},
		"protocol revoke": {Info: revoke, Message: &waE2E.Message{ProtocolMessage: &waE2E.ProtocolMessage{
			Type: waE2E.ProtocolMessage_REVOKE.Enum()}}},
		"edit (unwrapped)": {Info: info, IsEdit: true, Message: &waE2E.Message{Conversation: proto.String("fixed typo")}},
		"edit attribute":   {Info: edit, Message: &waE2E.Message{Conversation: proto.String("fixed typo")}},
		"pin":              {Info: pin, Message: &waE2E.Message{PinInChatMessage: &waE2E.PinInChatMessage{}}},
		"poll vote":        {Info: info, Message: &waE2E.Message{PollUpdateMessage: &waE2E.PollUpdateMessage{}}},
		"key distribution": {Info: info, Message: &waE2E.Message{SenderKeyDistributionMessage: &waE2E.SenderKeyDistributionMessage{}, MessageContextInfo: &waE2E.MessageContextInfo{}}},
		"album header":     {Info: info, Message: &waE2E.Message{AlbumMessage: &waE2E.AlbumMessage{ExpectedImageCount: proto.Uint32(3)}}},
		"call log":         {Info: info, Message: &waE2E.Message{CallLogMesssage: &waE2E.CallLogMessage{}}},
	} {
		c.emit(evt)
		if got := len(h.rec.ofEvent("message")); got != 0 {
			t.Fatalf("%s: message forwarded", name)
		}
	}
}

func TestEchoOfOwnSendIsSuppressed(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	c.emit(textMessage(customerPhone, "", "IN1", "halo", false)) // opens the window
	rec := h.do(t, http.MethodPost, "/sessions/s1/messages", strings.NewReader(`{"to":"6281234567890","text":"siap kak"}`), nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("send: %d %s", rec.Code, rec.Body)
	}
	sentID := decodeJSON(t, rec)["id"].(string)
	before := len(h.rec.ofEvent("message"))

	c.emit(textMessage(customerPhone, "", sentID, "siap kak", true))
	if got := len(h.rec.ofEvent("message")); got != before {
		t.Fatal("echo of a Tuntas send was forwarded")
	}
	// A message typed on the phone is still forwarded as an echo.
	c.emit(textMessage(customerPhone, "", "3EB0PHONE0001", "dari HP", true))
	body := lastWebhook(t, h, "message")
	echoes := body.Data.(messageData).MessageEchoes
	if len(echoes) != 1 || echoes[0].ID != "3EB0PHONE0001" || echoes[0].From != businessPhone || echoes[0].To != customerPhone {
		t.Fatalf("echo payload = %+v", body.Data)
	}
}

func TestMediaAndOtherContentTypes(t *testing.T) {
	h := newHarness(t)
	c := h.pairSession(t, "s1", businessPhone)
	send := func(id string, m *waE2E.Message) waMessage {
		t.Helper()
		c.emit(&events.Message{
			Info: types.MessageInfo{
				MessageSource: types.MessageSource{Chat: pnJID(customerPhone), Sender: pnJID(customerPhone)},
				ID:            id, Timestamp: time.Unix(1765260000, 0),
			},
			Message: m,
		})
		body := lastWebhook(t, h, "message")
		msgs := body.Data.(messageData).Messages
		if len(msgs) != 1 || msgs[0].ID != id {
			t.Fatalf("%s: messages = %+v", id, msgs)
		}
		return msgs[0]
	}

	voice := send("V1", &waE2E.Message{AudioMessage: &waE2E.AudioMessage{Mimetype: proto.String("audio/ogg; codecs=opus"), PTT: proto.Bool(true)}})
	if voice.Type != "audio" || voice.Audio == nil || !voice.Audio.Voice || voice.Audio.ID != "V1" || voice.Audio.MimeType != "audio/ogg; codecs=opus" {
		t.Fatalf("voice = %+v", voice.Audio)
	}
	if row, _, _ := h.st.GetMedia(context.Background(), "s1", "V1"); row.FileName != "V1.ogg" {
		t.Fatalf("voice file name = %q", row.FileName)
	}

	doc := send("D1", &waE2E.Message{DocumentMessage: &waE2E.DocumentMessage{
		Mimetype: proto.String("application/pdf"), FileName: proto.String("Invoice 12.pdf"), Caption: proto.String("ini invoice")}})
	if doc.Document == nil || doc.Document.Filename != "Invoice 12.pdf" || doc.Document.Caption != "ini invoice" {
		t.Fatalf("document = %+v", doc.Document)
	}
	if row, _, _ := h.st.GetMedia(context.Background(), "s1", "D1"); row.FileName != "Invoice 12.pdf" {
		t.Fatalf("document file name = %q", row.FileName)
	}

	vid := send("VID1", &waE2E.Message{VideoMessage: &waE2E.VideoMessage{Mimetype: proto.String("video/mp4"), Caption: proto.String("lihat")}})
	if vid.Video == nil || vid.Video.Caption != "lihat" {
		t.Fatalf("video = %+v", vid.Video)
	}
	stk := send("S1", &waE2E.Message{StickerMessage: &waE2E.StickerMessage{Mimetype: proto.String("image/webp")}})
	if stk.Type != "sticker" || stk.Sticker == nil || stk.Sticker.MimeType != "image/webp" {
		t.Fatalf("sticker = %+v", stk.Sticker)
	}

	loc := send("L1", &waE2E.Message{LocationMessage: &waE2E.LocationMessage{
		DegreesLatitude: proto.Float64(-6.2), DegreesLongitude: proto.Float64(106.8), Name: proto.String("Toko"), Address: proto.String("Jl. Sudirman")}})
	if loc.Location == nil || loc.Location.Latitude != -6.2 || loc.Location.Name != "Toko" || loc.Location.URL != "" {
		t.Fatalf("location = %+v", loc.Location)
	}
	if _, ok, _ := h.st.GetMedia(context.Background(), "s1", "L1"); ok {
		t.Fatal("a location stored a media row")
	}

	card := send("C1", &waE2E.Message{ContactMessage: &waE2E.ContactMessage{
		DisplayName: proto.String("Andi"),
		Vcard:       proto.String("BEGIN:VCARD\nVERSION:3.0\nFN:Andi\nitem1.TEL;waid=6281200000000:+62 812-0000-0000\nitem1.X-ABLabel:Mobile\nEND:VCARD"),
	}})
	if card.Type != "contacts" || len(card.Contacts) != 1 || card.Contacts[0].Name.FormattedName != "Andi" ||
		len(card.Contacts[0].Phones) != 1 || card.Contacts[0].Phones[0].Phone != "+62 812-0000-0000" {
		t.Fatalf("contacts = %+v", card.Contacts)
	}

	poll := send("P1", &waE2E.Message{PollCreationMessageV3: &waE2E.PollCreationMessage{Name: proto.String("?")}, MessageContextInfo: &waE2E.MessageContextInfo{}})
	if poll.Type != "unsupported" || poll.Text != nil {
		t.Fatalf("poll = %+v", poll)
	}

	quoted := send("Q1", &waE2E.Message{ExtendedTextMessage: &waE2E.ExtendedTextMessage{
		Text: proto.String("yang ini"), ContextInfo: &waE2E.ContextInfo{StanzaID: proto.String("ORIG1")}}})
	if quoted.Text == nil || quoted.Text.Body != "yang ini" || quoted.Context == nil || quoted.Context.ID != "ORIG1" {
		t.Fatalf("quoted text = %+v", quoted)
	}

	album := send("AL1", &waE2E.Message{
		AssociatedChildMessage: &waE2E.FutureProofMessage{Message: &waE2E.Message{
			ImageMessage: &waE2E.ImageMessage{Mimetype: proto.String("image/png")},
		}},
		MessageContextInfo: &waE2E.MessageContextInfo{MessageAssociation: &waE2E.MessageAssociation{
			AssociationType: waE2E.MessageAssociation_MEDIA_ALBUM.Enum()}},
	})
	if album.Type != "image" || album.Image == nil || album.Image.MimeType != "image/png" {
		t.Fatalf("album photo = %+v", album)
	}
}

func TestResolvePeerUsesAlternateAddressAndLIDMap(t *testing.T) {
	c := newFakeClient(clientHooks{})
	c.pnToLID[customerPhone] = customerLID
	ctx := context.Background()
	cases := []struct {
		name string
		src  types.MessageSource
		want identity
	}{
		{"pn chat + sender_lid", types.MessageSource{Chat: pnJID("1111111"), SenderAlt: types.NewADJID("222", 1, 3)}, identity{"1111111", "222"}},
		{"pn chat + lid map", types.MessageSource{Chat: pnJID(customerPhone)}, identity{customerPhone, customerLID}},
		{"lid chat + sender_pn", types.MessageSource{Chat: lidJID("333"), SenderAlt: types.NewADJID("4444444", 0, 2)}, identity{"4444444", "333"}},
		{"lid chat + lid map", types.MessageSource{Chat: lidJID(customerLID)}, identity{customerPhone, customerLID}},
		{"lid only", types.MessageSource{Chat: lidJID("555")}, identity{"", "555"}},
		{"echo uses recipient alt", types.MessageSource{Chat: lidJID("666"), IsFromMe: true, SenderAlt: pnJID("9"), RecipientAlt: pnJID("7777777")}, identity{"7777777", "666"}},
	}
	for _, tc := range cases {
		if got := resolvePeer(ctx, tc.src, c); got != tc.want {
			t.Errorf("%s: got %+v, want %+v", tc.name, got, tc.want)
		}
	}
}

func TestContactNamePriority(t *testing.T) {
	c := newFakeClient(clientHooks{})
	ctx := context.Background()
	peer := identity{Phone: customerPhone, LID: customerLID}
	info := types.MessageInfo{PushName: "Push"}
	if got := resolveContactName(ctx, c, peer, info); got != "Push" {
		t.Fatalf("push name: %q", got)
	}
	c.contacts[lidJID(customerLID).String()] = types.ContactInfo{FullName: "Budi (VIP)", PushName: "Stored"}
	if got := resolveContactName(ctx, c, peer, info); got != "Budi (VIP)" {
		t.Fatalf("address book name: %q", got)
	}
	c.contacts = map[string]types.ContactInfo{pnJID(customerPhone).String(): {BusinessName: "PT Budi"}}
	if got := resolveContactName(ctx, c, peer, types.MessageInfo{PushName: "-"}); got != "PT Budi" {
		t.Fatalf("business name: %q", got)
	}
	if got := resolveContactName(ctx, newFakeClient(clientHooks{}), peer, types.MessageInfo{}); got != "" {
		t.Fatalf("no name: %q", got)
	}
}

func TestMediaFileNames(t *testing.T) {
	cases := map[[3]string]string{
		{"ID1", "image/jpeg", ""}:                   "ID1.jpg",
		{"ID2", "audio/ogg; codecs=opus", ""}:       "ID2.ogg",
		{"ID3", "application/pdf", "../../x/a.pdf"}: "a.pdf",
		{"ID4", "application/x-unknown-thing", ""}:  "ID4.bin",
		{"ID5", "video/mp4", `C:\\Users\\b.mp4`}:    "b.mp4",
	}
	for in, want := range cases {
		if got := mediaFileName(in[0], in[1], in[2]); got != want {
			t.Errorf("mediaFileName%v = %q, want %q", in, got, want)
		}
	}
}
