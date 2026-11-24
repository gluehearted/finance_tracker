# Deployment gratis: Supabase PostgreSQL + Render Go

Keputusan pengguna: layanan gratis, emulator Android Studio untuk testing saat ini. Flutter tetap memakai REST Go; Supabase digunakan sebagai PostgreSQL terkelola. Tidak ada Firebase atau Supabase service key pada klien.

Batas gratis yang diverifikasi 24 November 2026: [Supabase Free](https://supabase.com/pricing) menyediakan database 500 MB dan dapat pause setelah seminggu tidak aktif. [Render Free](https://render.com/docs/free) tidur setelah 15 menit tanpa trafik; startup kembali sekitar satu menit. Target sinkron ≤20 detik berlaku setelah API sehat dan online. [Supabase Free tidak menyediakan backup otomatis harian](https://supabase.com/kb/faqs/platform/free-plan-backups); workflow backup terpisah harus diaktifkan sebelum data pribadi dipakai. Kuota/provider dapat berubah; tidak ada upgrade berbayar otomatis yang disiapkan proyek ini.

## 1. Akun layanan

Hubungkan Supabase dan Render untuk provisioning dari agen, atau buka dashboard kedua layanan. Koneksi akun belum diverifikasi dalam sesi implementasi. Repo lokal belum dipush ke layanan dan belum ada database cloud yang dibuat.

Buat proyek **Supabase Free**, pilih region dekat pengguna/Render Singapore, dan simpan password database di password manager. Pengaturan nama tampilan, alias login, dan kode undangan aplikasi berbeda dari akun operator Supabase.

## 2. Database dan migrasi

Dari tombol **Connect**, ambil host/user persis dari **Session pooler**, port 5432, bila host API menggunakan IPv4. Jangan menebak hostname pooler. Gunakan koneksi langsung untuk migrasi/backup bila jaringan mendukung IPv6; sesuaikan dengan [panduan koneksi resmi](https://supabase.com/docs/guides/database/connecting-to-postgres).

Di `DB_HOST`, isi hostname seperti `aws-1-ap-southeast-1.pooler.supabase.com`. Masukkan port, nama database, username, dan password pada variabel masing-masing. Isi `DB_PASSWORD` dengan password asli dari Supabase. Backend akan mengodekan karakter khusus saat membentuk URL koneksi.

Konfigurasi operator di environment lokal yang tidak masuk git:

```dotenv
APP_ENV=production
DB_HOST=<host-dari-connect>
DB_PORT=5432
DB_NAME=postgres
DB_SCHEMA=financial
DB_USER=<migration-owner-dari-connect>
DB_PASSWORD=<password-database>
DB_SSLMODE=require
DB_MAX_OPEN_CONNS=5
DB_MAX_IDLE_CONNS=1
JWT_ACCESS_SECRET=<acak-minimum-32-karakter>
JWT_REFRESH_SECRET=<acak-lain-minimum-32-karakter>
REGISTRATION_ENABLED=false
RUN_MIGRATIONS=false
```

`go run ./cmd/operator -action migrate` membuat schema `financial` dan menjalankan migrasi tertanam. Lalu jalankan `ops/runtime-role.sql` sebagai owner dan atur password role dengan perintah interaktif psql `\password kucingkeuangan_runtime`. Runtime tidak mendapat DDL, penghapusan ledger, atau akses langsung dari Flutter. Untuk session pooler, gunakan nama role/user yang sesuai format yang didukung pooler proyek dan uji koneksinya sebelum deploy.

Schema `financial` jangan dimasukkan ke **Exposed schemas** Data API. RLS diaktifkan pada seluruh tabel; hanya role backend yang diberi policy dan privilege oleh skrip operator. Go tetap membatasi query per sesi/user_id. Tidak ada kebijakan `auth.uid()` karena autentikasi MVP ini adalah sesi Go, bukan Supabase Auth. Pertahankan schema aplikasi terpisah dari `auth`, `storage`, dan tabel internal Supabase.

Sebelum menerapkan migrasi pada data lama, buat backup dan uji restore ke database terpisah. Adopsi schema AutoMigrate integer saat ini diuji otomatis. Schema lama dengan nominal float ditolak sebelum perubahan; konversikan salinan hasil restore dengan pemeriksaan pembulatan/ledger dahulu. Jangan menjalankan konversi otomatis pada data harian.

## 3. API Render Free

`render.yaml` adalah Blueprint satu web service **free**, Docker dari `backend/`, region Singapore, HTTPS bawaan Render. Isi DB host/user runtime/password dan undangan melalui secret environment Render. Pertahankan `RUN_MIGRATIONS=false` dan jalankan migrasi owner sebelum pertama deploy. Dua secret JWT berbeda dihasilkan lewat Blueprint.

Readiness `/api/v1/ready` harus 200 dengan database dan migrations `ok`. Liveness `/api/v1/health`. Lakukan smoke test dengan akun dummy dan rekonsiliasi sebelum membuka akun pribadi.

Untuk setup akun: isi allowlist alias dan kode undangan acak, ubah `REGISTRATION_ENABLED=true`, daftar satu akun lewat Flutter, lalu tutup lagi dengan `false`. Jangan menaruh kode undangan dalam build, git, URL, atau log.

Tidak ada deploy live yang dinyatakan berhasil sampai URL layanan, koneksi database, gate registrasi, dan backup terverifikasi. Cold start Render dapat membuat percobaan awal timeout; form mempertahankan percobaan dan retry key yang sama.

## 4. Backup dan restore

Sediakan host operator/CI dengan `pg_dump` yang kompatibel versi PostgreSQL server. Kredensial melalui `PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD` atau `.pgpass`, `PGDATABASE`; gunakan TLS. Jalankan harian:

```sh
BACKUP_SCHEMA=financial BACKUP_DIR=/path/volume-terenkripsi sh ops/backup.sh
```

Simpan salinan terenkripsi di luar provider database. Workflow `.github/workflows/backup.yml` menyiapkan backup harian terenkripsi di artifact GitHub, hanya aktif jika repository variable `ENABLE_DAILY_BACKUP=true` dan secrets tersedia. Gunakan repo privat, password enkripsi kuat berbeda dari password DB, dan simpan kunci pemulihannya di password manager. Artifact dipertahankan 7 hari. Jadwal GitHub dapat terlambat; operator harus memonitor kegagalan dan umur backup terhadap RPO 24 jam.

Uji restore ke database **kosong** terpisah dengan nama berakhiran `_restore_test`:

```sh
RESTORE_SCHEMA=financial RESTORE_TEST_DATABASE=financial_restore_test sh ops/verify-restore.sh /path/backup.dump
```

Script menolak nama target yang sama dengan sumber atau target berisi tabel, menjalankan pg_restore, lalu membandingkan saldo dengan ledger. Role dan default privileges perlu diterapkan kembali oleh operator; dump aplikasi tidak menyimpan password role. Catat durasi pemulihan terhadap target RTO 4 jam. Uji restore lokal terpisah belum berarti restore Supabase cloud telah diuji.

## 5. Build dan pembaruan

Gunakan URL Render yang sama pada Mac dan Android: `--dart-define=API_BASE_URL=https://<service>.onrender.com/api/v1`. Rilis memerlukan keystore Android tetap, signing Keychain macOS, dan build number naik. Lihat `frontend/README.md`.

Sebelum digunakan harian: uji kedua perangkat pada jaringan berbeda, cold start, resume, restart, logout satu perangkat, upgrade aplikasi tanpa kehilangan sesi/data, dan ekspor CSV lewat dialog platform. Pengujian fisik/rilis ditunda pengguna; emulator dan unit/integration test adalah cakupan verifikasi saat ini.
