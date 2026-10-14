# Backend Roadmap & TODO Checklist

Dokumen ini adalah backlog implementasi backend Go (Gin, GORM, PostgreSQL) untuk **Personal Financial Tracker**. Semua keputusan produk, aturan bisnis, dan acceptance criteria mengacu pada [PRD Personal Financial Tracker](./PRD_Personal_Financial_Tracker.md) (versi 1.0, 13 Oktober 2026).

> Status di bawah adalah hasil audit kode awal, bukan klaim kesiapan produksi. Fokus MVP: isolasi multi-user, mutasi saldo yang dapat diaudit, dan transfer internal yang idempoten.

---

## 1. Status Awal dan Kesenjangan Utama

| Area | Kondisi saat ini | Status menuju PRD |
|---|---|---|
| Konfigurasi & koneksi PostgreSQL | Koneksi GORM dan `AutoMigrate` tersedia | 🔄 Ganti ke migration berversi; siapkan environment dan health/readiness yang aman |
| Model dasar | `User`, `Wallet`, `Category`, dan `Transaction` tersedia dengan UUID hook | 🔄 Schema belum sesuai PRD: masih `float64`, belum ada lifecycle/ledger/idempotensi/arsip |
| Register/login | Register, hash password, login JWT access token tersedia | 🔄 Registrasi belum atomik dengan seed kategori; belum refresh session, rotasi, logout, reset, verifikasi, dan rate limit |
| Auth middleware/CORS | JWT middleware dan CORS dasar tersedia | 🔄 Hardening token, allowlist origin, request limit, dan ownership test belum ada |
| Wallet | Model tersedia | ⏳ Belum ada API/service wallet, opening balance, arsip, atau aturan default database |
| Transfer | Endpoint dan transaksi DB dengan row lock tersedia | 🔄 Belum ordered locking, ledger, idempotensi, integer rupiah, status arsip, atau fee reporting |
| Income/expense & correction | Belum tersedia | ⏳ Perlu engine immutable + reversal |
| Kategori | Model tersedia, UUID hook tersedia | ⏳ Belum ada API, archive, kategori sistem, dan unique constraint |
| Read API & laporan | Belum tersedia | ⏳ Perlu history, dashboard, category breakdown, serta CSV export |
| Operasional & keamanan | Health endpoint dasar tersedia | ⏳ Perlu logging/metrics, reconciliation, backup/restore, CI, dan security checks |

### Prinsip implementasi yang tidak boleh dilanggar

- Nominal IDR menggunakan integer rupiah (`int64` di Go, `BIGINT` di PostgreSQL); **jangan** gunakan `float64` untuk uang.
- `ledger_entries` bersifat append-only. Saldo `wallets.balance` adalah proyeksi cepat dan hanya boleh berubah melalui service domain dalam transaksi database yang sama.
- Seluruh data dan query dibatasi oleh `user_id` dari akses terautentikasi, bukan dari input client.
- Koreksi transaksi dilakukan melalui reversal/replacement; transaksi dan ledger yang telah posted tidak diubah atau dihapus diam-diam.
- Semua operasi tulis finansial memakai `Idempotency-Key`, transaksi PostgreSQL atomik, dan lock wallet secara deterministik.

---

## 2. Urutan Implementasi

### Phase 0 — Kontrak, konfigurasi, dan migration foundation

Tujuan: membangun fondasi yang aman untuk mengubah schema tanpa mengandalkan `AutoMigrate` di produksi.

- [ ] **0.1 Tetapkan kontrak API v1**
  - Dokumentasikan request/response, kode error, pagination, filter/sort allowlist, dan batas `limit` pada `docs/API_CONTRACTS.md` atau OpenAPI.
  - Gunakan `snake_case`; `amount` dan `admin_fee` adalah integer rupiah.
  - Standarkan error: `code`, `message`, dan `request_id`; jangan ekspos SQL, stack trace, token, atau secret.
- [ ] **0.2 Pisahkan konfigurasi environment**
  - Validasi environment development, test, staging, dan production saat startup.
  - Simpan DB/JWT/email secret di environment atau secret manager; tidak ada default production yang lemah atau secret di repository.
  - Konfigurasikan HTTP timeout, graceful shutdown, body-size limit, database pool, dan batas pagination.
- [ ] **0.3 Terapkan migration PostgreSQL berversi**
  - Pilih dan dokumentasikan tool migration; migration dijalankan terkontrol pada deployment.
  - Hentikan ketergantungan pada `AutoMigrate` untuk schema produksi setelah baseline migration tersedia.
  - Sediakan migration rollback/forward yang ditinjau dan fixture untuk test database.
- [ ] **0.4 Tambah endpoint operasional**
  - `GET /api/v1/health`: liveness tanpa detail internal.
  - `GET /api/v1/ready`: readiness terkontrol yang memeriksa dependency tanpa membocorkan secret.
  - Tambahkan request/correlation ID ke respons dan structured log.
- [ ] **0.5 CI dasar**
  - Jalankan formatting, lint, unit test, dan integration test PostgreSQL.
  - Tambahkan dependency/vulnerability scan dan pemeriksaan secret sebelum merge.

### Phase 1 — Hardening schema dan integritas database

Tujuan: menyelaraskan entitas dengan bagian 6 PRD sebelum endpoint finansial diperluas.

- [ ] **1.1 Refactor `users` dan sesi autentikasi**
  - Gunakan `display_name`, normalized unique email (lebih aman dengan `citext` atau unique index pada email ter-normalisasi), `status`, `email_verified_at`, dan timestamp lifecycle.
  - Tambahkan `refresh_sessions` berisi hash refresh token, expiry, revoked timestamp, dan metadata minimum; token plaintext tidak disimpan.
  - Tambahkan tabel/token aman untuk password reset dan verifikasi email bila flow tersebut diaktifkan.
- [ ] **1.2 Refactor `wallets`**
  - Tambahkan `wallet_type` (`cash`, `bank`, `e_wallet`, `investment`, `other`), `currency` default `IDR`, `is_archived`, dan saldo `BIGINT NOT NULL CHECK (balance >= 0)`.
  - Tambahkan partial unique index untuk tepat satu wallet default **aktif** per user.
  - Index `user_id` dan kolom yang dipakai daftar/detail wallet.
- [ ] **1.3 Refactor `transactions`**
  - Gunakan tipe `income`, `expense`, `transfer`, `opening_balance`, dan `reversal`; nominal dan fee `BIGINT` dengan check `amount > 0`, `admin_fee >= 0`.
  - Tambahkan `transaction_at`, `status` (`posted`, `reversed`), `reversal_of_transaction_id`, `idempotency_key`, dan `created_at`.
  - Tegakkan kombinasi source/destination/category berdasarkan tipe melalui validation service dan CHECK constraint yang layak.
  - Tambahkan index histori `(user_id, transaction_at DESC, id)` serta index foreign key/filter utama.
- [ ] **1.4 Tambahkan `ledger_entries`**
  - Kolom: UUID, `user_id`, `transaction_id`, `wallet_id`, signed `amount_delta BIGINT CHECK (amount_delta <> 0)`, dan `created_at`.
  - Tambahkan foreign key, index `(wallet_id, created_at)`, index `transaction_id`, dan `UNIQUE(transaction_id, wallet_id)` bila maksimal satu entry per wallet/transaksi.
  - Lindungi dari update/delete pada jalur aplikasi; akses tulis hanya dari service domain.
- [ ] **1.5 Refactor `categories` dan audit**
  - Tambahkan `is_archived`, `is_system`, `updated_at`, unique case-insensitive `(user_id, type, name)`, dan index owner.
  - Tambahkan `audit_events` untuk event keamanan dan koreksi transaksi; jangan mencatat password, token, atau payload finansial lengkap.
- [ ] **1.6 Hilangkan cascade delete finansial yang berisiko**
  - Jangan cascade delete wallet/user ke transaksi atau ledger dalam alur normal.
  - Account deletion memakai workflow eksplisit, terukur, dan diaudit.

### Phase 2 — Authentication dan account lifecycle

Tujuan: autentikasi aman, provisioning pengguna atomik, serta akses resource yang benar-benar owner-scoped.

- [ ] **2.1 Registrasi atomik (`POST /api/v1/auth/register`)**
  - Normalisasi email, hash password bcrypt dengan cost terkonfigurasi, dan lakukan validasi panjang input.
  - Dalam satu transaction: buat user, wallet default Tunai (IDR, saldo 0, default aktif), dan kategori awal income/expense termasuk kategori sistem `Biaya Admin`.
  - Rollback seluruh registrasi bila satu langkah gagal; respons duplicate email tidak membocorkan data lain.
- [ ] **2.2 Access + refresh token**
  - Access token pendek (nilai awal 15 menit) dan refresh token berumur terbatas (nilai awal 30 hari).
  - Validasi signature, algoritma allowlist, expiry, issuer/audience bila dipakai, dan status sesi.
  - Implement `POST /api/v1/auth/refresh` dengan refresh-token rotation dan deteksi/revocation token yang disalahgunakan.
- [ ] **2.3 Login, logout, rate limit**
  - `POST /api/v1/auth/login` menerbitkan access dan refresh token serta respons generik untuk kredensial salah.
  - `POST /api/v1/auth/logout` mencabut refresh session terkait.
  - Rate limit/pembatasan percobaan untuk register, login, reset password, export, dan endpoint mahal; log aman tanpa credential.
- [ ] **2.4 Recovery dan verifikasi email**
  - Tambahkan `forgot-password` dan `reset-password` dengan token sekali pakai ber-expiry serta respons anti-enumeration.
  - Implement kebijakan email verification yang telah diputuskan produk sebelum recovery produksi diaktifkan.
- [ ] **2.5 Profil dan lifecycle account**
  - `GET`/`PATCH /api/v1/users/me` untuk profil yang aman (tanpa password hash).
  - `DELETE /api/v1/users/me` membutuhkan re-authentication dan memulai workflow penghapusan akun yang terdokumentasi/auditable.
  - Siapkan route web publik untuk permintaan penghapusan akun sebelum submit store.
- [ ] **2.6 Authorization regression tests**
  - Uji IDOR/BOLA untuk setiap detail/mutasi wallet, transaksi, kategori, export, dan laporan: resource user A tidak pernah dapat dibaca/diubah user B.

### Phase 3 — Wallet dan ledger write path

Tujuan: satu-satunya jalur mutasi saldo mengikuti aturan ledger/proyeksi saldo PRD.

- [ ] **3.1 Buat domain service finansial**
  - Pisahkan handler HTTP dari aturan bisnis; seluruh write finansial memakai satu transaction PostgreSQL.
  - Urutan wajib: lock wallet, validasi owner/status/saldo, catat transaksi, buat ledger entries, perbarui `wallets.balance`, simpan idempotensi, lalu commit.
  - Gunakan error domain yang dapat dipetakan konsisten ke `400`/`404`/`409`/`422`.
- [ ] **3.2 Wallet API**
  - `GET /api/v1/wallets`: daftar wallet user dan total saldo sesuai kebijakan wallet arsip yang didokumentasikan.
  - `POST /api/v1/wallets`: membuat wallet; saldo awal opsional harus membuat transaksi `opening_balance` dan ledger entry, bukan assignment langsung ke saldo.
  - `GET /api/v1/wallets/{id}`: detail owner-scoped beserta histori mutasi terpaginated.
  - `PATCH /api/v1/wallets/{id}`: hanya metadata/default status; perubahan default atomik.
  - `POST /api/v1/wallets/{id}/archive`: larang transaksi baru, tetapi pertahankan histori.
  - `DELETE /api/v1/wallets/{id}`: hanya wallet kosong yang bukan satu-satunya default aktif; tanpa cascade delete.
- [ ] **3.3 Reconciliation command/job**
  - Hitung `SUM(ledger_entries.amount_delta)` per wallet dan bandingkan dengan `wallets.balance`.
  - Mismatch menghasilkan log/alert/audit; **tidak** melakukan auto-correction tanpa jejak.
  - Dapat dijalankan manual saat investigasi dan terjadwal setelah pola operasional diputuskan.

### Phase 4 — Transaction engine dan koreksi immutable

Tujuan: income, expense, transfer, dan correction selalu konsisten di bawah concurrency.

- [ ] **4.1 Income dan expense (`POST /api/v1/transactions`)**
  - Terima amount integer positif, wallet yang aktif dan dimiliki user, kategori dengan tipe yang tepat, `transaction_at`, dan deskripsi opsional.
  - Income: destination wallet `+amount`; expense: source wallet `-amount` setelah validasi saldo.
  - Buat record bisnis, satu ledger entry, dan update proyeksi saldo secara atomik.
- [ ] **4.2 Idempotensi write finansial**
  - Wajibkan/dukung header `Idempotency-Key` pada create income/expense, transfer, opening balance, dan reversal.
  - Buat unique constraint dengan scope user + operasi; simpan fingerprint payload dan hasil yang dapat dikembalikan.
  - Request ulang dengan key/payload sama mengembalikan hasil awal; key sama dengan payload berbeda memberi `409 Conflict`.
- [ ] **4.3 Transfer internal (`POST /api/v1/transactions/transfer`)**
  - Validasi source ≠ destination, keduanya milik user sama, aktif, IDR, `amount > 0`, `admin_fee >= 0`, dan saldo source cukup untuk `amount + admin_fee`.
  - Lock dua wallet dalam urutan UUID deterministik untuk mengurangi deadlock; validasi ulang setelah lock.
  - Buat satu transaksi transfer, ledger source `-(amount + admin_fee)`, ledger tujuan `+amount`, lalu update kedua proyeksi saldo dalam satu commit.
  - Transfer adalah pencatatan internal, bukan instruksi transfer bank nyata.
- [ ] **4.4 Biaya admin dan kategori sistem**
  - `admin_fee` dipetakan untuk pelaporan ke kategori sistem `Biaya Admin`; tidak membuat debit ledger kedua.
  - Transfer principal tidak dihitung sebagai income/expense pada laporan gabungan seluruh wallet.
- [ ] **4.5 Reversal, bukan delete (`POST /api/v1/transactions/{id}/reverse`)**
  - Kunci wallet terdampak, buat transaksi reversal dan ledger entries berlawanan, lalu tandai hubungan ke transaksi asal.
  - Tolak reversal ulang atau transaksi yang tidak dimiliki user; simpan alasan/audit event.
  - Jangan implement `DELETE /transactions/{id}` sebagai penghapusan transaksi posted.
- [ ] **4.6 Detail dan histori transaksi**
  - `GET /api/v1/transactions/{id}` owner-scoped dengan relasi yang diperlukan.
  - `GET /api/v1/transactions`: cursor/offset yang terdokumentasi, maximum limit, dan filter allowlisted (`wallet_id`, `category_id`, `type`, date range, status) serta sorting aman.

### Phase 5 — Kategori, dashboard, laporan, dan ekspor

Tujuan: read model benar menurut aturan cash-flow PRD dan tetap efisien.

- [ ] **5.1 Category API**
  - `GET`/`POST`/`PATCH /api/v1/categories` dengan filter tipe dan ownership check.
  - `POST /api/v1/categories/{id}/archive`; kategori yang sudah dipakai tidak dihapus cascade dan tetap terlihat pada histori.
  - Lindungi kategori sistem (`Biaya Admin`) dari penghapusan atau perubahan tipe.
- [ ] **5.2 Dashboard (`GET /api/v1/dashboard/summary`)**
  - Dukung periode 7 hari, 30 hari, bulan berjalan/sebelumnya, dan date range kustom.
  - Kembalikan total saldo, income, expense, admin fee, dan net cash flow.
  - Income hanya dari income; expense = expense + admin fee; transfer principal dan opening balance tidak masuk cash-flow periode.
- [ ] **5.3 Laporan kategori (`GET /api/v1/reports/category-breakdown`)**
  - Breakdown pengeluaran kategori, termasuk `Biaya Admin` sekali saja, dan saldo per wallet.
  - Uji query plan/index dengan volume fixture realistis; semua query report wajib owner-scoped.
- [ ] **5.4 CSV export (`POST /api/v1/users/me/export`)**
  - Ekspor hanya histori pengguna aktif dalam CSV; dokumentasikan kolom, IDR, zona waktu, serta rentang data.
  - Rate limit export; gunakan job/asynchronous flow bila ukuran data memerlukannya.

### Phase 6 — Security, observability, dan reliability

Tujuan: backend siap beta dengan kontrol operasional yang proporsional.

- [ ] **6.1 API hardening**
  - Terapkan HTTPS di production, CORS allowlist sesuai origin yang nyata, parameterized query GORM, dan validasi server/database berlapis.
  - Pastikan CORS tidak diperlakukan sebagai authorization dan client tidak pernah mendapat kredensial DB.
  - Review threat model berdasarkan OWASP API Security Risks dan mobile-client risks.
- [ ] **6.2 Observability**
  - Structured log dengan request ID; redact password, JWT, refresh token, secret, dan detail transaksi berlebih.
  - Metrik latency/error/database contention dan alert untuk transfer gagal serta reconciliation mismatch.
- [ ] **6.3 Backup, restore, dan incident readiness**
  - Konfigurasikan backup database otomatis, retensi, least-privilege DB role, dan koneksi terenkripsi.
  - Lakukan restore drill ke environment terpisah; dokumentasikan target RPO/RTO dan prosedur insiden.
- [ ] **6.4 Deployment**
  - Backend stateless, mendukung multi-instance, dengan migration/deployment runbook dan pemisahan environment.
  - Verifikasi dependency updates dan scanning sebelum release.

### Phase 7 — Automated tests dan quality gate

Tujuan: semua acceptance criterion backend dapat dibuktikan sebelum integrasi Flutter dan sebelum beta.

- [ ] **7.1 Unit tests**
  - Amount, fee, type/category consistency, owner, wallet archive, saldo cukup, dan formula cash-flow.
  - Access/refresh expiry, rotation/revocation, password reset, serta mapping error API.
- [ ] **7.2 PostgreSQL integration tests**
  - Gunakan PostgreSQL sungguhan untuk test finansial; SQLite tidak cukup untuk membuktikan locking production.
  - Register membuat user + default wallet + kategori atomik; error di tengah provisioning rollback total.
  - Income, expense, opening balance, transfer, dan reversal menghasilkan transaksi/ledger/proyeksi saldo yang tepat.
  - Tolak amount nol, fee negatif, wallet sama/lintas user/arsip, kategori salah tipe, dan saldo kurang.
- [ ] **7.3 Concurrency & idempotency tests**
  - Banyak goroutine/client pada wallet yang sama tidak menghasilkan saldo negatif, lost update, atau ledger parsial.
  - Transfer berlawanan arah tidak deadlock berkepanjangan; semua hasil dan saldo akhir sesuai expected total.
  - Re-submit key sama tidak menggandakan mutasi; payload berbeda dengan key sama menghasilkan conflict.
- [ ] **7.4 Authorization & reporting tests**
  - Cakup seluruh IDOR/BOLA matrix pada wallet, transaction, category, export, dashboard, dan report.
  - Pastikan transfer principal tidak masuk income/expense, admin fee tepat satu kali, dan opening balance tidak menjadi income periode.
  - Fixture mismatch membuktikan reconciliation mendeteksi selisih tanpa mengubah data.
- [ ] **7.5 Quality gate sebelum merge/release**
  - Semua test, lint, migration check, dependency scan, dan secret scan lulus.
  - Tidak ada endpoint debug, credential test, atau log rahasia dalam build/deployment artifact.

---

## 3. Ringkasan Target Endpoint v1

```text
/api/v1
├── /health                                      GET    Public
├── /ready                                       GET    Internal/controlled
├── /auth
│   ├── /register                                POST   Public
│   ├── /login                                   POST   Public
│   ├── /refresh                                 POST   Refresh token
│   ├── /logout                                  POST   Protected
│   ├── /forgot-password                         POST   Public
│   └── /reset-password                          POST   Reset token
└── /                                            Protected (Bearer access token)
    ├── /users/me                                GET, PATCH, DELETE
    ├── /users/me/export                         POST
    ├── /wallets                                 GET, POST
    ├── /wallets/:id                             GET, PATCH, DELETE
    ├── /wallets/:id/archive                     POST
    ├── /transactions                            GET, POST
    ├── /transactions/transfer                   POST
    ├── /transactions/:id                        GET
    ├── /transactions/:id/reverse                POST
    ├── /categories                              GET, POST
    ├── /categories/:id                          PATCH
    ├── /categories/:id/archive                  POST
    ├── /dashboard/summary                       GET
    └── /reports/category-breakdown              GET
```

---

## 4. Definition of Done untuk Fitur Finansial

Sebuah perubahan yang memengaruhi saldo belum selesai sebelum seluruh poin berikut terpenuhi:

- [ ] Nominal menggunakan integer rupiah dan validasi database/service sesuai PRD.
- [ ] Ownership, wallet/category status, dan saldo divalidasi setelah row lock bila relevan.
- [ ] Transaksi bisnis, ledger entries, proyeksi saldo, dan idempotensi berada dalam satu transaction PostgreSQL.
- [ ] Error di titik mana pun menghasilkan rollback penuh; tidak ada mutation parsial.
- [ ] Ada test unit, integration PostgreSQL, concurrency/idempotency (bila write), dan authorization lintas user.
- [ ] API contract, migration, indeks, log/audit, dan error response diperbarui.
- [ ] Perubahan tidak menyebabkan transfer principal dihitung sebagai income/expense atau admin fee dihitung ganda.

## 5. Verifikasi Lokal

1. Siapkan PostgreSQL lokal dan environment khusus development/test; jangan gunakan secret production.
2. Jalankan migration berversi sebelum start service.
3. Jalankan backend dari folder `backend/` dengan `go run main.go`.
4. Jalankan test dari folder `backend/` dengan `go test ./...`; integration test finansial harus memakai PostgreSQL test yang terisolasi.
5. Sebelum merge, jalankan lint/format, test, dan scan yang dikonfigurasi pada CI.
