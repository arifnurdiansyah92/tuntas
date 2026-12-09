package main

import (
	"context"
	"math"
	"mime"
	"path"
	"strconv"
	"strings"

	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/reflect/protoreflect"
)

// webhookBody is the JSON body of every webhook: {"event","session_id","data"}.
type webhookBody struct {
	Event     string `json:"event"`
	SessionID string `json:"session_id"`
	Data      any    `json:"data"`
}

// identity is a customer's WhatsApp identity: phone digits and/or LID digits.
type identity struct {
	Phone string
	LID   string
}

func (id identity) empty() bool { return id.Phone == "" && id.LID == "" }

// userID is the LID in the "<lid>@lid" form used by the payloads ("" when unknown).
func (id identity) userID() string {
	if id.LID == "" {
		return ""
	}
	return id.LID + "@" + types.HiddenUserServer
}

// chatJIDs are the gw_chats keys for this identity (phone JID and LID JID when known).
func (id identity) chatJIDs() []string {
	var out []string
	if id.Phone != "" {
		out = append(out, id.Phone+"@"+types.DefaultUserServer)
	}
	if id.LID != "" {
		out = append(out, id.userID())
	}
	return out
}

type lidLookup interface {
	PNForLID(ctx context.Context, lid types.JID) types.JID
	LIDForPN(ctx context.Context, pn types.JID) types.JID
}

type contactLookup interface {
	Contact(ctx context.Context, jid types.JID) types.ContactInfo
}

// resolvePeer works out the customer's phone and LID for a 1:1 chat: the chat
// JID gives one form, the alternate address on the stanza (SenderAlt for
// inbound, RecipientAlt for own messages) or the LID map gives the other.
func resolvePeer(ctx context.Context, src types.MessageSource, lids lidLookup) identity {
	chat := src.Chat.ToNonAD()
	alt := src.SenderAlt
	if src.IsFromMe {
		alt = src.RecipientAlt
	}
	alt = alt.ToNonAD()
	var id identity
	switch chat.Server {
	case types.DefaultUserServer:
		id.Phone = chat.User
		if alt.Server == types.HiddenUserServer {
			id.LID = alt.User
		} else if lid := lids.LIDForPN(ctx, chat); lid.Server == types.HiddenUserServer {
			id.LID = lid.User
		}
	case types.HiddenUserServer:
		id.LID = chat.User
		if alt.Server == types.DefaultUserServer {
			id.Phone = alt.User
		} else if pn := lids.PNForLID(ctx, chat); pn.Server == types.DefaultUserServer {
			id.Phone = pn.User
		}
	}
	return id
}

// resolveContactName picks the customer's display name: the business phone's
// address-book name, then the WhatsApp push name, then the business name.
func resolveContactName(ctx context.Context, contacts contactLookup, peer identity, info types.MessageInfo) string {
	var known []types.ContactInfo
	if peer.Phone != "" {
		known = append(known, contacts.Contact(ctx, types.NewJID(peer.Phone, types.DefaultUserServer)))
	}
	if peer.LID != "" {
		known = append(known, contacts.Contact(ctx, types.NewJID(peer.LID, types.HiddenUserServer)))
	}
	for _, c := range known {
		if c.FullName != "" {
			return c.FullName
		}
	}
	if info.PushName != "" && info.PushName != "-" {
		return info.PushName
	}
	for _, c := range known {
		if c.PushName != "" {
			return c.PushName
		}
	}
	for _, c := range known {
		if c.BusinessName != "" {
			return c.BusinessName
		}
	}
	if info.VerifiedName != nil && info.VerifiedName.Details != nil {
		return info.VerifiedName.Details.GetVerifiedName()
	}
	return ""
}

// isCustomerChat reports whether chat is a 1:1 chat with someone else: groups,
// status/broadcast lists, newsletters, bots, WhatsApp's own notices and the
// business's chat with itself are not.
func isCustomerChat(chat types.JID, isGroup bool, ownPhone, ownLID string) bool {
	chat = chat.ToNonAD()
	if isGroup || chat.User == "" || chat.IsBot() {
		return false
	}
	switch chat.Server {
	case types.DefaultUserServer:
		return chat.User != ownPhone && chat.User != types.PSAJID.User
	case types.HiddenUserServer:
		return ownLID == "" || chat.User != ownLID
	default:
		return false
	}
}

// --- payload shapes (see testdata/contract) ---

type messageData struct {
	Contacts      []waContact `json:"contacts,omitempty"`
	Messages      []waMessage `json:"messages,omitempty"`
	MessageEchoes []waMessage `json:"message_echoes,omitempty"`
}

type waContact struct {
	WaID    string     `json:"wa_id,omitempty"`
	UserID  string     `json:"user_id,omitempty"`
	Profile *waProfile `json:"profile,omitempty"`
}

type waProfile struct {
	Name string `json:"name"`
}

type waMessage struct {
	ID         string            `json:"id"`
	From       string            `json:"from,omitempty"`
	FromUserID string            `json:"from_user_id,omitempty"`
	To         string            `json:"to,omitempty"`
	ToUserID   string            `json:"to_user_id,omitempty"`
	Timestamp  string            `json:"timestamp"`
	Type       string            `json:"type"`
	Text       *waText           `json:"text,omitempty"`
	Image      *waMedia          `json:"image,omitempty"`
	Video      *waMedia          `json:"video,omitempty"`
	Sticker    *waMedia          `json:"sticker,omitempty"`
	Audio      *waAudio          `json:"audio,omitempty"`
	Document   *waDocument       `json:"document,omitempty"`
	Location   *waLocation       `json:"location,omitempty"`
	Contacts   []waSharedContact `json:"contacts,omitempty"`
	Context    *waContext        `json:"context,omitempty"`
}

type waText struct {
	Body string `json:"body"`
}

type waMedia struct {
	ID       string `json:"id"`
	MimeType string `json:"mime_type"`
	Caption  string `json:"caption,omitempty"`
}

type waAudio struct {
	ID       string `json:"id"`
	MimeType string `json:"mime_type"`
	Voice    bool   `json:"voice"`
}

type waDocument struct {
	ID       string `json:"id"`
	MimeType string `json:"mime_type"`
	Filename string `json:"filename"`
	Caption  string `json:"caption,omitempty"`
}

type waLocation struct {
	Latitude  float64 `json:"latitude"`
	Longitude float64 `json:"longitude"`
	Name      string  `json:"name,omitempty"`
	Address   string  `json:"address,omitempty"`
	URL       string  `json:"url,omitempty"`
}

type waSharedContact struct {
	Name   waContactName    `json:"name"`
	Phones []waContactPhone `json:"phones"`
}

type waContactName struct {
	FormattedName string `json:"formatted_name"`
}

type waContactPhone struct {
	Phone string `json:"phone"`
}

type waContext struct {
	ID string `json:"id"`
}

type statusData struct {
	Statuses []waStatus `json:"statuses"`
}

type waStatus struct {
	ID          string `json:"id"`
	Status      string `json:"status"`
	Timestamp   string `json:"timestamp"`
	RecipientID string `json:"recipient_id"`
}

// mediaRow is a gw_media row: the message proto needed to download the media later.
type mediaRow struct {
	SessionID string
	MessageID string
	Raw       []byte
	MimeType  string
	FileName  string
}

// --- message mapping ---

type messageInput struct {
	SessionID   string
	Event       *events.Message
	Peer        identity // the customer (sender of inbound, recipient of echoes)
	ContactName string   // inbound only; "" omits profile
	OwnPhone    string   // the business number (session device user)
	OwnLID      string
}

type messageOutput struct {
	Body  webhookBody
	Type  string
	Media *mediaRow // set for downloadable media
}

// buildMessageWebhook maps a whatsmeow message to the "message" webhook.
// ok=false means the message is not forwarded (non-1:1 chat, edit, protocol
// message, reaction, …). It is pure: identity and names are resolved by the caller.
func buildMessageWebhook(in messageInput) (out messageOutput, ok bool) {
	evt := in.Event
	if evt == nil || evt.Message == nil || in.Peer.empty() {
		return out, false
	}
	info := evt.Info
	if !isCustomerChat(info.Chat, info.IsGroup, in.OwnPhone, in.OwnLID) {
		return out, false
	}
	if evt.IsEdit || info.Edit != types.EditAttributeEmpty {
		return out, false
	}
	c, ok := extractContent(evt.Message)
	if !ok {
		return out, false
	}

	msg := waMessage{
		ID:        info.ID,
		Timestamp: strconv.FormatInt(info.Timestamp.Unix(), 10),
		Type:      c.kind,
	}
	fileName := ""
	if c.media {
		fileName = mediaFileName(info.ID, c.mimeType, c.fileName)
	}
	switch c.kind {
	case "text":
		msg.Text = &waText{Body: c.text}
	case "image":
		msg.Image = &waMedia{ID: info.ID, MimeType: c.mimeType, Caption: c.caption}
	case "video":
		msg.Video = &waMedia{ID: info.ID, MimeType: c.mimeType, Caption: c.caption}
	case "sticker":
		msg.Sticker = &waMedia{ID: info.ID, MimeType: c.mimeType}
	case "audio":
		msg.Audio = &waAudio{ID: info.ID, MimeType: c.mimeType, Voice: c.voice}
	case "document":
		msg.Document = &waDocument{ID: info.ID, MimeType: c.mimeType, Filename: fileName, Caption: c.caption}
	case "location":
		msg.Location = c.location
	case "contacts":
		msg.Contacts = c.contacts
	}
	if c.quotedID != "" {
		msg.Context = &waContext{ID: c.quotedID}
	}

	var data messageData
	if info.IsFromMe {
		msg.From = in.OwnPhone
		msg.To = in.Peer.Phone
		msg.ToUserID = in.Peer.userID()
		data.MessageEchoes = []waMessage{msg}
	} else {
		msg.From = in.Peer.Phone
		msg.FromUserID = in.Peer.userID()
		contact := waContact{WaID: in.Peer.Phone, UserID: in.Peer.userID()}
		if in.ContactName != "" {
			contact.Profile = &waProfile{Name: in.ContactName}
		}
		data.Contacts = []waContact{contact}
		data.Messages = []waMessage{msg}
	}

	out = messageOutput{
		Body: webhookBody{Event: "message", SessionID: in.SessionID, Data: data},
		Type: c.kind,
	}
	if c.media {
		if raw, err := proto.Marshal(c.source); err == nil && len(raw) > 0 {
			out.Media = &mediaRow{
				SessionID: in.SessionID,
				MessageID: info.ID,
				Raw:       raw,
				MimeType:  c.mimeType,
				FileName:  fileName,
			}
		}
	}
	return out, true
}

// buildStatusWebhook maps a receipt from the customer to the "status" webhook.
func buildStatusWebhook(sessionID string, evt *events.Receipt, peer identity, ownPhone, ownLID string) (webhookBody, bool) {
	if evt == nil || evt.IsFromMe || !isCustomerChat(evt.Chat, evt.IsGroup, ownPhone, ownLID) {
		return webhookBody{}, false
	}
	var status string
	switch evt.Type {
	case types.ReceiptTypeDelivered:
		status = "delivered"
	case types.ReceiptTypeRead, types.ReceiptTypePlayed:
		status = "read"
	default: // read-self, played-self, sender, retry, server-error, inactive, …
		return webhookBody{}, false
	}
	recipient := peer.Phone
	if recipient == "" {
		recipient = peer.userID()
	}
	if recipient == "" {
		return webhookBody{}, false
	}
	ts := strconv.FormatInt(evt.Timestamp.Unix(), 10)
	statuses := make([]waStatus, 0, len(evt.MessageIDs))
	for _, id := range evt.MessageIDs {
		if id == "" {
			continue
		}
		statuses = append(statuses, waStatus{ID: id, Status: status, Timestamp: ts, RecipientID: recipient})
	}
	if len(statuses) == 0 {
		return webhookBody{}, false
	}
	return webhookBody{Event: "status", SessionID: sessionID, Data: statusData{Statuses: statuses}}, true
}

func sessionWebhook(st SessionStatus) webhookBody {
	return webhookBody{Event: "session", SessionID: st.ID, Data: st}
}

// --- content extraction ---

type content struct {
	kind     string // text|image|video|sticker|audio|document|location|contacts|unsupported
	text     string
	caption  string
	mimeType string
	fileName string // document file name as sent
	voice    bool
	location *waLocation
	contacts []waSharedContact
	quotedID string
	media    bool
	source   *waE2E.Message // message holding the media part (stored for later download)
}

// invisibleFields are message parts that never show up as a chat bubble.
// A message made only of these is not forwarded at all.
var invisibleFields = map[string]bool{
	"senderKeyDistributionMessage":               true,
	"fastRatchetKeySenderKeyDistributionMessage": true,
	"messageContextInfo":                         true,
	"protocolMessage":                            true, // revokes, edits, ephemeral settings, history sync, app state keys
	"reactionMessage":                            true,
	"encReactionMessage":                         true,
	"pollUpdateMessage":                          true,
	"keepInChatMessage":                          true,
	"pinInChatMessage":                           true,
	"editedMessage":                              true,
	"encEventResponseMessage":                    true,
	"encCommentMessage":                          true,
	"secretEncryptedMessage":                     true,
	"albumMessage":                               true, // album header; the photos arrive as their own messages
	"associatedChildMessage":                     true, // HD copies etc. of a message already delivered
	"messageHistoryBundle":                       true,
	"messageHistoryNotice":                       true,
	"stickerSyncRmrMessage":                      true,
	"groupRootKeyShare":                          true,
	"rootSecretDistributeMessage":                true,
	"call":                                       true, // calls are ignored
	"callLogMesssage":                            true,
	"bcallMessage":                               true,
}

// extractContent returns the forwardable content of msg, or ok=false when the
// message must be skipped entirely.
func extractContent(msg *waE2E.Message) (content, bool) {
	if msg == nil {
		return content{}, false
	}
	// Album photos may arrive wrapped as associated children of the album header.
	if child := msg.GetAssociatedChildMessage().GetMessage(); child != nil {
		if isAlbumChild(msg, child) {
			return extractContent(child)
		}
		return content{}, false
	}
	switch {
	case msg.GetConversation() != "":
		return content{kind: "text", text: msg.GetConversation()}, true
	case msg.GetExtendedTextMessage().GetText() != "":
		m := msg.GetExtendedTextMessage()
		return content{kind: "text", text: m.GetText(), quotedID: quotedID(m.GetContextInfo())}, true
	case msg.GetImageMessage() != nil:
		return imageContent(msg, msg.GetImageMessage()), true
	case msg.GetInstantImageMessage() != nil:
		return imageContent(msg, msg.GetInstantImageMessage()), true
	case msg.GetVideoMessage() != nil:
		return videoContent(msg, msg.GetVideoMessage()), true
	case msg.GetPtvMessage() != nil:
		return videoContent(msg, msg.GetPtvMessage()), true
	case msg.GetInstantVideoMessage() != nil:
		return videoContent(msg, msg.GetInstantVideoMessage()), true
	case msg.GetStickerMessage() != nil:
		m := msg.GetStickerMessage()
		return content{kind: "sticker", mimeType: mimeOr(m.GetMimetype(), "image/webp"),
			quotedID: quotedID(m.GetContextInfo()), media: true, source: msg}, true
	case msg.GetAudioMessage() != nil:
		m := msg.GetAudioMessage()
		return content{kind: "audio", mimeType: mimeOr(m.GetMimetype(), "audio/ogg"), voice: m.GetPTT(),
			quotedID: quotedID(m.GetContextInfo()), media: true, source: msg}, true
	case msg.GetDocumentMessage() != nil:
		m := msg.GetDocumentMessage()
		return content{kind: "document", mimeType: mimeOr(m.GetMimetype(), "application/octet-stream"),
			fileName: m.GetFileName(), caption: m.GetCaption(),
			quotedID: quotedID(m.GetContextInfo()), media: true, source: msg}, true
	case msg.GetLocationMessage() != nil:
		m := msg.GetLocationMessage()
		return content{kind: "location", location: &waLocation{
			Latitude: finite(m.GetDegreesLatitude()), Longitude: finite(m.GetDegreesLongitude()),
			Name: m.GetName(), Address: m.GetAddress(), URL: m.GetURL(),
		}, quotedID: quotedID(m.GetContextInfo())}, true
	case msg.GetLiveLocationMessage() != nil:
		m := msg.GetLiveLocationMessage()
		return content{kind: "location", location: &waLocation{
			Latitude: finite(m.GetDegreesLatitude()), Longitude: finite(m.GetDegreesLongitude()),
		}, quotedID: quotedID(m.GetContextInfo())}, true
	case msg.GetContactMessage() != nil:
		m := msg.GetContactMessage()
		return content{kind: "contacts", contacts: []waSharedContact{sharedContact(m.GetDisplayName(), m.GetVcard())},
			quotedID: quotedID(m.GetContextInfo())}, true
	case msg.GetContactsArrayMessage() != nil:
		m := msg.GetContactsArrayMessage()
		var list []waSharedContact
		for _, cm := range m.GetContacts() {
			list = append(list, sharedContact(cm.GetDisplayName(), cm.GetVcard()))
		}
		if len(list) == 0 {
			return content{kind: "unsupported"}, true
		}
		return content{kind: "contacts", contacts: list, quotedID: quotedID(m.GetContextInfo())}, true
	}
	if !hasVisiblePart(msg) {
		return content{}, false
	}
	return content{kind: "unsupported"}, true
}

func imageContent(msg *waE2E.Message, m *waE2E.ImageMessage) content {
	return content{kind: "image", mimeType: mimeOr(m.GetMimetype(), "image/jpeg"), caption: m.GetCaption(),
		quotedID: quotedID(m.GetContextInfo()), media: true, source: msg}
}

func videoContent(msg *waE2E.Message, m *waE2E.VideoMessage) content {
	return content{kind: "video", mimeType: mimeOr(m.GetMimetype(), "video/mp4"), caption: m.GetCaption(),
		quotedID: quotedID(m.GetContextInfo()), media: true, source: msg}
}

func hasVisiblePart(msg *waE2E.Message) bool {
	visible := false
	msg.ProtoReflect().Range(func(fd protoreflect.FieldDescriptor, _ protoreflect.Value) bool {
		if !invisibleFields[string(fd.Name())] {
			visible = true
			return false
		}
		return true
	})
	return visible
}

func isAlbumChild(parent, child *waE2E.Message) bool {
	album := waE2E.MessageAssociation_MEDIA_ALBUM
	for _, m := range []*waE2E.Message{child, parent} {
		if a := m.GetMessageContextInfo().GetMessageAssociation(); a != nil {
			return a.GetAssociationType() == album
		}
	}
	return false
}

// finite keeps JSON encodable: NaN/Inf (malformed coordinates) become 0.
func finite(f float64) float64 {
	if math.IsNaN(f) || math.IsInf(f, 0) {
		return 0
	}
	return f
}

func quotedID(ci *waE2E.ContextInfo) string {
	return ci.GetStanzaID()
}

func mimeOr(mimeType, fallback string) string {
	if strings.TrimSpace(mimeType) == "" {
		return fallback
	}
	return mimeType
}

// sharedContact maps a shared vCard to the contacts[] entry shape.
func sharedContact(displayName, vcard string) waSharedContact {
	name := strings.TrimSpace(displayName)
	var phones []waContactPhone
	for _, line := range strings.Split(strings.ReplaceAll(vcard, "\r\n", "\n"), "\n") {
		key, value, ok := strings.Cut(line, ":")
		if !ok {
			continue
		}
		prop := key
		if i := strings.IndexByte(prop, ';'); i >= 0 {
			prop = prop[:i]
		}
		if i := strings.LastIndexByte(prop, '.'); i >= 0 { // "item1.TEL"
			prop = prop[i+1:]
		}
		value = strings.TrimSpace(value)
		switch strings.ToUpper(prop) {
		case "TEL":
			if value != "" {
				phones = append(phones, waContactPhone{Phone: value})
			}
		case "FN":
			if name == "" {
				name = value
			}
		}
	}
	if phones == nil {
		phones = []waContactPhone{}
	}
	return waSharedContact{Name: waContactName{FormattedName: name}, Phones: phones}
}

var mimeExtensions = map[string]string{
	"image/jpeg":                    "jpg",
	"image/png":                     "png",
	"image/webp":                    "webp",
	"image/gif":                     "gif",
	"image/heic":                    "heic",
	"video/mp4":                     "mp4",
	"video/3gpp":                    "3gp",
	"video/quicktime":               "mov",
	"video/webm":                    "webm",
	"audio/ogg":                     "ogg",
	"audio/mpeg":                    "mp3",
	"audio/mp4":                     "m4a",
	"audio/aac":                     "aac",
	"audio/amr":                     "amr",
	"audio/wav":                     "wav",
	"audio/x-wav":                   "wav",
	"audio/webm":                    "webm",
	"application/pdf":               "pdf",
	"application/zip":               "zip",
	"text/plain":                    "txt",
	"text/csv":                      "csv",
	"application/msword":            "doc",
	"application/vnd.ms-excel":      "xls",
	"application/vnd.ms-powerpoint": "ppt",
	"application/vnd.openxmlformats-officedocument.wordprocessingml.document":   "docx",
	"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet":         "xlsx",
	"application/vnd.openxmlformats-officedocument.presentationml.presentation": "pptx",
}

// baseMime strips parameters: "audio/ogg; codecs=opus" -> "audio/ogg".
func baseMime(mimeType string) string {
	base, _, _ := strings.Cut(mimeType, ";")
	return strings.ToLower(strings.TrimSpace(base))
}

func extensionForMime(mimeType string) string {
	base := baseMime(mimeType)
	if ext, ok := mimeExtensions[base]; ok {
		return ext
	}
	if exts, _ := mime.ExtensionsByType(base); len(exts) > 0 {
		return strings.TrimPrefix(exts[0], ".")
	}
	return "bin"
}

// mediaFileName is the document's own file name, else "<message id>.<ext from mime>".
func mediaFileName(messageID, mimeType, docName string) string {
	if name := sanitizeFileName(docName); name != "" {
		return name
	}
	return messageID + "." + extensionForMime(mimeType)
}

func sanitizeFileName(name string) string {
	name = strings.ReplaceAll(name, `\`, "/")
	name = strings.TrimSpace(path.Base(name))
	if name == "." || name == "/" || name == ".." {
		return ""
	}
	name = strings.Map(func(r rune) rune {
		if r < 0x20 || r == 0x7f {
			return -1
		}
		return r
	}, name)
	if len(name) > 200 {
		name = strings.ToValidUTF8(name[len(name)-200:], "")
	}
	return name
}
