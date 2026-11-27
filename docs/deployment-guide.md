# Panduan Deploy Tuntas

Panduan ini mencakup **deploy dengan Docker Compose** (jalur yang direkomendasikan, untuk
staging maupun production), konfigurasi fitur premium dan Captain AI, uji asap setelah deploy,
serta catatan pengerasan production. Tuntas adalah monolit Rails 7 + SPA Vue 3 dengan
PostgreSQL (pgvector), Redis, Sidekiq, dan ActionCable.

## 1. Prasyarat

| Komponen | Versi / Image | Catatan |
|---|---|---|
| Docker + Docker Compose | terbaru | Jalur deploy yang direkomendasikan |
| PostgreSQL | `pgvector/pgvector:pg16` | Ekstensi **vector** wajib (embedding Captain) |
| Redis | `redis:alpine` | Cache, Sidekiq, ActionCable, lock Captain |
| Node | 24.x | Hanya untuk build di luar Docker — `docker/Dockerfile` sudah memakai `node:24-alpine` |
| Ruby | 3.4.4 | Hanya untuk deploy non-Docker (lihat bagian 7) |

Jam host harus tersinkron (NTP). Lompatan jam membuat timeout Redis/Sidekiq dan bisa
menggagalkan build gem native.

## 2. Deploy dengan Docker Compose

Semua langkah dijalankan dari root repo pada host deploy.

### 2.1 Siapkan environment

```bash
cp .env.example .env
```

Minimal yang harus diisi di `.env`:

- `SECRET_KEY_BASE` — hex acak panjang (`openssl rand -hex 64`), alfanumerik saja.
- `FRONTEND_URL` — URL publik instance (mis. `https://cs.perusahaan.co.id`).
- `POSTGRES_PASSWORD` — cukup diisi di `.env`; service `postgres` di
  `docker-compose.production.yaml` membaca variabel yang sama (compose menolak jalan bila kosong).
- `REDIS_PASSWORD` — dipakai service redis (`--requirepass`) sekaligus dibaca aplikasi;
  biarkan `REDIS_URL=redis://redis:6379` apa adanya.
- `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY`,
  `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` — **sangat disarankan**: token channel
  (WhatsApp, Instagram, email, dll.) disimpan terenkripsi dan MFA/2FA hanya aktif bila ketiganya
  diisi. Buat sekali (`docker compose -f docker-compose.production.yaml run --rm rails bundle exec
  rails db:encryption:init`) dan jangan pernah diganti setelah ada data.
- Opsional SMTP (`MAILER_SENDER_EMAIL`, `SMTP_*`) agar email undangan/reset/notifikasi SLA terkirim.
- `FORCE_SSL=true` bila TLS diterminasi di reverse proxy dan semua akses lewat HTTPS.

Telemetry ke hub upstream **mati secara default** — hanya aktif jika `ENABLE_HUB_TELEMETRY=true`.

### 2.2 Build image dan siapkan database

```bash
docker compose -f docker-compose.production.yaml build          # ±20 menit pertama kali (gem native + aset frontend)
docker compose -f docker-compose.production.yaml up -d postgres redis
docker compose -f docker-compose.production.yaml run --rm rails bundle exec rails db:tuntas_prepare
```

`db:tuntas_prepare` membuat database, memuat skema (termasuk ekstensi pgvector),
menjalankan migrasi, dan menanam data minimal. Untuk deploy ULANG (upgrade), cukup:

```bash
docker compose -f docker-compose.production.yaml build
docker compose -f docker-compose.production.yaml run --rm rails bundle exec rails db:migrate
docker compose -f docker-compose.production.yaml up -d rails sidekiq
```

### 2.3 Jalankan aplikasi

```bash
docker compose -f docker-compose.production.yaml up -d rails sidekiq
```

- `rails` melayani web + API + ActionCable di `127.0.0.1:3000`; healthcheck compose memakai
  `GET /health`. Pasang reverse proxy HTTPS (nginx/caddy) di depannya; WebSocket `/cable`
  ikut di-proxy (contoh konfigurasi: `deployment/nginx_tuntas.conf`).
- `sidekiq` memproses semua queue di `config/sidekiq.yml` **dan otomatis mendaftarkan cron**
  dari `config/schedule.yml` saat boot (antara lain evaluasi SLA dan auto-resolve Captain tiap
  5 menit, re-sync dokumen tiap 6 jam, reset kuota Captain tiap tanggal 1). Tidak perlu crontab OS.
- `GET /api` menampilkan versi serta status koneksi Postgres dan Redis.

### 2.4 Bootstrap akun pertama

1. Buka `FRONTEND_URL` → wizard onboarding membuat akun + user pertama
   (user pertama otomatis menjadi super admin instalasi).
2. Panel super admin ada di `FRONTEND_URL/super_admin`.

## 3. Edisi, fitur premium, dan feature flag

Tuntas selalu berjalan sebagai **edisi enterprise**: SLA, audit log, SAML SSO, custom role, dan
Captain AI adalah bagian dari kode Tuntas — tanpa lisensi, tanpa batas jumlah agent. Set
`DISABLE_ENTERPRISE=true` hanya bila ingin menjalankan edisi community (fitur premium mati).

Fitur diaktifkan **per akun** di super admin → **Accounts** → pilih akun → **Edit** → bagian
*Features* (centang/hapus centang, lalu simpan). Fitur premium default-nya mati untuk akun baru:

| Flag | Fungsi |
|---|---|
| `sla` | Kebijakan SLA, aksi automation *Add SLA*, badge SLA, notifikasi & email SLA terlewat, laporan SLA |
| `audit_logs` | Log audit akun (Settings → Audit Logs) |
| `custom_roles` | Role kustom untuk agent (izin percakapan, kontak, laporan, help center) |
| `saml` | SAML SSO per akun (Settings → Security); user SAML tidak bisa login/reset dengan password |
| `captain_integration` | Captain AI di akun (assistant, copilot, FAQ, dokumen) |
| `captain_integration_v2` | Runtime V2: agent runner multi-skenario, sitasi, analitik outcome |
| `custom_tools` | Custom HTTP tools untuk assistant |
| `captain_document_auto_sync` | Re-sync otomatis dokumen Captain (lihat 4.4) |
| `whatsapp_campaign` | Campaign WhatsApp beserta analitik pengirimannya |

Pada form yang sama tersedia **Limits** (batas agent dan kuota Captain per akun) serta
**Captain models** (override model per fitur AI).

Belum tersedia di Tuntas (flag-nya disembunyikan dari super admin): voice/calls, companies (CRM),
agent capacity policies / balanced assignment, CSAT review notes, required conversation attributes,
dan semantic search help center.

## 4. Konfigurasi Captain AI

Captain butuh **API key** di level instalasi dan flag `captain_integration` per akun. Captain
**opt-in per akun** karena isi percakapan dikirim ke penyedia LLM yang dikonfigurasi.

### 4.1 Kredensial dan endpoint (super admin → Settings → Captain)

| Nama | Wajib? | Fungsi |
|---|---|---|
| `CAPTAIN_OPEN_AI_API_KEY` | **Wajib** | Semua fitur LLM: balasan assistant, embedding FAQ, copilot, transkripsi |
| `CAPTAIN_OPEN_AI_ENDPOINT` | Opsional | Endpoint OpenAI-compatible (proxy/gateway/self-hosted). Isi **root server** (mis. `https://llm.perusahaan.co.id`); path `/v1` ditambahkan otomatis (endpoint yang sudah berakhiran `/v1` juga diterima) |
| `CAPTAIN_OPEN_AI_MODEL` | Opsional | Model default instalasi (dipakai antara lain oleh evaluator auto-resolve) |
| `CAPTAIN_EMBEDDING_MODEL` | Opsional | Model embedding (default `text-embedding-3-small`, dimensi 1536) |
| `CAPTAIN_FIRECRAWL_API_KEY` | Opsional | Crawl website multi-halaman via Firecrawl (tanpa ini, crawl satu halaman tetap jalan) |

Perubahan di halaman ini **langsung berlaku** di web dan worker — tidak perlu restart.

Untuk data yang tidak boleh keluar negeri, arahkan `CAPTAIN_OPEN_AI_ENDPOINT` ke gateway
OpenAI-compatible di dalam negeri/on-premise. Gateway harus melayani nama model yang dipakai
Captain (mis. `gpt-4.1`, `gpt-4.1-mini`, `text-embedding-3-small`; lihat `config/llm.yml`) —
gateway seperti LiteLLM dapat memetakan nama tersebut ke model lokal.

### 4.2 Setup fungsional di dashboard

1. Buat **Assistant** (menu Captain) → hubungkan ke **Inbox**.
2. Isi pengetahuan: FAQ, crawl dokumen/website, atau upload PDF. FAQ di-embed otomatis di
   background setiap dibuat/diubah.
3. Percakapan baru pada inbox tersebut berstatus **pending** — Captain membalas otomatis.
   Begitu agent membalas, percakapan otomatis berstatus **open** (Captain berhenti), dan
   handoff dari Captain juga memindahkan percakapan ke agent.

### 4.3 Kuota

Kuota per akun diatur di super admin → Accounts → Edit → **Limits**:
`captain_responses` (balasan/tugas Captain per bulan) dan `captain_documents` (jumlah dokumen).
Kosong = tanpa batas. Setiap balasan assistant, pesan copilot, tugas editor (ringkasan, saran
label, terjemahan, dll.), dan transkripsi pesan suara memakai satu kredit; pemakaian kembali ke
0 setiap tanggal 1. Saat kredit habis, Captain otomatis melakukan handoff ke agent.

### 4.4 Fitur Captain lain

- **Transkripsi pesan suara** — aktifkan *Audio transcription* di Settings akun. Pesan suara
  pelanggan ditranskrip di background (maks. 25 MB) dan dibaca Captain saat menjawab.
- **Terjemahan artikel help center** — tombol *Translate* di daftar artikel (butuh flag
  `captain_tasks`, aktif default).
- **Re-sync dokumen otomatis** — set installation config `CAPTAIN_DOCUMENT_AUTO_SYNC_INTERVALS`
  (super admin → Installation Configs) menjadi JSON jam per plan; instalasi self-hosted memakai
  entri `enterprise`, mis. `{"enterprise": 168}` untuk re-sync mingguan. Lalu aktifkan flag
  `captain_document_auto_sync` di akun.

## 5. Uji asap setelah deploy

Urutan uji cepat (±15 menit):

1. **Boot**: `curl -s FRONTEND_URL/api` → `queue_services` dan `data_services` bernilai `ok`;
   `docker compose ... ps` menunjukkan `rails` *healthy*.
2. **Login**: halaman login terbuka, login sebagai super admin berhasil.
3. **Realtime**: buka dua browser, kirim pesan — percakapan muncul tanpa refresh (ActionCable OK).
4. **Widget/API**: pasang snippet widget di halaman uji (atau buat inbox API); kirim pesan
   sebagai pelanggan, balas sebagai agent.
5. **Captain end-to-end**: aktifkan `captain_integration`, isi API key, buat assistant + FAQ,
   hubungkan ke inbox → kirim pesan pelanggan → balasan otomatis muncul (percakapan *pending*).
6. **Handoff**: balas sebagai agent → status percakapan menjadi *open*.
7. **Cron**: super admin → Sidekiq → Cron; pastikan entri `trigger_scheduled_items_job` dan
   `captain_*` terdaftar.
8. **Email** (bila SMTP diisi): undang agent baru → email diterima.

## 6. Catatan pengerasan production

- **Backup**: volume `postgres_data` dan `storage_data` (lampiran ActiveStorage) wajib
  masuk jadwal backup. Untuk skala, arahkan ActiveStorage ke S3-compatible storage
  (`ACTIVE_STORAGE_SERVICE`).
- **Skala**: `rails` dan `sidekiq` bisa direplikasi horizontal; keduanya stateless
  (state di Postgres/Redis).
- **Keamanan**: port 3000/5432/6379 di `docker-compose.production.yaml` hanya di-bind ke
  `127.0.0.1`; aktifkan HTTPS di reverse proxy; isi kunci enkripsi Active Record (2.1).
- **Observabilitas**: log ke stdout (`docker compose logs`); exception tracker (Sentry DSN)
  via env bila tersedia; audit log per akun untuk perubahan admin, login, dan penghapusan.

## 7. Deploy di VM Linux tanpa Docker (cwctl)

`deployment/setup_20.04.sh` (Ubuntu 20.04/22.04/24.04, dijalankan sebagai root) memasang Tuntas
dari repo `https://github.com/arifnurdiansyah92/tuntas` branch `tuntas`, beserta systemd
service dan perintah `cwctl` (`cwctl --upgrade`, `cwctl --ssl`, `cwctl --logs web`, ...).
Repo/branch bisa diganti via `TUNTAS_REPO_URL`, `TUNTAS_BRANCH`, dan `TUNTAS_RAW_URL`
(mis. untuk mirror internal). Event pemakaian ke hub hanya dikirim bila `ENABLE_HUB_TELEMETRY=true`.

## 8. Verifikasi rilis

CI GitHub Actions hanya berjalan manual (`gh workflow run CI --ref tuntas`). Verifikasi rutin
dilakukan lokal dengan rig Docker — lihat `docs/local-rig.md`:

1. `docker/rig/rig.sh ci` — eslint, vitest, `zeitwerk:check`, rubocop, dan suite RSpec penuh.
2. Build image Docker sukses (`docker compose -f docker-compose.production.yaml build`).
3. Uji asap bagian 5 pada image tersebut.
