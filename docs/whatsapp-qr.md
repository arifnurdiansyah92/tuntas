# WhatsApp lewat Scan QR

Inbox **WhatsApp (Scan QR)** menautkan nomor WhatsApp atau WhatsApp Business yang sudah ada ke Tuntas sebagai
*perangkat tertaut*, sama seperti WhatsApp Web. Agen membalas dari Tuntas, Tuntas AI ikut menjawab, dan WhatsApp di
HP tetap berjalan seperti biasa. Tidak perlu Meta Business, verifikasi, atau API resmi.

Koneksinya memakai [whatsmeow](https://github.com/tulir/whatsmeow), library WhatsApp multi-device yang **tidak
resmi** (dipakai juga oleh Sales Inbox Playfast). Karena itu inbox ini sengaja dibatasi menjadi inbox **khusus
membalas**.

## Aturan yang dikunci (mengurangi risiko nomor diblokir)

- **Hanya membalas.** Pesan hanya bisa dikirim ke chat yang pelanggannya menulis dalam **24 jam** terakhir, sama
  dengan jendela API resmi. Tuntas menolaknya di jalur kirim (`MessageWindowService`), dan gateway menolak sekali lagi
  untuk setiap pesan. Jadi automasi, macro, API, dan bug pun tidak bisa mengirim ke orang yang tidak menghubungi duluan.
- **Tanpa blast.** Campaign tidak bisa memakai inbox ini (ditolak di model `Campaign`), dan tidak ada template.
- **Hanya nomor inbox.** Saat pairing, HP yang memindai harus memakai nomor yang tercatat di inbox. Kalau nomornya
  lain (mis. WhatsApp pribadi agen), tautan langsung diputus (`phone_mismatch`).

Risikonya rendah, tapi **tidak nol**. WhatsApp tidak mengenal "jendela 24 jam" untuk klien tidak resmi. Yang dinilai
adalah pola: blast, banyak laporan spam atau blokir dari penerima, dan nomor yang masih sangat baru. Pakai nomor yang
sudah lama aktif, dan jangan pakai inbox ini untuk promosi.

## Yang tidak didukung

- Grup, status/story, saluran (newsletter), dan chat ke diri sendiri diabaikan.
- Riwayat chat lama tidak diimpor; yang masuk hanya pesan setelah nomor tertaut.
- Edit pesan, hapus pesan, reaksi, dan panggilan suara tidak diteruskan.
- Tombol dan list tidak tampil di perangkat tertaut, jadi pilihan dikirim sebagai daftar bernomor.
- Kontak yang nomornya disembunyikan WhatsApp muncul tanpa nomor telepon. Identitasnya berupa LID (`…@lid`), dan
  tetap bisa dibalas.

## Cara kerja

```
WhatsApp ⇄ wa-gateway (Go, whatsmeow, 1 sesi per inbox) ⇄ Tuntas (Rails)
```

- `services/wa-gateway`: layanan internal (tanpa port publik). Menyimpan sesi WhatsApp di database Postgres sendiri,
  `tuntas_whatsapp_web`, yang dibuat otomatis saat start. Database ini berisi **kredensial login WhatsApp**, jadi
  perlakukan backup-nya seperti secret.
- Rails memanggil gateway (`Whatsapp::WebGateway`, `Whatsapp::Providers::WhatsappWebService`). Gateway mengirim event ke
  `POST /webhooks/whatsapp_web/:session_id` dengan tanda tangan HMAC dan antrean yang tahan restart.
- Bentuk event sama dengan webhook WhatsApp biasa, jadi pesan masuk, kontak, percakapan, Tuntas AI, dan aturan 24 jam
  memakai jalur WhatsApp yang sudah ada. Kontraknya ada di `services/wa-gateway/testdata/contract/`.

## Mengaktifkan di server

1. Tambahkan ke `.env` (`/opt/tuntas/.env` di VPS):
   ```
   WHATSAPP_WEB_GATEWAY_SECRET=<openssl rand -hex 32>
   ```
   `WHATSAPP_WEB_GATEWAY_URL` hanya perlu diisi kalau gateway tidak berjalan sebagai service compose `wa-gateway`.
2. Deploy. `deployment/vps/deploy.sh` menjalankan `wa-gateway` otomatis selama secret di atas ada. Instalasi lain:
   `COMPOSE_PROFILES=whatsapp-web docker compose -f docker-compose.production.yaml up -d`.
3. Pilihan **WhatsApp (Scan QR)** muncul di *Settings → Inboxes → Add Inbox → WhatsApp* setelah Rails membaca secret
   itu.

## Menghubungkan nomor

1. Buat inbox: nama + nomor (format `+62…`).
2. Di langkah terakhir (atau tab **Koneksi WhatsApp** di pengaturan inbox), klik **Tampilkan kode QR**.
3. Di HP yang memakai nomor itu: WhatsApp → Menu/Setelan → **Perangkat tertaut** → **Tautkan perangkat**, lalu pindai.
   Kodenya berganti sendiri tiap ±20 detik dan berhenti setelah ±2–3 menit. Tampilkan kode baru kalau perlu.
4. Pasang Tuntas AI ke inbox ini (Tuntas AI → Inbox) kalau AI ikut menjawab.

Satu nomor bisa punya hingga 4 perangkat tertaut. Sales Inbox dan Tuntas boleh tertaut bersamaan (keduanya menerima chat
yang sama), tapi sepakati satu tempat membalas.

## Operasional

- **Terputus.** Penyebabnya bisa perangkat dikeluarkan dari HP, pembatasan sementara oleh WhatsApp, atau sesi diambil
  alih. Admin akan menerima email "Your Whatsapp connection has expired", banner muncul di pengaturan inbox, dan pesan
  keluar gagal dengan alasan yang jelas. Perbaikannya: tab **Koneksi WhatsApp** → pindai ulang.
- **Memutus.** Pakai tombol **Putuskan WhatsApp**. Menghapus inbox juga melepas tautan dan menghapus sesi di gateway.
- **Log**: `docker compose -f docker-compose.production.yaml -f compose.override.yaml logs -f wa-gateway`. Isi pesan
  tidak pernah ditulis ke log.
- **Hanya satu gateway** per database sesi. Dua instance akan saling menendang (`stream_replaced`).
- **Update whatsmeow** berkala (`go get go.mau.fi/whatsmeow@latest` di `services/wa-gateway`). Versi lama bisa ditolak
  WhatsApp (`client_outdated`).
