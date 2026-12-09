package main

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/stdlib"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/store/sqlstore"
	"go.mau.fi/whatsmeow/types"
	"google.golang.org/protobuf/proto"
)

// TestFactoryReportsHandlerFailureToWhatsmeow drives a real whatsmeow client
// built by the factory: a handler that returns false must surface as a failed
// handler in whatsmeow's message path (which then withholds the receipt so the
// message is redelivered), and the decrypted-event buffer that makes the
// redelivery decryptable must be on.
func TestFactoryReportsHandlerFailureToWhatsmeow(t *testing.T) {
	cfg, err := pgx.ParseConfig("postgres://nobody@127.0.0.1:1/none?sslmode=disable")
	if err != nil {
		t.Fatal(err)
	}
	db := stdlib.OpenDB(*cfg) // never connected: nothing below touches the database
	defer func() { _ = db.Close() }()
	f := &waFactory{container: sqlstore.NewWithDB(db, "postgres", nil)}

	ok := true
	var seen int
	cli, err := f.NewClient(context.Background(), "s1", types.EmptyJID, clientHooks{
		OnEvent: func(any) bool { seen++; return ok },
	})
	if err != nil {
		t.Fatal(err)
	}
	wa := cli.(*waAdapter).cli
	if !wa.EnableDecryptedEventBuffer || !wa.ManualHistorySyncDownload {
		t.Fatalf("EnableDecryptedEventBuffer=%v ManualHistorySyncDownload=%v", wa.EnableDecryptedEventBuffer, wa.ManualHistorySyncDownload)
	}
	info := &types.MessageInfo{
		MessageSource: types.MessageSource{Chat: pnJID(customerPhone), Sender: pnJID(customerPhone)},
		ID:            "M1", Timestamp: time.Unix(1765260000, 0),
	}
	msg := &waE2E.Message{Conversation: proto.String("halo")}

	ok = false
	//lint:ignore SA1019 the internals hook is the only way to run whatsmeow's message path without a server
	if failed := wa.DangerousInternals().HandleDecryptedMessage(context.Background(), info, msg, 0); !failed {
		t.Fatal("whatsmeow did not see the handler failure")
	}
	ok = true
	//lint:ignore SA1019 see above
	if failed := wa.DangerousInternals().HandleDecryptedMessage(context.Background(), info, msg, 0); failed {
		t.Fatal("whatsmeow saw a failure from a successful handler")
	}
	if seen != 2 {
		t.Fatalf("handler called %d times, want 2", seen)
	}
}
