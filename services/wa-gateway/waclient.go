package main

import (
	"context"
	"errors"
	"os"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/store"
	"go.mau.fi/whatsmeow/store/sqlstore"
	"go.mau.fi/whatsmeow/types"
	waLog "go.mau.fi/whatsmeow/util/log"
)

var errDeviceNotFound = errors.New("whatsmeow device not found")

// waClient is the part of *whatsmeow.Client the gateway uses. The manager and
// the HTTP handlers only talk to this interface so tests can use fakes.
type waClient interface {
	Connect() error
	Disconnect()
	// ResetConnection drops the socket and lets whatsmeow reconnect; WhatsApp
	// then redelivers messages whose receipt was withheld.
	ResetConnection()
	IsLoggedIn() bool
	GetQRChannel(ctx context.Context) (<-chan whatsmeow.QRChannelItem, error)
	// Logout unlinks the device from the phone, disconnects and deletes the local device store.
	Logout(ctx context.Context) error

	OwnJID() types.JID // paired device JID (with device part), empty before pairing
	OwnLID() types.JID
	PushName() string

	PNForLID(ctx context.Context, lid types.JID) types.JID // empty when unknown
	LIDForPN(ctx context.Context, pn types.JID) types.JID  // empty when unknown
	Contact(ctx context.Context, jid types.JID) types.ContactInfo

	GenerateMessageID() string
	SendMessage(ctx context.Context, to types.JID, msg *waE2E.Message, id string) (whatsmeow.SendResponse, error)
	Upload(ctx context.Context, data []byte, mediaType whatsmeow.MediaType) (whatsmeow.UploadResponse, error)
	DownloadToFile(ctx context.Context, msg *waE2E.Message, f *os.File) error
}

// clientHooks are installed on every new client before it connects.
type clientHooks struct {
	// OnEvent returns false when an event could not be handled. For a message,
	// whatsmeow then sends no delivery receipt, so WhatsApp keeps it queued and
	// redelivers it on the next connection.
	OnEvent func(evt any) bool
	// PrePair runs before pairing completes; returning false makes whatsmeow
	// reject the pairing so the phone never finishes linking the device.
	PrePair func(jid types.JID) bool
}

type clientFactory interface {
	// NewClient loads the stored device (errDeviceNotFound when it is gone) or,
	// for an empty JID, creates a fresh unpaired device.
	NewClient(ctx context.Context, sessionID string, device types.JID, hooks clientHooks) (waClient, error)
	// DeleteDevice removes a device and (by cascade) all its whatsmeow rows. Idempotent.
	DeleteDevice(ctx context.Context, device types.JID) error
	DeviceJIDs(ctx context.Context) ([]types.JID, error)
}

type waFactory struct {
	container *sqlstore.Container
}

func (f *waFactory) NewClient(ctx context.Context, sessionID string, device types.JID, hooks clientHooks) (waClient, error) {
	var dev *store.Device
	if device.IsEmpty() {
		dev = f.container.NewDevice()
	} else {
		d, err := f.container.GetDevice(ctx, device)
		if err != nil {
			return nil, err
		}
		if d == nil {
			return nil, errDeviceNotFound
		}
		dev = d
	}
	cli := whatsmeow.NewClient(dev, waLog.Stdout("WA/"+sessionID, "INFO", false))
	cli.EnableAutoReconnect = true
	// Paired sessions retry network failures of the first connect in the
	// background; an unpaired client must fail fast so pairing can report it.
	cli.InitialAutoReconnect = !device.IsEmpty()
	// History is never imported: do not download the history blobs the phone
	// uploads after pairing. whatsmeow still acknowledges each notification to
	// the phone (DisableManualHistorySyncReceipt stays false).
	cli.ManualHistorySyncDownload = true
	// Keep each decrypted message in whatsmeow_event_buffer until our handler
	// succeeds: a message whose receipt we withheld is redelivered by WhatsApp,
	// and the Signal ratchet has already moved on, so it is replayed from the
	// buffer instead of failing to decrypt.
	cli.EnableDecryptedEventBuffer = true
	if hooks.PrePair != nil {
		cli.PrePairCallback = func(jid types.JID, _, _ string) bool { return hooks.PrePair(jid) }
	}
	if hooks.OnEvent != nil {
		cli.AddEventHandlerWithSuccessStatus(hooks.OnEvent)
	}
	return &waAdapter{cli: cli, lids: f.container.LIDMap}, nil
}

func (f *waFactory) DeleteDevice(ctx context.Context, device types.JID) error {
	if device.IsEmpty() {
		return nil
	}
	jid := device
	// A detached Device value: never touches the live client's store struct,
	// which whatsmeow itself may be deleting concurrently (LoggedOut).
	return f.container.DeleteDevice(ctx, &store.Device{ID: &jid})
}

func (f *waFactory) DeviceJIDs(ctx context.Context) ([]types.JID, error) {
	devices, err := f.container.GetAllDevices(ctx)
	if err != nil {
		return nil, err
	}
	out := make([]types.JID, 0, len(devices))
	for _, d := range devices {
		if d.ID != nil {
			out = append(out, *d.ID)
		}
	}
	return out, nil
}

// waAdapter adapts *whatsmeow.Client to waClient.
type waAdapter struct {
	cli  *whatsmeow.Client
	lids store.LIDStore // global LID<->phone map; usable even before the device is paired
}

func (a *waAdapter) Connect() error   { return a.cli.Connect() }
func (a *waAdapter) Disconnect()      { a.cli.Disconnect() }
func (a *waAdapter) ResetConnection() { a.cli.ResetConnection() }
func (a *waAdapter) IsLoggedIn() bool { return a.cli.IsLoggedIn() }

func (a *waAdapter) GetQRChannel(ctx context.Context) (<-chan whatsmeow.QRChannelItem, error) {
	return a.cli.GetQRChannel(ctx)
}

func (a *waAdapter) Logout(ctx context.Context) error { return a.cli.Logout(ctx) }

func (a *waAdapter) OwnJID() types.JID { return a.cli.Store.GetJID() }
func (a *waAdapter) OwnLID() types.JID { return a.cli.Store.GetLID() }

func (a *waAdapter) PushName() string {
	if a.cli.Store.PushName != "" {
		return a.cli.Store.PushName
	}
	return a.cli.Store.BusinessName
}

func (a *waAdapter) PNForLID(ctx context.Context, lid types.JID) types.JID {
	if lid.Server != types.HiddenUserServer {
		return types.EmptyJID
	}
	pn, err := a.lids.GetPNForLID(ctx, lid.ToNonAD())
	if err != nil {
		return types.EmptyJID
	}
	return pn.ToNonAD()
}

func (a *waAdapter) LIDForPN(ctx context.Context, pn types.JID) types.JID {
	if pn.Server != types.DefaultUserServer {
		return types.EmptyJID
	}
	lid, err := a.lids.GetLIDForPN(ctx, pn.ToNonAD())
	if err != nil {
		return types.EmptyJID
	}
	return lid.ToNonAD()
}

func (a *waAdapter) Contact(ctx context.Context, jid types.JID) types.ContactInfo {
	contacts := a.cli.Store.Contacts
	if contacts == nil {
		return types.ContactInfo{}
	}
	info, err := contacts.GetContact(ctx, jid.ToNonAD())
	if err != nil {
		return types.ContactInfo{}
	}
	return info
}

func (a *waAdapter) GenerateMessageID() string { return a.cli.GenerateMessageID() }

func (a *waAdapter) SendMessage(ctx context.Context, to types.JID, msg *waE2E.Message, id string) (whatsmeow.SendResponse, error) {
	return a.cli.SendMessage(ctx, to, msg, whatsmeow.SendRequestExtra{ID: id})
}

func (a *waAdapter) Upload(ctx context.Context, data []byte, mediaType whatsmeow.MediaType) (whatsmeow.UploadResponse, error) {
	return a.cli.Upload(ctx, data, mediaType)
}

func (a *waAdapter) DownloadToFile(ctx context.Context, msg *waE2E.Message, f *os.File) error {
	d := downloadablePart(msg)
	if d == nil {
		return whatsmeow.ErrNothingDownloadableFound
	}
	return a.cli.DownloadToFile(ctx, d, f)
}

// downloadablePart returns the media sub-message of msg, or nil.
func downloadablePart(msg *waE2E.Message) whatsmeow.DownloadableMessage {
	switch {
	case msg == nil:
		return nil
	case msg.GetImageMessage() != nil:
		return msg.GetImageMessage()
	case msg.GetVideoMessage() != nil:
		return msg.GetVideoMessage()
	case msg.GetPtvMessage() != nil:
		return msg.GetPtvMessage()
	case msg.GetInstantImageMessage() != nil:
		return msg.GetInstantImageMessage()
	case msg.GetInstantVideoMessage() != nil:
		return msg.GetInstantVideoMessage()
	case msg.GetAudioMessage() != nil:
		return msg.GetAudioMessage()
	case msg.GetDocumentMessage() != nil:
		return msg.GetDocumentMessage()
	case msg.GetStickerMessage() != nil:
		return msg.GetStickerMessage()
	}
	return nil
}
