# Backend KucingKeuangan

Go mengikuti versi pada `go.mod`. Salin `.env.example` ke `.env`, buat database PostgreSQL, lalu `go run .`.

- API: `/api/v1`; liveness `/health`, readiness `/ready` memeriksa database dan seluruh migrasi.
- `DB_SCHEMA` default `public` untuk lokal; gunakan `financial` privat di Supabase.
- `REGISTRATION_ENABLED=false` default. Membukanya memerlukan allowlist alias dan kode undangan server.
- Financial writes memerlukan `Idempotency-Key` UUID: buat dompet, pencatatan, transfer, pembatalan, dan koreksi saldo awal.
- Service mengambil lock akun sebelum lock dompet yang diurutkan ID; transaksi, ledger, saldo, receipt idempotensi, dan audit commit bersama. Lock per akun cocok untuk pemakaian pribadi; akun berbeda tidak saling mengunci.
- Receipt menyimpan fingerprint operasi dan seluruh payload, beserta respons hasil commit pertama. Retry setelah pembatalan tetap mengembalikan respons commit awal.
- Nominal integer rupiah, input maksimal 10¹⁵; penjumlahan saldo memeriksa overflow int64. Agregat yang melampaui int64 menghasilkan error, bukan angka terbungkus.
- Ledger bersifat append-only. Koreksi membuat mutasi pembalik. Pembatalan saat saldo hasilnya negatif ditolak atomik.
- Access token memakai ID sesi. Refresh mengunci dan mengganti hash token pada sesi yang sama. Logout hanya mencabut sesi peminta.
- Rate limit auth 20 request/IP/menit per proses. Deployment ini satu instance; scaling memerlukan limiter bersama.
- Log SQL tidak berisi query atau parameter. Jangan mengaktifkan logger SQL verbose dengan data pribadi.

```sh
TEST_DATABASE_DSN='host=localhost user=postgres password=... dbname=financial_test_db sslmode=disable' go test -race ./...
go vet ./...
```

Database test harus terpisah: suite melakukan TRUNCATE tabel aplikasi. Tidak ada fallback ke database harian.

Operator membaca konfigurasi server yang sama:

```sh
go run ./cmd/operator -action migrate
go run ./cmd/operator -action reconcile -email alias@example.com
go run ./cmd/operator -action reset-password -email alias@example.com
```

Pemulihan kata sandi hanya lewat terminal interaktif, meminta dua kali tanpa echo, dan mencabut semua sesi secara atomik. Jangan memasukkan kata sandi ke argumen command.

Produksi memakai migrasi owner sekali sebelum deploy, lalu `RUN_MIGRATIONS=false` dengan role runtime terbatas. Lihat **Deployment dan CI/CD** serta **Kontrak API** melalui indeks proyek di vault Obsidian `gabs_private-project`.
