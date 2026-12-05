# Deployment KucingKeuangan ke Supabase dan Render

Flutter di macOS dan Android memakai API Go yang sama di Render. API menyimpan akun, sesi, dan transaksi di PostgreSQL Supabase. Login dan register dikelola oleh Go. Akun aplikasi tersimpan di `financial.users`, sedangkan **Authentication → Users** di Supabase menampilkan akun Supabase Auth.

Urutan pertama kali deploy: siapkan Supabase → jalankan migrasi sebagai owner → buat dan uji role runtime → deploy Render → buat akun → uji backup dan sinkronisasi.

Pakai **Supabase Free** dan **Render Free**. Supabase Free menyediakan database 500 MB dan dapat menjeda proyek yang tidak aktif selama seminggu. Render Free dapat tidur setelah 15 menit tanpa trafik dan butuh sekitar satu menit untuk bangun. Target sinkronisasi ≤20 detik berlaku setelah API sehat dan online. Siapkan backup terpisah untuk data harian. [Supabase Free](https://supabase.com/pricing) · [Backup Supabase Free](https://supabase.com/kb/faqs/platform/free-plan-backups) · [Render Free](https://render.com/docs/free)

## 1. Siapkan proyek dan koneksi Supabase

1. Buat proyek **Supabase Free** atau buka proyek aplikasi yang sudah ada. Untuk proyek baru, pilih region dekat Render Singapore jika tersedia. Simpan password database proyek di password manager.
2. Di proyek yang sama, buka **Connect → Session pooler**. Catat hostname, port `5432`, nama database `postgres`, dan username `postgres.<project-ref>`. Salin hostname persis dari dashboard. Isi `DB_HOST` dengan hostname saja dan masukkan password database asli ke variabel terpisah. [Panduan koneksi Supabase](https://supabase.com/docs/guides/database/connecting-to-postgres)
3. Siapkan Go sesuai [backend/go.mod](../backend/go.mod). Untuk membuat role dan menguji koneksi, siapkan klien PostgreSQL `psql`. Jalankan perintah dari root repo kecuali bagian yang menyebut folder lain.

| Kredensial | Dipakai di | Username melalui Session pooler |
| --- | --- | --- |
| Owner PostgreSQL | Migrasi dan administrasi schema dari Mac | `postgres.<project-ref>` |
| Role runtime | Backend Go di Render | `kucingkeuangan_runtime.<project-ref>` |
| Akun KucingKeuangan | Login Flutter di Mac dan Samsung | Email alias yang didaftarkan lewat aplikasi |

Password owner, password role runtime, dan password akun aplikasi ditetapkan terpisah. Untuk koneksi langsung yang mendukung IPv6, gunakan host dan username dari opsi **Direct connection** di dashboard. Contoh di bawah memakai Session pooler.

## 2. Database dan migrasi

Buat atau sesuaikan `backend/.env` lokal. Gunakan nilai dari **Connect → Session pooler**. Untuk kedua JWT secret lokal, jalankan `openssl rand -hex 32` dua kali dan masukkan hasil yang berbeda. Simpan `backend/.env` di luar Git.

```dotenv
APP_ENV=production
DB_HOST=<hostname-session-pooler>
DB_PORT=5432
DB_NAME=postgres
DB_SCHEMA=financial
DB_USER=postgres.<project-ref>
DB_PASSWORD='<password-database-owner>'
DB_SSLMODE=require
DB_MAX_OPEN_CONNS=5
DB_MAX_IDLE_CONNS=1
JWT_ACCESS_SECRET=<hasil-acak-pertama>
JWT_REFRESH_SECRET=<hasil-acak-kedua>
REGISTRATION_ENABLED=false
RUN_MIGRATIONS=false
```

Dari folder `backend/`, jalankan:

```sh
env -u DB_USER -u DB_PASSWORD -u DB_HOST -u DB_PORT -u DB_NAME \
  DB_SCHEMA=financial go run ./cmd/operator -action migrate
```

Perintah mengambil kredensial dari `backend/.env` dan menetapkan schema `financial` secara eksplisit. Operator menjalankan migrasi saat diberi `-action migrate` meskipun `RUN_MIGRATIONS=false`. Pada jalur sukses, log dapat berhenti setelah koneksi ditutup. Cek hasilnya di **Table Editor → schema financial** atau jalankan kueri berikut di **SQL Editor** proyek yang sama:

```sql
select table_name
from information_schema.tables
where table_schema = 'financial'
order by table_name;

select version, applied_at
from financial.schema_migrations
order by version;
```

Kueri pertama seharusnya menampilkan antara lain `users`, `wallets`, `transactions`, dan `schema_migrations`. Kueri kedua harus memuat versi migrasi yang diterapkan. Cocokkan kolom `version` dengan berkas `*.up.sql` di [backend/migrations](../backend/migrations).

| Hasil | Tindakan |
| --- | --- |
| `28P01` dan username `kucingkeuangan_runtime…` | Gunakan `postgres.<project-ref>` di `backend/.env` lalu ulangi perintah dari folder `backend/`. |
| `28P01` dan username `postgres…` | Cocokkan host dan username Session pooler dengan proyek yang dibuka. Periksa password database owner. |
| Koneksi berhasil, tetapi tabel belum terlihat | Pilih schema `financial` di Table Editor dan jalankan kueri di atas. Jika kosong, cocokkan project ref pada username koneksi dengan proyek di dashboard. |

Sebelum migrasi pada database yang sudah berisi data, buat backup dan uji restore terpisah. Operator dapat mengadopsi schema AutoMigrate dengan nominal integer. Jika operator melaporkan nominal lama bertipe non-integer, siapkan konversi pada salinan hasil restore dan periksa saldo serta ledger sebelum perubahan produksi.

## 3. Buat dan uji role runtime

### 3.1 Ambil nilai koneksi dan tes akun owner

Mulai dari root repo, yaitu folder yang berisi `ops/runtime-role.sql`. Buka **Supabase → Connect → Session pooler** untuk proyek yang sudah dimigrasi. Gunakan nilai **Host** dan **User** dari dialog. User owner berbentuk `postgres.<project-ref>`. [Panduan koneksi Supabase](https://supabase.com/docs/guides/database/connecting-to-postgres)

Jalankan satu blok di bawah, tempel nilai yang diminta, lalu tekan Enter sebelum lanjut ke blok berikutnya.

```sh
printf 'Host Session pooler: ' && IFS= read -r pooler_host
```

```sh
printf 'Username owner lengkap dari Session pooler: ' && IFS= read -r owner_user
```

Di terminal yang sama, susun ulang koneksi dari nilai yang baru dimasukkan, lalu tes akun owner:

```sh
owner_conn="host=$pooler_host port=5432 dbname=postgres user=$owner_user sslmode=require"
psql "$owner_conn" -W -v ON_ERROR_STOP=1 \
  -c "select current_user, current_database(), to_regclass('financial.schema_migrations') as migration_table;"
```

Masukkan password database proyek saat diminta. Lanjut jika hasilnya menunjukkan user `postgres`, database `postgres`, dan kolom `migration_table` terisi. Jika kolom itu kosong, ulangi verifikasi migrasi di bagian 2 pada proyek yang sama.

Jika pesan error menyebut hostname `<hostname-session-pooler>`, terminal masih menyimpan teks contoh. Isi ulang hostname dari dashboard, lalu jalankan kembali baris `owner_conn=…` agar nilai barunya dipakai oleh `psql`. Opsi `-W` meminta password sebelum koneksi dicoba. [Referensi psql](https://www.postgresql.org/docs/current/app-psql.html)

### 3.2 Buat role dan set password runtime

Setelah koneksi owner terverifikasi, jalankan [ops/runtime-role.sql](../ops/runtime-role.sql) dari root repo. Skrip ini dipakai sekali per database yang baru disiapkan.

```sh
psql "$owner_conn" -W -v ON_ERROR_STOP=1 --single-transaction --file=ops/runtime-role.sql
```

Buka sesi interaktif setelah skrip selesai tanpa error. Kedua perintah `psql` di atas memakai password owner saat membuat koneksi.

```sh
psql "$owner_conn" -W
```

Di dalam sesi `psql`, jalankan perintah berikut. `\password` meminta password baru khusus role runtime.

```text
\password kucingkeuangan_runtime
\q
```

Jika skrip melaporkan role atau policy sudah ada, periksa statusnya di SQL Editor sebelum menjalankan ulang. Bandingkan role, policy, dan grant yang ada dengan `ops/runtime-role.sql`, lalu terapkan bagian yang masih kurang. Gunakan `\password` jika role belum punya password yang bisa dipakai atau kamu sedang merotasinya.

### 3.3 Tes koneksi runtime

Dari terminal yang sama, gunakan password **role runtime** yang baru diset:

```sh
runtime_user="kucingkeuangan_runtime.${owner_user#postgres.}"
psql "host=$pooler_host port=5432 dbname=postgres user=$runtime_user sslmode=require" \
  -W -v ON_ERROR_STOP=1 \
  -c 'select current_user, count(*) as applied_migrations from financial.schema_migrations;'
```

Hasil yang diharapkan adalah `current_user=kucingkeuangan_runtime` dan jumlah migrasi lebih dari nol. Kalau autentikasi gagal, cek password role runtime. Kalau koneksi berhasil tetapi query mendapat `permission denied`, periksa grant dan policy dari skrip sebelum lanjut.

Biarkan schema `financial` di luar **Exposed schemas** Supabase Data API. Migrasi mengaktifkan RLS pada tabel aplikasi. Skrip memberi grant dan policy ke role runtime, sedangkan Go membatasi query bisnis ke akun dari sesi aktif. Role runtime dipakai server untuk operasi aplikasi sehari-hari. Migrasi dan perubahan schema memakai owner. [Pengamanan Supabase Data API](https://supabase.com/docs/guides/api/securing-your-api)

## 4. Deploy API ke Render Free

1. Buka Render Dashboard → **New → Blueprint**. Hubungkan repo `gluehearted/finance_tracker`, pilih branch `main` dan path `render.yaml` di root, lalu tinjau resource yang akan dibuat. [Render Blueprints](https://render.com/docs/infrastructure-as-code)
2. Pastikan [render.yaml](../render.yaml) menyiapkan satu web service **Free** di Singapore, build context `backend/`, Dockerfile `backend/Dockerfile`, dan health check `/api/v1/ready`.
3. Isi variabel berikut saat membuat Blueprint atau melalui **Environment** pada service. Masukkan nilai rahasia langsung di Render.

| Variabel | Nilai |
| --- | --- |
| `DB_HOST` | Hostname Session pooler dari Supabase |
| `DB_USER` | `kucingkeuangan_runtime.<project-ref>` |
| `DB_PASSWORD` | Password role runtime yang lulus uji `psql` |
| `REGISTRATION_ALLOWED_EMAILS` | Email alias milikmu |
| `REGISTRATION_INVITATION_CODE` | Kode acak yang kamu simpan, misalnya hasil `openssl rand -hex 16` |

Blueprint mengisi `APP_ENV=production`, `DB_PORT=5432`, `DB_NAME=postgres`, `DB_SCHEMA=financial`, `DB_SSLMODE=require`, `RUN_MIGRATIONS=false`, dan `REGISTRATION_ENABLED=false`. Render menghasilkan dua JWT secret terpisah saat membuat service. Simpan rahasia di Environment, di luar Git dan build Flutter. [Environment variables Render](https://render.com/docs/configure-environment-variables)

Setelah deploy, salin URL HTTPS dari halaman service Render. Uji dari terminal dengan mengganti placeholder:

```sh
render_url='https://<nama-service>.onrender.com'
curl -i "$render_url/api/v1/health"
curl -i "$render_url/api/v1/ready"
curl -i "$render_url/api/v1/wallets"
```

| Endpoint | Hasil yang diharapkan |
| --- | --- |
| `/api/v1/health` | HTTP `200`, API berjalan |
| `/api/v1/ready` | HTTP `200` dengan `data.database` dan `data.migrations` bernilai `ok` |
| `/api/v1/wallets` tanpa token | HTTP `401` |

Jika service baru bangun setelah idle, tunggu sampai build atau startup selesai lalu coba lagi. Jika `/ready` masih gagal, baca log Render. Untuk `28P01`, uji kembali login runtime dengan `psql` dan cocokkan kredensial Render. Jika respons menunjukkan migrasi `pending`, periksa schema, riwayat migrasi, dan akses baca role runtime. Jalankan migrasi yang kurang melalui operator lokal sebagai owner.

## 5. Buat akun pribadi dan tutup pendaftaran

1. Di **Environment** Render, cek email alias dan kode undangan, lalu set `REGISTRATION_ENABLED=true`. Pilih **Save and deploy**, tunggu deploy selesai, dan cek `/api/v1/ready`.
2. Jalankan Flutter mengarah ke URL HTTPS Render. Daftar dengan alias yang diizinkan, password akun aplikasi, dan kode undangan. Login dan pastikan tampilan dompet bisa dibuka.
3. Set kembali `REGISTRATION_ENABLED=false` lewat **Save and deploy**. Setelah service siap, cek login akunmu tetap berhasil dan percobaan register baru ditolak. Kontrak API mengembalikan `403` saat pendaftaran ditutup. [Kontrak API](API_CONTRACTS.md)

Selesaikan pendaftaran dalam satu sesi setup. Blueprint menetapkan `REGISTRATION_ENABLED=false`, sehingga sinkronisasi Blueprint ketika setup berlangsung dapat menutup pendaftaran lebih awal. Simpan kode undangan di Render Environment dan tempat penyimpanan password.

## 6. Backup dan uji restore

### Backup manual dari Mac

Di Supabase SQL Editor, jalankan `show server_version;`. Cek versi lokal dengan `pg_dump --version` dan gunakan klien yang major version-nya sama dengan server atau lebih baru. Dari root repo, siapkan `PGHOST`, `PGPORT`, `PGUSER`, `PGDATABASE=postgres`, `PGSSLMODE=require`, dan password melalui `.pgpass`. Gunakan kredensial yang bisa melakukan dump seluruh schema `financial`, misalnya owner untuk backup manual. [Kompatibilitas pg_dump](https://www.postgresql.org/docs/current/app-pgdump.html)

```sh
BACKUP_SCHEMA=financial BACKUP_DIR=/path/volume-terenkripsi sh ops/backup.sh
```

Skrip menghasilkan file `.dump` dan memeriksa daftar isinya. Simpan salinan terenkripsi di luar Supabase. Untuk data harian, jalankan backup setiap hari dengan metode manual atau GitHub Actions di bawah. Target kehilangan data maksimum adalah 24 jam.

### Backup harian lewat GitHub Actions

1. Gunakan repository privat. Buka GitHub repo → **Settings → Secrets and variables → Actions**.
2. Di tab **Secrets**, buat repository secret berikut. Di tab **Variables**, buat `ENABLE_DAILY_BACKUP` dengan nilai `true`.

| Secret | Nilai |
| --- | --- |
| `BACKUP_PGHOST` | Host PostgreSQL yang dapat dijangkau runner, misalnya hostname Session pooler |
| `BACKUP_PGPORT` | `5432` untuk Session pooler |
| `BACKUP_PGUSER` | Username koneksi yang dapat melakukan dump penuh schema `financial` |
| `BACKUP_PGPASSWORD` | Password role backup yang sesuai |
| `BACKUP_ENCRYPTION_PASSWORD` | Password enkripsi yang kuat dan berbeda dari password DB |

3. Cek image PostgreSQL pada [workflow backup](../.github/workflows/backup.yml). Versi saat ini memakai `postgres:17`. Jika server memakai major version lebih dari 17, sesuaikan image dengan versi server sebelum mengandalkan workflow, atau gunakan backup manual dengan klien yang kompatibel.
4. Buka **Actions → Encrypted database backup → Run workflow**. Jalankan dari `main`, tunggu job berhasil, lalu unduh artefak `encrypted-database-backup` dan keluarkan file `.dump.gpg` dari arsip unduhan. Artefak disimpan tujuh hari. Simpan password enkripsi secara terpisah dan cek umur backup serta kegagalan job. [Menjalankan workflow secara manual](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow)

### Uji restore ke database terpisah

1. Siapkan database PostgreSQL kosong bernama `financial_restore_test` pada instance uji. Sesuaikan versi klien dan server tujuan dengan format dump. Pada instance tujuan, siapkan role referensi dari policy yang ada di dump. Untuk uji restore, jika `kucingkeuangan_runtime` belum ada di instance tujuan, jalankan `CREATE ROLE kucingkeuangan_runtime NOLOGIN;` sebagai admin instance uji.
2. Untuk artefak GitHub, dekripsi di volume terenkripsi. GnuPG akan meminta password enkripsi. Untuk backup manual, pakai file `.dump` yang sudah tersedia.

```sh
umask 077
gpg --output /path/volume-terenkripsi/backup.dump \
  --decrypt /path/volume-terenkripsi/backup.dump.gpg
```

3. Arahkan `PGHOST`, `PGPORT`, `PGUSER`, autentikasi PostgreSQL, dan pengaturan TLS ke **instance uji**. Gunakan akun yang bisa melakukan restore di database tujuan. Berikan nama database sumber lewat `PGDATABASE` untuk cek keselamatan skrip. Skrip memakai `RESTORE_TEST_DATABASE` sebagai koneksi tujuan.

```sh
PGDATABASE=postgres RESTORE_SCHEMA=financial RESTORE_TEST_DATABASE=financial_restore_test \
  sh ops/verify-restore.sh /path/volume-terenkripsi/backup.dump
```

4. Hasil yang diharapkan adalah `Restore verified; all wallet balances match the ledger.` Catat durasinya terhadap target pemulihan empat jam. Untuk pemulihan produksi, siapkan kembali role dan password runtime, terapkan grant yang diperlukan setelah restore, dan cek `/api/v1/ready`. Arsip dibuat tanpa ACL dan ownership. Policy yang ikut direstore perlu role yang dirujuknya saat restore.

## 7. Jalankan, instal, dan perbarui aplikasi Flutter

Dari folder `frontend/`, pakai URL yang sama untuk Mac dan Samsung. Contoh ini untuk uji aplikasi di Mac dan emulator Android. Ganti URL dan ID perangkat dengan hasil `flutter devices`.

```sh
flutter pub get
flutter devices
api_base_url='https://<nama-service>.onrender.com/api/v1'
flutter run -d macos --dart-define="API_BASE_URL=$api_base_url"
# Setelah keluar dari flutter run di Mac, lanjutkan di terminal yang sama.
flutter run -d '<id-emulator>' --dart-define="API_BASE_URL=$api_base_url"
```

Untuk rilis pribadi, siapkan keystore Android dan signing macOS sesuai [README Flutter](../frontend/README.md). Build kedua platform dari folder `frontend/` dengan build number yang lebih tinggi dari versi terpasang:

```sh
flutter build apk --release --build-number=2 --dart-define="API_BASE_URL=$api_base_url"
flutter build macos --release --build-number=2 --dart-define="API_BASE_URL=$api_base_url"
```

Instal `build/app/outputs/flutter-apk/app-release.apk` di Samsung. Untuk Mac, buka hasil `.app` bertanda tangan di `build/macos/Build/Products/Release/`. Untuk update, pertahankan identitas aplikasi dan signing yang sama agar perangkat mengenali versi baru sebagai pembaruan.

Uji login di kedua perangkat dengan akun yang sama. Gunakan database dan akun uji untuk mencoba dompet, pemasukan, pengeluaran, transfer, pembatalan, serta ekspor CSV. Cek transaksi dari perangkat pertama muncul di perangkat kedua, saldo sesuai ledger, dan logout satu perangkat tetap membiarkan sesi perangkat lain aktif. Uji juga restart, resume, cold start Render, jaringan berbeda, dan upgrade aplikasi.

Perubahan backend dirilis melalui deploy Render. Jika rilis membawa migrasi, rencanakan penerapannya sebagai owner sebelum versi API yang memerlukannya aktif. Cek backup dan kompatibilitas dengan versi yang masih berjalan saat mengurutkan migrasi dan deploy. Perubahan Flutter dirilis lewat APK atau aplikasi macOS baru dengan URL API yang sama.
