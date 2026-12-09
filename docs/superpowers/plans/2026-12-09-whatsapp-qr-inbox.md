# WhatsApp QR Inbox Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An admin connects a WhatsApp number to a Tuntas inbox by scanning a QR code; agents and Tuntas AI then answer that number's chats from Tuntas, reply-only (24-hour window), no broadcasts.

**Architecture:** A small Go service (`services/wa-gateway`, whatsmeow, multi-session, one session per inbox) runs next to Rails. Tuntas gets a third `Channel::Whatsapp` provider, `whatsapp_web`: Rails sends through the gateway's HTTP API, the gateway posts signed webhooks back in the same JSON shape Tuntas already parses for WhatsApp, so `Whatsapp::IncomingMessageService`, the 24-hour `MessageWindowService`, Tuntas AI and the inbox UI are reused as is.

**Tech Stack:** Go (latest `go.mau.fi/whatsmeow`, pgx stdlib, Postgres session store), Rails 7 (HTTParty, ActiveJob/Sidekiq), Vue 3 `<script setup>` + Tailwind, `qrcode` npm (already a dependency), Docker Compose on the VPS, GitHub Actions deploy.

**Spec:** the user's request (2026-12-09, in Indonesian): "Connect Inbox via QR code scan like Playfast's Sales Inbox (whatsmeow). Safe from bans because it is reactive (24h chat window). Any approach is fine as long as it pairs via QR code, all admins answer chats from Tuntas, and Tuntas AI also answers WhatsApp. Iterate and implement; commit and push when it is OK." Reference implementation of whatsmeow in production: `sda/sales-inbox/backend/wa.go` (Playfast repo, same workspace).

## Global Constraints

- Provider identifier `whatsapp_web`; user-visible name "WhatsApp (Scan QR)" (en and id).
- Reply-only: no templates, no campaigns, nothing sent to a chat without an inbound message in the last 24 h. Rails keeps its existing 24 h window; the gateway enforces it again on every send (24 h + 5 min grace) because it is the single choke point every WhatsApp send passes through.
- Pairing is accepted only from the phone whose number equals the inbox `phone_number`; any other number is unlinked immediately (`phone_mismatch`).
- Groups, status broadcasts, newsletters and self-chat are ignored. History sync is not imported. Edits, revokes, reactions and calls are ignored.
- One shared secret `WHATSAPP_WEB_GATEWAY_SECRET` (Rails and gateway). Gateway URL for Rails: `WHATSAPP_WEB_GATEWAY_URL`, default `http://wa-gateway:8090`. The provider is offered in the UI only when the secret is set.
- Gateway is internal only (no published port), single instance, state in its own Postgres database `tuntas_whatsapp_web` on the existing server, created by the gateway on start if missing.
- Every user-visible string in English and Indonesian (`en`/`id`); other locales untouched. "Tuntas" in UI copy goes through `replaceInstallationName`.
- No CGO in the gateway. Do not log message content.
- Commit messages: Conventional Commits, no reference to Claude.

## Review Focus

1. A customer known only by LID (`123…@lid`, no phone number) must still become a contact and be answerable — `ContactInbox` validation must accept `\d{1,20}@lid` (Task R1 test).
2. Scanning with the wrong phone (e.g. an agent's personal WhatsApp) must never leave that account linked (Task G1 test `TestPairSuccessWithOtherNumberIsRejected`).
3. Rails restarting during a deploy must not lose inbound messages — the gateway outbox retries 5xx/network errors in order per session (Task G2 test).
4. Messages sent by the business from the phone show up in Tuntas once, never duplicated by Tuntas' own sends (echo suppression, Task G2 test + Rails dedupe by `source_id`).
5. Old `/webhooks/whatsapp/:phone_number` endpoint has no signature check for non-Cloud providers — it must reject `whatsapp_web` channels so nobody can inject fake chats (Task R2 test).

---

## Contracts

### Gateway HTTP API (Rails → gateway)

Auth: `Authorization: Bearer <WHATSAPP_WEB_GATEWAY_SECRET>` on everything except `GET /healthz`; otherwise `401 {"error":"unauthorized"}`. Session ids match `^[A-Za-z0-9_-]{1,64}$` (Rails uses UUIDs) else `400 {"error":"invalid_session"}`. Errors are `{"error":"<code>","message":"<detail>"}`.

`SessionStatus` JSON (also the `data` of `session` webhooks):

```json
{ "id": "…", "status": "not_paired|pairing|connecting|connected|disconnected",
  "qr": "2@…" , "qr_expires_at": 1765260060000, "phone": "6285000000001", "push_name": "Toko", "error": "qr_timeout" }
```

`qr`/`qr_expires_at` (unix ms) only while `pairing` and a code is active, else `null`. `phone`/`push_name` only when paired. `error` ∈ `qr_timeout, phone_mismatch, logged_out, stream_replaced, temporary_ban, client_outdated, connect_failure, pairing_failed` or `null`; it describes the last terminal event and is cleared by the next `connect` or by reaching `connected`.

| Method & path | Behaviour |
|---|---|
| `GET /healthz` | `200 {"ok":true}` |
| `GET /sessions/{id}` | `200 SessionStatus`; unknown id → `{"id":…,"status":"not_paired", …nulls}` (no row created) |
| `POST /sessions/{id}/connect` body `{"expected_phone":"6285000000001"}` | Idempotent. Creates the session row, stores `expected_phone`. Paired → (re)connect. Not paired → start the QR loop unless running. Returns `200 SessionStatus` immediately. |
| `POST /sessions/{id}/logout` | Unlink from the phone (best effort), delete the device; → `200 SessionStatus` (`not_paired`, `error: null`). |
| `DELETE /sessions/{id}` | Logout + delete all rows of the session → `204`. |
| `POST /sessions/{id}/messages` | JSON `{"to","text","reply_to":{"id","from_me","text"}?}` or multipart `to`, `caption`?, `file`. → `200 {"id":"3EB0…","timestamp":1765260300000}`. Errors: `404 session_not_found`, `409 not_connected`, `422 invalid_recipient`, `422 outside_window`, `502 send_failed`. |
| `GET /sessions/{id}/media/{message_id}` | Bytes, `Content-Type` = stored mime, `Content-Disposition: attachment; filename="…"`. `404 media_not_found`, `409 not_connected`, `410 media_gone`, `502 download_failed`. |

`to`: `^\d{5,15}$` → `<digits>@s.whatsapp.net`; `^\d{1,20}@lid$` → LID JID; anything else → `invalid_recipient`.

### Webhooks (gateway → Rails)

`POST {WEBHOOK_URL}/{session_id}` where `WEBHOOK_URL` defaults to `http://rails:3000/webhooks/whatsapp_web`. Headers: `Content-Type: application/json`, `X-Tuntas-Timestamp: <unix seconds>`, `X-Tuntas-Signature: sha256=<hex HMAC-SHA256(secret, "<timestamp>.<raw body>")>`, `X-Forwarded-Proto: https` (so `FORCE_SSL` does not redirect the internal call). Test vector: secret `test-secret`, timestamp `1765260000`, body `{"event":"session"}` → `sha256=5297d079e42d769d3f8d4dcdf9c8d170c1237fd428d7e97e46338c5948493419`.

Body: `{"event":"message|status|session","session_id":"…","data":{…}}`. The exact shapes are the contract fixtures in `services/wa-gateway/testdata/contract/` — the gateway's golden tests must produce them byte-for-byte semantically (JSON equality) and the Rails specs feed them to the job:

- `message_text.json`, `message_image.json` (with `context.id` quote), `message_lid_only.json` — inbound; `data` has `contacts[0]` (`wa_id` = phone digits when known, `user_id` = `<lid>@lid` when known, `profile.name`) and `messages[0]` (`id`, `from`/`from_user_id` mirroring `wa_id`/`user_id`, `timestamp` as a string of unix seconds, `type`, the type object, optional `context.id`). Absent identifiers are omitted, never `null`/`""`.
- `message_echo_text.json` — a message the business sent from the phone or another linked device: `data.message_echoes[0]` with `from` = own phone, `to`/`to_user_id` = customer.
- `status_read.json` — `data.statuses[]`, one entry per message id, `status` ∈ `delivered|read`, `recipient_id` = phone digits or `<lid>@lid`.
- `session_connected.json`, `session_logged_out.json` — `data` is `SessionStatus`.

Media types inside `messages[0]`: `image|video|sticker {id, mime_type, caption?}`, `audio {id, mime_type, voice}`, `document {id, mime_type, filename, caption?}`, `location {latitude, longitude, name?, address?, url?}`, `contacts [{name:{formatted_name}, phones:[{phone}]}]` (message-level key), `unsupported` (no object). Media `id` = the WhatsApp message id, fetched later via `GET /sessions/{id}/media/{id}`.

Delivery: durable outbox, in order per session. 2xx → done; 404/410 → drop (inbox gone); other 4xx except 401/429 → drop + log; 401, 429 (Rack::Attack per-IP throttle), 5xx, network → retry with backoff `min(2^attempts s, 300 s)`; drop rows older than 48 h with an error log.

### Dashboard API (Vue → Rails)

`GET|POST|DELETE /api/v1/accounts/:account_id/inboxes/:inbox_id/whatsapp_web_session` → `200 SessionStatus` (show / connect with `expected_phone` = inbox phone digits / logout). Administrators only (`InboxPolicy#update?`). Non-`whatsapp_web` inbox → 404. Gateway unreachable → `503 {"error":"gateway_unavailable"}`.

---

## File Structure

| Path | Responsibility |
|---|---|
| `services/wa-gateway/` (`main.go`, `config.go`, `db.go`, `manager.go`, `events.go`, `outbox.go`, `send.go`, `media.go`, `api.go`, tests, `Dockerfile`) | Go gateway |
| `app/services/whatsapp/web_gateway.rb` | HTTP client + signature check for the gateway |
| `app/services/whatsapp/providers/whatsapp_web_service.rb` | `Channel::Whatsapp` provider for `whatsapp_web` |
| `app/services/whatsapp/web_session_status_service.rb` | Session webhook → reauthorization flags |
| `app/controllers/webhooks/whatsapp_web_controller.rb`, `app/jobs/webhooks/whatsapp_web_events_job.rb` | Inbound webhooks |
| `app/controllers/api/v1/accounts/inboxes/whatsapp_web_sessions_controller.rb` | Dashboard pairing API |
| `app/jobs/channels/whatsapp/web_session_teardown_job.rb` | Delete gateway session after inbox delete |
| `app/javascript/dashboard/routes/dashboard/settings/inbox/channels/WhatsappWeb.vue` | Create form |
| `app/javascript/dashboard/routes/dashboard/settings/inbox/components/WhatsappWebConnection.vue` | QR / status panel |
| `app/javascript/dashboard/api/inbox/whatsappWebSession.js` | API client |
| `docker-compose.production.yaml`, `deployment/vps/*`, `.github/workflows/deploy.yml`, `.dockerignore`, `.env.example` | Deploy |
| `docs/whatsapp-qr.md` | Operator doc (Indonesian) |

---

### Task G1: Gateway core — config, database, sessions, pairing, status API

**Files:** Create `services/wa-gateway/{go.mod,main.go,config.go,db.go,manager.go,api.go,api_test.go,manager_test.go}`.

**Interfaces — Produces:** HTTP endpoints `GET /healthz`, `GET /sessions/{id}`, `POST /sessions/{id}/connect`, `POST /sessions/{id}/logout`, `DELETE /sessions/{id}` per Contracts; `SessionStatus` struct with the JSON field names above.

Env: `PORT` (8090), `WHATSAPP_WEB_GATEWAY_SECRET` (required, exit 1 if empty), `DATABASE_URL` (required), `WEBHOOK_URL` (default `http://rails:3000/webhooks/whatsapp_web`), `DEVICE_NAME` (default `Tuntas`, shown under "Linked devices" on the phone).

Startup order (whatsmeow rules from Sales Inbox): ensure database exists (connect; on SQLSTATE `3D000` connect to `postgres` db on the same server and `CREATE DATABASE`), `sqlstore.NewWithDB(db, "postgres", log)` + `Upgrade`, app tables, set `store.DeviceProps.Os = DEVICE_NAME` and `PlatformType = DESKTOP` **before** any pairing, reconnect every session row with a stored JID, then serve. `GetQRChannel` before `Connect`.

App tables (prefix `gw_`): `gw_sessions(id text pk, jid text null, expected_phone text, last_error text, created_at, updated_at)`, `gw_chats(session_id, chat_jid, last_inbound_at, pk(session_id, chat_jid))`, `gw_media(session_id, message_id, raw bytea, mime_type, file_name, created_at, pk(session_id, message_id))`, `gw_outbox(id bigserial pk, session_id, payload bytea, attempts int, next_attempt_at, created_at)`. Hourly cleanup: `gw_media` > 7 days, `gw_chats` > 2 days.

QR loop: emits codes into the session (`qr`, `qr_expires_at` = now + item timeout); `timeout` → disconnect, `not_paired` + `qr_timeout`; `err-client-outdated` → `client_outdated`; other `err-*` → `pairing_failed`. Not restarted automatically.

Events: `PairSuccess` (number ≠ `expected_phone` → mark mismatch, log out right after `Connected`, delete device, `not_paired` + `phone_mismatch`; else persist JID), `Connected` → `connected`, `Disconnected` → `connecting` (whatsmeow reconnects; no webhook), `LoggedOut` → delete device, `not_paired` + `logged_out`, `StreamReplaced` → `disconnected` + `stream_replaced`, `TemporaryBan` → `disconnected` + `temporary_ban`, `ClientOutdated` → `disconnected` + `client_outdated`, `ConnectFailure` → `disconnected` + `connect_failure`. Every status transition except the transient `connecting` enqueues a `session` webhook (Task G2 outbox).

- [ ] **Step 1: Write failing tests** — `TestHealthzNeedsNoToken` (200), `TestRequiresBearerToken` (no/wrong token → 401 `unauthorized`), `TestInvalidSessionID` (`../x` → 400), `TestStatusOfUnknownSessionIsNotPaired` (status `not_paired`, all nullable fields `null` in JSON), `TestPairSuccessWithOtherNumberIsRejected` (expected `6285000000001`, pair `6289999999999@s.whatsapp.net` → logout called, device deleted, status `not_paired`, error `phone_mismatch`), `TestPairSuccessWithExpectedNumberIsKept` (JID persisted, error cleared). Use fakes behind small interfaces for the whatsmeow client and the store; DB-backed tests run only when `TEST_DATABASE_URL` is set.
- [ ] **Step 2:** `go test ./...` → FAIL (undefined).
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `go vet ./... && go test ./...` → PASS.

### Task G2: Gateway inbound — event mapping, outbox webhooks, media download

**Files:** Create `services/wa-gateway/{events.go,events_test.go,outbox.go,outbox_test.go,media.go}`.

**Interfaces — Consumes:** G1 manager/session. **Produces:** `GET /sessions/{id}/media/{message_id}`; webhook bodies per the contract fixtures.

Mapping rules: identity — chat on `s.whatsapp.net` → phone = chat user, LID from `SenderAlt` (inbound) / `RecipientAlt` (echo) or `Store.LIDs.GetLIDForPN`; chat on `lid` → LID = chat user, phone from `SenderAlt`/`RecipientAlt` or `Store.LIDs.GetPNForLID`. Contact name: contact store `FullName` → `PushName` → `BusinessName`, omitted when empty. Echo (`IsFromMe`) → `message_echoes`, skipped when the id is in the session's recently-sent set (10 min TTL). Inbound also upserts `gw_chats.last_inbound_at = now()` for both the phone JID and the LID JID when known, and stores media protos in `gw_media` (file name: document `FileName`, else `<message id>.<ext from mime>`). Receipts: only from the customer (`!IsFromMe`) in 1:1 chats; delivered → `delivered`, read/played → `read`; read-self/sender receipts ignored. Media download maps whatsmeow 403/404/410/no-URL errors to `410 media_gone`.

- [ ] **Step 1: Write failing tests** — golden: `TestIncomingTextMatchesContract`, `TestIncomingImageMatchesContract`, `TestIncomingLIDOnlyMatchesContract`, `TestEchoTextMatchesContract`, `TestReadReceiptMatchesContract`, `TestSessionStatusMatchesContract` (both session fixtures), each building the synthetic whatsmeow event (timestamps from the fixture) and asserting JSON equality with `testdata/contract/<name>.json`; `TestSkipsGroupBroadcastNewsletterAndSelfChat`; `TestSkipsReactionProtocolAndEdit`; `TestEchoOfOwnSendIsSuppressed`; `TestSignatureVector` (vector above); `TestDeliverySignsAndPostsToSessionURL` (httptest: path `/webhooks/whatsapp_web/<id>`, both headers, `X-Forwarded-Proto: https`); `TestDeliveryOutcome` (200→done, 404→drop, 410→drop, 422→drop, 401→retry, 500→retry, network error→retry); `TestBackoffCapsAtFiveMinutes`; `TestOutboxKeepsOrderAfterRetry` (DB-backed, `TEST_DATABASE_URL`).
- [ ] **Step 2:** run → FAIL. **Step 3:** implement. **Step 4:** `go vet ./... && go test ./...` → PASS.

### Task G3: Gateway sending, reactive guard, image

**Files:** Create `services/wa-gateway/{send.go,send_test.go,Dockerfile,.dockerignore}`.

**Interfaces — Produces:** `POST /sessions/{id}/messages` per Contracts.

Text with `reply_to` → `ExtendedTextMessage` with `ContextInfo{StanzaID, Participant = own JID if from_me else recipient, QuotedMessage{Conversation: text}}`; else `Conversation`. Media by mime: `image/jpeg|png|webp` → image, `video/mp4|video/3gpp` → video, `audio/ogg*` → voice note (`PTT`, mimetype `audio/ogg; codecs=opus`), other `audio/*` → audio, else document (`FileName`, `Title`); caption on image/video/document; upload with `client.Upload` (copy field set from Sales Inbox `SendMedia`). Max file 100 MB. Successful ids go into the recently-sent set. Dockerfile: `golang:<version go.mod needs>-alpine` build, `CGO_ENABLED=0`, runtime `alpine:3.21` non-root user, `EXPOSE 8090`.

- [ ] **Step 1: Write failing tests** — `TestParseRecipient` (`6281234567890` → phone JID; `123456789012345@lid` → LID; `+62812…`, `abc`, `""`, `1234` → `invalid_recipient`); `TestSendOutsideWindowIsRejected` (no inbound row → 422 `outside_window`, sender never called); `TestSendWithinWindowSends` (inbound 1 h ago → 200 `{id,timestamp}`); `TestWindowAcceptsAlternateIdentity` (inbound recorded on LID, send to phone of same person → allowed); `TestSendWhenDisconnected` (409 `not_connected`); `TestReplyToBuildsQuotedContext`; `TestMediaKindByMime` (table: jpeg→image, ogg→ptt audio, mpeg→audio, pdf→document, mp4→video).
- [ ] **Step 2:** FAIL. **Step 3:** implement. **Step 4:** `go vet ./... && go test ./... && docker build services/wa-gateway` → PASS / image built.

### Task R1: Rails provider, client, model

**Files:** Create `app/services/whatsapp/web_gateway.rb`, `app/services/whatsapp/providers/whatsapp_web_service.rb`, `app/jobs/channels/whatsapp/web_session_teardown_job.rb`; modify `app/models/channel/whatsapp.rb`, `lib/regex_helper.rb`, `app/models/campaign.rb`, `config/locales/{en,id}.yml`; tests `spec/services/whatsapp/providers/whatsapp_web_service_spec.rb`, `spec/models/channel/whatsapp_spec.rb` (extend), `spec/models/contact_inbox_spec.rb` (extend), `spec/models/campaign_spec.rb` (extend).

**Interfaces — Produces:**
- `Whatsapp::WebGateway` — `.configured? -> Boolean`, `.base_url`, `.auth_headers -> Hash`, `.media_url(session_id, media_id) -> String` (media id URL-encoded), `.valid_signature?(timestamp:, body:, signature:) -> Boolean` (±300 s), `#initialize(session_id)`, `#status`, `#connect(expected_phone:)`, `#logout`, `#destroy` (each `-> Hash` SessionStatus, `destroy -> nil`), `#send_text(to:, text:, reply_to: nil) -> String id`, `#send_file(to:, io:, filename:, content_type:, caption: nil) -> String id`; raises `Whatsapp::WebGateway::Error` with `#code` (gateway `error` value, or `gateway_unavailable` on connection/timeouts).
- `Channel::Whatsapp#whatsapp_web? -> Boolean`; `provider_config['session_id']` (UUID, server-generated on create, immutable after).
- `RegexHelper::WHATSAPP_LID_PATTERN = '\d{1,20}@lid'`, included in `WHATSAPP_CHANNEL_REGEX`.

Provider: `send_message(recipient, message)` sends text (`outgoing_content`, with `reply_to` from `content_attributes['in_reply_to_external_id']` and the quoted message), each attachment as its own WhatsApp message (caption = text on the first), `input_select` as text with numbered options; returns the first id; on `WebGateway::Error` marks the message `failed` with `I18n.t("errors.whatsapp_web.#{code}")`. `send_template` marks failed with `errors.whatsapp_web.templates_unsupported`. `sync_templates` stores `[]`. `validate_provider_config?` → `WebGateway.configured?`. `media_url`/`api_headers` delegate to `WebGateway`.

- [ ] **Step 1: Write failing specs** — provider: text → POST JSON to `/sessions/<uuid>/messages` with bearer, returns id; image attachment → multipart with caption; gateway `422 outside_window` → message failed with the en text; template → failed `templates_unsupported`. Model: create with `provider: 'whatsapp_web'` generates a UUID `session_id` ignoring a client value; update cannot change it; invalid when secret unset; destroy enqueues `WebSessionTeardownJob` with the session id. ContactInbox: `987654321098765@lid` valid for a WhatsApp inbox. Campaign: whatsapp_web inbox → invalid.
- [ ] **Step 2:** rig rspec those files → FAIL. **Step 3:** implement. **Step 4:** → PASS.

### Task R2: Rails inbound webhooks

**Files:** Create `app/controllers/webhooks/whatsapp_web_controller.rb`, `app/jobs/webhooks/whatsapp_web_events_job.rb`, `app/services/whatsapp/web_session_status_service.rb`; modify `config/routes.rb` (`post 'webhooks/whatsapp_web/:session_id'`), `app/controllers/webhooks/whatsapp_controller.rb` (reject `whatsapp_web` channels with 401), `app/models/concerns/reauthorizable.rb` only if needed; specs under `spec/controllers/webhooks/`, `spec/jobs/webhooks/`, `spec/services/whatsapp/`.

**Interfaces — Consumes:** R1 `WebGateway.valid_signature?`, contract fixtures. **Produces:** `Webhooks::WhatsappWebEventsJob.perform_later(channel_id, payload_hash)`.

Job: `message` → per-(inbox, sender) mutex `Redis::Alfred::WHATSAPP_MESSAGE_MUTEX` (sender = first of `from_user_id`, `from`, `to_user_id`, `to`), then `Whatsapp::IncomingMessageService.new(inbox:, params: data, outgoing_echo: data[:message_echoes].present?)`; `status` → the same service once per status as `{statuses: [s]}`; `session` → `WebSessionStatusService` (`connected` → `reauthorized!`; error ∈ `logged_out stream_replaced temporary_ban client_outdated connect_failure` → `prompt_reauthorization!`). Skips inactive accounts.

- [ ] **Step 1: Write failing specs** — controller: valid signature → 200 + job enqueued; bad/missing/stale signature → 401; unknown session → 404. Job with fixtures: `message_text` → contact `+6281234567890` with both source ids, incoming message text; `message_image` → attachment downloaded from the gateway media URL (stub) and `in_reply_to` resolved; `message_lid_only` → contact without phone, source id `987654321098765@lid`; `message_echo_text` → outgoing `external_echo` message; same text payload twice → one message; `status_read` → message status `read`; `session_logged_out` → `reauthorization_required?` true + mail enqueued; `session_connected` → cleared; with a Tuntas AI assistant attached to the inbox, `message_text` leaves the conversation `pending` and enqueues `Captain::Conversation::ResponseBuilderJob` (the user's "Tuntas AI answers WhatsApp" requirement). Old controller: payload for a `whatsapp_web` phone number → 401, no job.
- [ ] **Step 2:** FAIL. **Step 3:** implement. **Step 4:** PASS.

### Task R3: Rails dashboard pairing API and config

**Files:** Create `app/controllers/api/v1/accounts/inboxes/whatsapp_web_sessions_controller.rb`; modify `config/routes.rb` (inside `resources :inboxes, only: [] do … resource :whatsapp_web_session, only: [:show, :create, :destroy], module: :inboxes`), `app/views/api/v1/models/_inbox.json.jbuilder` (`reauthorization_required` also for `whatsapp_web`), `app/views/layouts/vueapp.html.erb` (`whatsappWebEnabled: <%= Whatsapp::WebGateway.configured? %>`), `.env.example`; spec `spec/controllers/api/v1/accounts/inboxes/whatsapp_web_sessions_controller_spec.rb`.

- [ ] **Step 1: Write failing specs** — admin GET → gateway status JSON; POST → gateway `connect` called with `expected_phone` = inbox digits; DELETE → logout; agent → 401; non-whatsapp_web inbox → 404; gateway down → 503 `gateway_unavailable`.
- [ ] **Step 2:** FAIL. **Step 3:** implement. **Step 4:** PASS, plus `rails zeitwerk:check` and rubocop on changed files.

### Task F1: Dashboard — create flow

**Files:** Modify `app/javascript/dashboard/composables/useInbox.js` (+ spec: `isAWhatsAppWebChannel`), `…/settings/inbox/channels/Whatsapp.vue` (third provider card when `window.tuntasConfig.whatsappWebEnabled`), create `…/settings/inbox/channels/WhatsappWeb.vue` (name + E.164 phone + amber rules notice; `inboxes/createChannel` with `{type:'whatsapp', phone_number, provider:'whatsapp_web', provider_config:{}}`, then `settings_inboxes_add_agents`), create `app/javascript/dashboard/api/inbox/whatsappWebSession.js` (`get(inboxId)`, `connect(inboxId)`, `disconnect(inboxId)`), i18n `inboxMgmt.json` en/id.

### Task F2: Dashboard — QR / connection panel

**Files:** Create `…/settings/inbox/components/WhatsappWebConnection.vue` (+ vitest spec); modify `FinishSetup.vue` (whatsapp_web → panel instead of the wa.me QR, finish message), `Settings.vue` (tab `whatsapp-connection` for whatsapp_web, provider name, banner when `reauthorization_required`), i18n.

Panel behaviour: polls `GET` every 2 s while `pairing`/`connecting`, every 15 s otherwise, stops on unmount; renders `qr` with `QRCode.toDataURL`; buttons Show QR (`connect`), Show a new QR (after `qr_timeout`/errors), Reconnect (`disconnected`), Unlink (confirm dialog → `DELETE`); one message per `error` code; three numbered scan steps naming the inbox number. Spec: pairing status renders an `<img>` from the QR; connected shows the phone; clicking Show QR calls `connect`; `phone_mismatch` shows its message.

### Task F3: Dashboard — conversation and settings edges

**Files:** `MessagesView.vue` (whatsapp_web banner text `CONVERSATION.WHATSAPP_WEB_CAN_REPLY`, no policy link), `ReplyBox.vue` (placeholder `MESSAGING_RESTRICTED_WHATSAPP_WEB`; include whatsapp_web in the send-text-and-attachments-separately list; OGG voice recording), `CustomerSatisfactionPage.vue` (no WhatsApp template section for whatsapp_web), campaign inbox picker (exclude whatsapp_web), `conversation.json` en/id; update affected specs.

### Task D1: Deploy and docs

**Files:** `docker-compose.production.yaml` (`wa-gateway` service, profile `whatsapp-web`, build `services/wa-gateway`, env `WHATSAPP_WEB_GATEWAY_SECRET`, `DATABASE_URL=postgres://postgres:${POSTGRES_PASSWORD}@postgres:5432/tuntas_whatsapp_web?sslmode=disable`, depends on postgres healthy, healthcheck `wget -qO- http://127.0.0.1:8090/healthz`, restart always), `deployment/vps/compose.override.yaml` (image `${WA_GATEWAY_IMAGE:-ghcr.io/arifnurdiansyah92/tuntas-wa-gateway:latest}`), `deployment/vps/deploy.sh` (2nd arg gateway image; when `.env` has `WHATSAPP_WEB_GATEWAY_SECRET`, pull/up `wa-gateway` by name; record `.deployed-gateway-image`), `.github/workflows/deploy.yml` (build + push gateway image `${IMAGE}-wa-gateway:<sha>`, pass to `deploy.sh`), `.dockerignore` (`services/`), `deployment/vps/README.md`, `docs/whatsapp-qr.md`.

- [ ] Verify: `docker compose -f docker-compose.production.yaml -f deployment/vps/compose.override.yaml config` renders; gateway image builds.

### Task V1: Verification and release

- [ ] Go: `go vet ./... && go test ./...` (with `TEST_DATABASE_URL`).
- [ ] Rails: rig `rspec` for every new/changed spec, then `prspec` full suite; `zeitwerk:check`; rubocop.
- [ ] JS: rig `pnpm eslint` + `vitest run` on changed files.
- [ ] Smoke: gateway locally against WhatsApp → `POST connect` returns a real QR within 5 s.
- [ ] Release: `WHATSAPP_WEB_GATEWAY_SECRET` in `/opt/tuntas/.env`, merge to `tuntas`, push, watch Deploy, prod smoke (session status reaches `pairing` with a QR, then delete the test session). The first real scan is the user's.
