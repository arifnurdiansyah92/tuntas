# Inbox Instagram

DM Instagram masuk ke Tuntas lewat API resmi Meta. Satu instalasi Tuntas memakai **satu app Meta** untuk semua akun.

Sejak akhir 2026, app Meta baru hanya mendapat **Unified login** (Facebook Login for Business). App lama masih bisa
memakai **Instagram login**. Yang menentukan di Tuntas adalah **Instagram Configuration ID**: terisi berarti Unified
login, kosong berarti Instagram login.

## Menyiapkan app Meta (Unified login)

1. Buat app di https://developers.facebook.com/apps, lalu tambahkan produk Instagram.
2. **Instagram > API setup > Configure your app**: buat konfigurasi dengan token **System-user access token** (masa
   berlaku **Never**), aset **Instagram account**, izin `instagram_basic` dan `instagram_manage_messages`.
   Redirect URL: `<FRONTEND_URL>/instagram/callback`.
3. **Configure webhooks**: Callback URL `<FRONTEND_URL>/webhooks/instagram`, Verify token sama dengan
   *Instagram Verify Token* di Super Admin. Subscribe `messages`, `message_reactions`, `messaging_seen`.
4. **App settings > Basic**: isi URL halaman legal bawaan Tuntas, yaitu `<FRONTEND_URL>/privacy-policy`,
   `<FRONTEND_URL>/terms-of-service`, dan `<FRONTEND_URL>/data-deletion`. Nama operator dan email kontaknya diatur di
   Super Admin > Custom Branding (`Legal Entity Name`, `Legal Contact Email`).
5. Tambahkan akun Instagram sebagai **Instagram Tester** (App roles), terima undangannya, lalu ubah app ke **Live**.

App yang hanya melayani akun milik sendiri tidak perlu App Review. Akun milik klien lain butuh Advanced Access (App
Review dan verifikasi bisnis).

## Mengisi Tuntas

Super Admin > Settings > Instagram:

| Kolom | Unified login | Instagram login (app lama) |
|---|---|---|
| App ID, App Secret | dari App settings > **Basic** | dari halaman **Instagram** |
| Configuration ID | ID konfigurasi dari langkah 2 | kosong |

Setelah itu: Settings > Inboxes > Add Inbox > Instagram. Mengganti app atau Configuration ID membuat inbox lama harus
dihubungkan ulang.

## Link di balasan

Link (`https://…`) di balasan agen maupun Tuntas AI dikirim sebagai **tombol** resmi Instagram, maksimal tiga per pesan.
Link yang berdiri di baris sendiri atau di akhir pesan hilang dari teks karena sudah menjadi tombol; di Tuntas pesannya
tetap tampil seperti ditulis. Kalau Meta menolak tombolnya, link dikirim sebagai teks biasa. Tombol tidak tampil di
Instagram versi web. Teks yang lebih panjang dari batas Instagram dipecah menjadi beberapa pesan; kalau pecahan kedua
gagal lalu dikirim ulang dari Tuntas, pecahan pertama ikut terkirim lagi.

## Tuntas AI di Instagram

Asisten yang sama bisa dipakai di beberapa inbox. Perilaku khusus per kanal diatur lewat console, di `config` asisten,
dan hanya dibaca pipeline V1:

```ruby
assistant.config['channel_instructions'] = { 'Channel::Instagram' => 'Maksimal satu link per pesan. …' }
assistant.config['channel_excluded_tools'] = { 'Channel::Instagram' => ['custom_info_pelanggan'] }
assistant.save!
```

Pelanggan Instagram tidak teridentifikasi, jadi tool yang butuh identitas sebaiknya dikecualikan. Balasan yang diketik di
aplikasi Instagram, juga balasan otomatis Meta atau alat lain, dianggap balasan manusia: AI berhenti sampai percakapan
diselesaikan. Matikan balasan otomatis lain di akun itu.

## Pindah domain

Ganti `FRONTEND_URL`, lalu perbarui Redirect URL, Callback URL webhook, App domains, dan URL halaman legal di Meta.
Token yang sudah tersimpan tetap berlaku.

## Kalau DM tidak masuk

- App belum **Live**, atau field `messages` belum di-subscribe.
- Log `Instagram webhook subscription failed`: langganan akun ditolak Meta; alasannya ada di baris itu.
- Webhook dijawab 401: App Secret di Tuntas bukan milik app yang mengirim webhook.
- Kontak bernama `Unknown (IG: …)`: Meta menolak memberi profil pengirim. Pesannya tetap masuk; alasannya ada di log
  `InstagramUserFetchError`.
- Balasan gagal dengan kode 10: pelanggan terakhir menulis lebih dari 24 jam lalu.
- Log `Instagram refused link buttons`: Meta menolak tombol link; alasannya ada di baris itu.
