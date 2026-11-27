# Rig Verifikasi Lokal

Workflow GitHub Actions (`.github/workflows/ci.yml`) **hanya berjalan manual** agar push
tidak menghabiskan kuota menit Actions. Verifikasi harian dilakukan lokal dengan rig Docker
di `docker/rig/` — isinya sama dengan job CI: eslint, vitest, `zeitwerk:check`, rubocop,
dan seluruh suite RSpec (dipecah paralel ke beberapa database).

## Prasyarat

- Docker (Docker Desktop di Windows/macOS). Ruby/Node **tidak** perlu terpasang di host.
- Di Windows: jalankan rig dari WSL2 dan simpan salinan kerja di filesystem WSL
  (mis. `~/tuntas`), bukan di `/mnt/c/...` atau folder OneDrive — bind mount dari NTFS
  sangat lambat, dan `node_modules`/hasil build tidak boleh ikut tersinkron ke OneDrive.

## Perintah

```bash
docker/rig/rig.sh setup          # build image, bundle install, pnpm install, buat 6 DB test, build aset vite test
docker/rig/rig.sh rspec spec/models/account_spec.rb   # rspec satu proses (argumen diteruskan)
docker/rig/rig.sh prspec 6       # suite penuh, 6 shard paralel; ringkasan + daftar kegagalan di akhir
docker/rig/rig.sh ci             # semua yang dijalankan CI
docker/rig/rig.sh run bundle exec rails runner 'puts Account.count'   # perintah bebas (RAILS_ENV=test)
docker/rig/rig.sh down           # hentikan postgres/redis (volume gem, node_modules, DB tetap)
```

- Log tiap shard: `tmp/rig/shard_<n>.log`; hasil JSON: `tmp/rig/shard_<n>.json`.
- Jumlah shard default 6 (±1 GB RAM per shard). Tambah/kurangi sesuai mesin; `setup` dan
  `prspec` harus memakai angka yang sama (setiap shard punya database sendiri).
- Setelah menambah migrasi, jalankan ulang `setup` agar semua DB shard memuat skema baru.

## Menyalin perubahan dari Windows ke WSL

Jika repo utama ada di Windows (mis. dikerjakan dengan editor Windows), sinkronkan ke
salinan WSL sebelum menjalankan rig:

```bash
rsync -a --delete \
  --exclude=/node_modules/ --exclude=/tmp/ --exclude=/log/ --exclude='/public/vite*' \
  --exclude=/coverage/ --exclude=/.git/ --exclude=/.pnpm-store/ \
  /mnt/c/path/ke/tuntas/ ~/tuntas/
```

`.gitattributes` memaksa line ending LF di semua checkout, jadi skrip shell yang tersalin
dari Windows tetap valid di dalam container.

## Menjalankan CI di GitHub (opsional)

Bila perlu konfirmasi di runner GitHub (mis. sebelum rilis):

```bash
gh workflow run CI --ref tuntas
```
