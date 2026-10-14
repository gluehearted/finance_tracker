# Product Requirement Document (PRD)

## Personal Financial Tracker & Multi-Wallet App

**Versi:** 1.0  
**Status:** Draft untuk implementasi MVP  
**Tanggal:** 13 Oktober 2026  
**Nama produk:** Belum ditetapkan (working title: Personal Financial Tracker)  
**Platform target:** Android dan iOS; macOS desktop sebagai target tambahan  
**Dokumen ini:** Acuan kebutuhan produk, arsitektur, keamanan, pengujian, dan rilis komersial.

---

## Daftar Isi

1. Ringkasan Eksekutif
2. Visi, Tujuan, dan Ukuran Keberhasilan
3. Pengguna dan Skenario Utama
4. Platform dan Teknologi
5. Ruang Lingkup Fungsional
6. Model Data dan Aturan Database
7. API Specification
8. Keamanan, Privasi, dan Multi-User
9. UI/UX dan Identitas Visual Bertema Kucing
10. Non-Functional Requirements
11. Strategi Pengujian dan Acceptance Criteria
12. Roadmap Implementasi
13. Kesiapan Komersial dan Distribusi Store
14. Risiko Utama dan Mitigasi
15. Keputusan Produk yang Masih Perlu Dikunci
16. Referensi Kebijakan Eksternal

\newpage

## 1. Ringkasan Eksekutif

Personal Financial Tracker adalah aplikasi pencatatan dan pengelolaan keuangan pribadi yang membantu pengguna mencatat pemasukan, pengeluaran, transfer antar-dompet, serta memahami arus kasnya. Pengguna dapat membuat beberapa dompet, misalnya Tunai, BCA, Mandiri, GoPay, atau rekening investasi, kemudian melihat saldo dan histori secara terpusat.

Aplikasi menggunakan model multi-user: setiap pengguna memiliki akun dan hanya dapat mengakses data miliknya sendiri. Backend menyediakan REST API menggunakan Go, Gin, GORM, dan PostgreSQL. Flutter digunakan untuk membangun aplikasi Android dan iOS, dengan macOS sebagai target tambahan. Aplikasi disiapkan untuk dikomersialkan dan dipublikasikan melalui Google Play serta Apple App Store setelah memenuhi persyaratan keamanan, privasi, operasional, dan distribusi platform.

Arsitektur saldo menggunakan kombinasi **`wallets.balance` + `ledger_entries`**. `ledger_entries` menjadi catatan mutasi yang bersifat append-only dan menjadi dasar rekonsiliasi; `wallets.balance` menyimpan saldo terkini agar pembacaan dashboard tetap cepat. Setiap perubahan saldo dan pencatatan mutasi harus dilakukan dalam satu transaksi database yang atomik.

Antarmuka memiliki identitas visual bertema kucing yang ramah tetapi tetap matang dan tepercaya untuk aplikasi keuangan. Mascot tidak menjadi penghalang untuk merilis MVP: versi awal dapat memakai ilustrasi statis atau aset berlisensi yang penggunaannya untuk komersial telah diverifikasi. Animasi dan karakter original yang lebih kompleks merupakan peningkatan opsional.

**Batasan produk penting:** transfer dalam aplikasi adalah pencatatan perpindahan saldo antar-dompet yang dikelola di aplikasi. Aplikasi tidak memindahkan dana sungguhan antar-rekening bank, tidak menjadi dompet elektronik berizin, dan tidak menghubungkan rekening bank secara otomatis pada MVP.

## 2. Visi, Tujuan, dan Ukuran Keberhasilan

### 2.1 Visi

Menyediakan pencatatan keuangan pribadi yang cepat, aman, mudah dipahami, dan menyenangkan digunakan tanpa mengorbankan keakuratan saldo maupun privasi pengguna.

### 2.2 Tujuan produk

1. Pengguna dapat mencatat pemasukan, pengeluaran, dan transfer antar-dompet dalam beberapa langkah.
2. Saldo per dompet dan ringkasan keuangan konsisten dengan histori mutasi.
3. Pengguna dapat melihat histori transaksi dan menganalisis arus kas berdasarkan periode, kategori, dan dompet.
4. Data antar-pengguna terisolasi, akses terautentikasi, dan operasi finansial terlindungi dari pemrosesan ganda.
5. Fondasi produksi mencakup pemulihan akun, ekspor data, permintaan penghapusan akun, backup, observability, dan kesiapan publikasi store.
6. Identitas kucing membuat aplikasi terasa hangat tanpa mengurangi keterbacaan, aksesibilitas, atau kesan tepercaya.

### 2.3 Indikator keberhasilan MVP

Target awal berikut akan dievaluasi melalui pengujian internal dan beta, lalu disesuaikan berdasarkan data penggunaan nyata.

| Area | Kriteria keberhasilan awal |
|---|---|
| Keakuratan saldo | Tidak ada saldo tidak konsisten pada automated concurrency tests dan reconciliation checks |
| Transfer | Tidak ada transfer ganda saat request yang sama dikirim ulang dengan idempotency key yang sama |
| Isolasi pengguna | Seluruh pengujian akses silang user gagal dengan akses ditolak atau respons 404 yang aman |
| Kegunaan | Pengguna beta dapat membuat dompet serta mencatat income, expense, dan transfer tanpa panduan eksternal |
| Performa | Pada lingkungan uji yang ditentukan, target awal p95 API baca <= 250 ms dan operasi tulis <= 500 ms; waktu jaringan client di luar pengukuran server |
| Reliability | Kegagalan proses transfer tidak menyisakan perubahan parsial pada saldo, transaksi, atau ledger |
| Kesiapan rilis | Privacy policy, data disclosures, alur penghapusan akun, support URL, backup/restore test, dan store assets telah diverifikasi |

Angka performa adalah target awal, bukan jaminan yang berlaku untuk semua kondisi. Beban uji, ukuran database, konfigurasi server, serta metode pengukuran harus dicatat.

### 2.4 Di luar scope MVP

- Transfer uang sungguhan, payment processing, penerimaan dana, atau penyimpanan dana pengguna.
- Integrasi otomatis dengan bank, Open Banking, payment gateway, atau pengambilan mutasi rekening.
- Multi-currency dan konversi nilai tukar; MVP menggunakan IDR.
- Investasi, rekomendasi investasi, pinjaman, credit scoring, atau nasihat keuangan.
- Sinkronisasi offline dengan conflict resolution.
- Paket langganan berbayar, iklan, referral, dan gamifikasi kompleks. Model monetisasi dapat diputuskan setelah validasi produk.
- Panel administrasi yang dapat membaca isi transaksi pengguna secara bebas.

## 3. Pengguna dan Skenario Utama

### 3.1 Target pengguna

- Individu yang mencatat keuangan pribadi secara manual.
- Pengguna yang memiliki beberapa sumber saldo, seperti tunai, bank, dan e-wallet.
- Pengguna yang ingin mengevaluasi pemasukan, pengeluaran, dan biaya administrasi transfer.
- Pengguna yang menyukai visual ramah, tetapi tetap membutuhkan angka dan histori yang jelas.

### 3.2 Skenario penggunaan

1. Pengguna mendaftar, memverifikasi email bila verifikasi diaktifkan, dan mendapat dompet default Tunai dengan saldo nol.
2. Pengguna membuat dompet BCA dengan saldo awal. Sistem membukukan saldo awal melalui transaksi pembukaan saldo, bukan dengan mengubah saldo secara langsung tanpa ledger.
3. Pengguna mencatat pengeluaran makan Rp35.000 dari dompet Tunai dengan kategori Makanan.
4. Pengguna memindahkan Rp100.000 dari BCA ke GoPay dengan biaya admin Rp2.500. Saldo BCA berkurang Rp102.500 dan saldo GoPay bertambah Rp100.000.
5. Pengguna membuka dashboard bulanan, memeriksa pengeluaran berdasarkan kategori, dan melihat biaya admin secara terpisah.
6. Pengguna mengekspor transaksi untuk backup pribadi atau mengajukan penghapusan akun melalui pengaturan aplikasi.

## 4. Platform dan Teknologi

### 4.1 Stack inti

| Lapisan | Teknologi / keputusan |
|---|---|
| Repository | Monorepo dengan folder `backend/`, `frontend/`, `docs/`, dan konfigurasi deployment |
| Backend | Go 1.22+ (gunakan versi stabil yang didukung saat implementasi), Gin, GORM |
| Database | PostgreSQL; development lokal, produksi menggunakan layanan managed PostgreSQL |
| Frontend | Flutter stable dan Dart |
| State management | Pilih satu pola konsisten, direkomendasikan Riverpod atau Bloc; jangan mencampur banyak pola tanpa alasan |
| HTTP client | Dio atau client HTTP sejenis dengan interceptor teruji |
| Secret/token storage | Secure storage platform yang sesuai di Android/iOS/macOS; jangan simpan token di plaintext storage biasa |
| API | REST JSON di bawah `/api/v1` melalui HTTPS |
| Auth | JWT access token berumur pendek + refresh token yang dapat dicabut dan dirotasi |
| Password | Bcrypt dengan cost yang dikonfigurasi dan diuji pada target deployment |
| Database migration | Migration berversi yang dijalankan secara terkontrol; hindari perubahan schema produksi yang tidak terlacak |
| Deployment | Backend stateless dalam container atau layanan setara; database managed, TLS, backup, monitoring, dan pemisahan environment |

### 4.2 Target platform

- **MVP store launch:** Android dan iOS.
- **Target tambahan:** macOS desktop; UI desktop menggunakan layout adaptif dan mendukung keyboard/mouse.
- Target iOS memerlukan build/signing melalui toolchain Apple (Xcode dan akun developer yang sesuai).
- Google Play dan Apple App Store bukan sekadar tujuan build: distribusi memerlukan metadata store, privacy disclosures, proses peninjauan, kebijakan account deletion, serta pengujian di perangkat nyata.

### 4.3 Prinsip arsitektur

1. **API sebagai boundary keamanan:** Flutter tidak mengakses PostgreSQL secara langsung dan tidak menyimpan kredensial database.
2. **Multi-tenant by ownership:** setiap data pengguna terhubung ke `user_id`; akses selalu ditentukan oleh identitas hasil autentikasi, bukan `user_id` yang dikirim client.
3. **Domain service:** aturan saldo dan transfer berada di service layer backend, bukan hanya pada handler HTTP atau validasi UI.
4. **Atomic writes:** transaksi bisnis, ledger entries, dan saldo wallet diperbarui dalam satu database transaction.
5. **Ledger append-only:** mutasi finansial yang sudah diposting tidak dihapus atau diedit diam-diam; koreksi dilakukan dengan transaksi reversal dan transaksi pengganti.
6. **Least privilege:** kredensial runtime database hanya memperoleh izin yang dibutuhkan. Akses operasional dan dukungan dibatasi serta diaudit.
7. **Observable and recoverable:** log terstruktur, health/readiness checks, backup, dan pengujian pemulihan termasuk bagian produk produksi.

### 4.4 Deployment produksi yang disarankan

`Flutter App (Android/iOS/macOS) -> HTTPS API -> Go/Gin service -> PostgreSQL managed`

Layanan backend harus dapat dijalankan lebih dari satu instance tanpa menyimpan state sesi penting di memori lokal. Database berada pada jaringan dan kebijakan akses yang sesuai, koneksi terenkripsi, secret disediakan melalui environment/secret manager, dan backup diuji secara berkala. Cache, message broker, atau microservices tidak diperlukan untuk MVP kecuali hasil pengukuran menunjukkan kebutuhan nyata.

## 5. Ruang Lingkup Fungsional

### 5.1 Autentikasi dan akun pengguna

**FR-AUTH-01 — Registrasi:** pengguna dapat mendaftar dengan nama tampilan, email, dan password. Email dinormalisasi dan keunikannya dijamin oleh constraint database.

**FR-AUTH-02 — Provisioning awal:** setelah registrasi berhasil, sistem membuat user, dompet default Tunai, dan kategori awal dalam satu transaksi database. Jika salah satu pembuatan gagal, seluruh proses registrasi di-rollback.

**FR-AUTH-03 — Login:** sistem memvalidasi kredensial dan menerbitkan access token. Pesan kegagalan tidak membocorkan apakah suatu email terdaftar.

**FR-AUTH-04 — Siklus token:** access token memiliki umur pendek (nilai awal 15 menit). Refresh token disimpan dalam bentuk hash di server, memiliki masa berlaku yang ditentukan (nilai awal 30 hari), dirotasi ketika digunakan, serta dapat dicabut pada logout atau insiden keamanan.

**FR-AUTH-05 — Validasi token:** backend memvalidasi signature, algoritma yang diizinkan secara eksplisit, expiry, issuer/audience bila dipakai, dan status sesi. Secret JWT harus acak, kuat, dipisahkan per environment, dan tidak disimpan dalam repository.

**FR-AUTH-06 — Password security:** password diproses dengan Bcrypt dan tidak pernah disimpan atau dicatat dalam log sebagai plaintext. Cost dikonfigurasi setelah benchmark di lingkungan target; nilai awal boleh menggunakan cost 10 tetapi wajib dievaluasi sebelum rilis.

**FR-AUTH-07 — Brute-force protection:** login dan endpoint sensitif diberi rate limiting, pembatasan percobaan, dan log keamanan yang tidak memuat password/token.

**FR-AUTH-08 — Account recovery:** pengguna dapat meminta reset password melalui mekanisme token sekali pakai dengan expiry. Token reset disimpan dengan aman dan invalid setelah digunakan.

**FR-AUTH-09 — Email verification:** verifikasi email disediakan untuk produksi atau sebelum fitur pemulihan akun diaktifkan secara penuh. Kebijakan verifikasi harus konsisten antara API dan UI.

**FR-AUTH-10 — Logout:** refresh session dicabut di server. Client menghapus access/refresh token dari secure storage.

**FR-AUTH-11 — Account deletion:** pengguna dapat memulai penghapusan akun dari aplikasi dan melalui URL web publik yang dapat diakses tanpa harus membuka aplikasi. Proses mengonfirmasi identitas, menjelaskan dampak penghapusan, dan menghapus data terkait kecuali data tertentu wajib dipertahankan berdasarkan kewajiban hukum yang telah ditinjau.

**FR-AUTH-12 — Profil:** pengguna dapat melihat dan memperbarui nama tampilan serta mengakses pengaturan keamanan, ekspor data, privacy policy, support, dan account deletion.

### 5.2 Dompet (wallets)

**FR-WALLET-01 — Buat wallet:** pengguna dapat membuat dompet dengan nama, tipe (Cash, Bank, E-Wallet, Investment, Other), dan saldo awal opsional.

**FR-WALLET-02 — Opening balance:** apabila saldo awal diisi, sistem mencatatnya sebagai transaksi `OPENING_BALANCE` dan ledger entry. Dilarang mengatur kolom saldo langsung tanpa catatan mutasi.

**FR-WALLET-03 — Daftar/detail wallet:** menampilkan nama, tipe, saldo terkini, status aktif/arsip, dan waktu pembaruan.

**FR-WALLET-04 — Edit wallet:** pengguna dapat mengubah metadata seperti nama dan tipe tanpa mengubah histori finansial.

**FR-WALLET-05 — Arsip wallet:** wallet yang telah memiliki histori transaksi tidak dapat dihapus permanen melalui alur normal. Wallet dapat diarsipkan sehingga tidak tersedia untuk transaksi baru, tetapi tetap terlihat pada transaksi lama.

**FR-WALLET-06 — Delete wallet:** wallet tanpa ledger entries boleh dihapus bila bukan satu-satunya wallet default aktif. Tidak ada cascade delete dari wallet ke transaksi/ledger.

**FR-WALLET-07 — Default wallet:** tepat satu wallet aktif dapat menjadi default per pengguna. Aturan ditegakkan di database, misalnya melalui partial unique index untuk wallet aktif yang `is_default = true`.

**FR-WALLET-08 — Saldo tidak negatif:** saldo tidak boleh turun di bawah nol pada MVP. Validasi saldo dilakukan di service setelah row lock diperoleh dan dilindungi dengan constraint database bila sesuai.

**FR-WALLET-09 — Total balance:** total saldo adalah agregasi saldo semua wallet aktif milik user dalam mata uang IDR yang sama. Saldo wallet arsip tetap dapat ditampilkan pada detail/history, sedangkan kebijakan inklusi dalam total harus konsisten dan dinyatakan di UI.

### 5.3 Transaksi pemasukan dan pengeluaran

**FR-TX-01 — Income:** pengguna mencatat nominal positif, wallet tujuan, kategori income, tanggal transaksi, dan deskripsi opsional. Saldo wallet bertambah dan ledger entry positif dicatat secara atomik.

**FR-TX-02 — Expense:** pengguna mencatat nominal positif, wallet sumber, kategori expense, tanggal transaksi, dan deskripsi opsional. Saldo wallet berkurang dan ledger entry negatif dicatat secara atomik.

**FR-TX-03 — History:** pengguna melihat transaksi dengan detail tanggal, tipe, nominal, wallet, kategori, deskripsi, dan status. Daftar mendukung pagination, sorting, serta filter berdasarkan rentang tanggal, wallet, kategori, dan tipe.

**FR-TX-04 — Correction:** transaksi yang telah diposting tidak boleh dihapus atau diubah secara diam-diam. Kesalahan nominal atau wallet diperbaiki dengan alur reversal yang membukukan mutasi pembalik, lalu transaksi pengganti bila diperlukan. Koreksi harus memiliki hubungan ke transaksi asal dan alasan yang dapat ditelusuri.

**FR-TX-05 — Metadata correction:** bila produk mengizinkan edit deskripsi/kategori/tanggal setelah diposting, perubahan tersebut harus tercatat dalam audit trail. Untuk MVP paling aman, data finansial utama dianggap immutable; koreksi dilakukan melalui reversal/replacement.

**FR-TX-06 — Duplicate prevention:** operasi create/transfer menerima `Idempotency-Key` untuk mencegah request ulang membukukan transaksi ganda. Key disimpan dengan unique constraint dalam scope user dan endpoint/operasi yang sesuai.

**FR-TX-07 — Validation:** amount harus lebih besar dari nol; currency pada MVP selalu IDR; nominal menggunakan integer rupiah di Go dan `BIGINT` di PostgreSQL. Floating-point tidak digunakan untuk perhitungan uang.

### 5.4 Transfer antar-dompet

**FR-TRANSFER-01 — Transfer internal:** pengguna memilih wallet asal, wallet tujuan, amount, admin fee, tanggal, dan catatan opsional.

**FR-TRANSFER-02 — Arti amount:** `amount` adalah nominal yang diterima wallet tujuan. Total debit wallet asal adalah `amount + admin_fee`.

**FR-TRANSFER-03 — Validasi transfer:** wallet asal dan tujuan harus berbeda, dimiliki user yang sama, aktif, dan dalam IDR. Amount harus positif, admin fee >= 0, dan saldo sumber harus cukup untuk `amount + admin_fee`.

**FR-TRANSFER-04 — ACID:** dalam satu transaksi PostgreSQL, sistem mengunci kedua wallet menggunakan row-level lock (`SELECT ... FOR UPDATE`, yang dapat diterapkan melalui GORM locking clause), memvalidasi ulang saldo, menulis transaksi serta ledger entries, memperbarui `wallets.balance`, lalu commit. Kegagalan pada langkah mana pun menyebabkan rollback penuh.

**FR-TRANSFER-05 — Deadlock mitigation:** row lock untuk banyak wallet diperoleh dengan urutan deterministik (misalnya urutan UUID) agar pola penguncian konsisten.

**FR-TRANSFER-06 — Idempotency:** pengiriman ulang request dengan user dan key yang sama mengembalikan hasil operasi sebelumnya dan tidak membuat transaksi baru. Key yang sama dengan payload berbeda ditolak sebagai konflik.

**FR-TRANSFER-07 — Fee reporting:** biaya admin ditampilkan sebagai komponen terpisah dari principal transfer dan dihitung ke pengeluaran/arus kas keluar. Untuk breakdown kategori, `admin_fee` dipetakan ke kategori sistem `Biaya Admin` secara perhitungan. Transfer principal sendiri bukan income atau expense pada laporan gabungan semua wallet. Biaya admin tidak boleh dihitung ganda atau menghasilkan debit ledger kedua.

**FR-TRANSFER-08 — Disclosure:** UI menjelaskan bahwa transfer adalah pencatatan internal dalam aplikasi, bukan instruksi pemindahan dana nyata melalui bank.

### 5.5 Ledger dan konsistensi saldo

**FR-LEDGER-01 — Ledger append-only:** entry yang telah diposting tidak boleh dihapus atau ditimpa melalui alur aplikasi. Koreksi dilakukan dengan entry/transaction baru yang mengimbangi mutasi sebelumnya.

**FR-LEDGER-02 — Wallet balance projection:** `wallets.balance` adalah saldo terkini yang disimpan agar pembacaan cepat. Nilai ini diperbarui bersamaan dengan ledger dalam satu database transaction.

**FR-LEDGER-03 — Single write path:** hanya service domain transaksi yang boleh membukukan perubahan finansial. Endpoint lain tidak boleh memperbarui `wallets.balance` secara langsung.

**FR-LEDGER-04 — Reconciliation:** sediakan command/job operasional yang membandingkan `wallets.balance` dengan `SUM(ledger_entries.amount_delta)` per wallet. Mismatch menghasilkan alert/log dan tidak diperbaiki secara diam-diam tanpa audit.

**FR-LEDGER-05 — Database constraints:** foreign key, unique constraints, check constraints, dan index digunakan untuk menjaga integritas. Akses database runtime tidak boleh dipakai oleh client langsung.

**FR-LEDGER-06 — Ledger semantics:** `ledger_entries` pada MVP adalah ledger mutasi wallet, bukan sistem akuntansi double-entry penuh. Total seluruh delta ledger tidak selalu nol karena income/expense merupakan arus masuk/keluar dari lingkup wallet yang dilacak. Jika kelak diperlukan double-entry accounting formal, desain akun lawan perlu ditambahkan secara eksplisit.

### 5.6 Kategori

**FR-CAT-01 — Default categories:** sistem menyediakan kategori awal untuk income dan expense, misalnya Gaji, Bonus, Makanan, Transportasi, Tagihan, Belanja, Kesehatan, Hiburan, dan Biaya Admin.

**FR-CAT-02 — Custom categories:** pengguna dapat membuat, mengganti nama, dan mengarsipkan kategori miliknya sendiri berdasarkan tipe income/expense.

**FR-CAT-03 — Type consistency:** kategori income hanya boleh dipakai oleh transaksi income; kategori expense hanya oleh transaksi expense. Transfer principal tidak memerlukan kategori income/expense.

**FR-CAT-04 — Referential integrity:** kategori yang telah direferensikan transaksi tidak dihapus secara cascading. Kategori dapat diarsipkan dan tetap terlihat pada histori.

**FR-CAT-05 — System category:** kategori `Biaya Admin` dibuat sebagai kategori sistem yang dilindungi. Biaya admin transfer dipetakan ke kategori ini dalam perhitungan laporan tanpa membuat debit ledger kedua; pengguna tidak boleh menghapus atau mengganti tipe kategori sistem tersebut.

### 5.7 Dashboard dan laporan

**FR-DASH-01 — Summary:** dashboard menampilkan total saldo, income, expense, biaya admin, dan net cash flow sesuai periode.

**FR-DASH-02 — Periods:** periode standar mencakup bulan berjalan, bulan sebelumnya, 7 hari, 30 hari, dan rentang tanggal kustom.

**FR-DASH-03 — Breakdown:** tampilkan pengeluaran berdasarkan kategori serta saldo per wallet. Biaya admin ditampilkan dalam kategori sistem `Biaya Admin` berdasarkan nilai `admin_fee`, tanpa menggandakan debit. Gunakan label dan angka yang jelas; grafik tidak boleh menggantikan tabel/angka penting.

**FR-DASH-04 — Calculation rules:** income hanya berasal dari transaksi income; expense mencakup expense transactions dan admin fee transfer; transfer principal tidak dihitung sebagai income/expense pada ringkasan gabungan; opening balance tidak dihitung sebagai income periode.

**FR-DASH-05 — Filtering:** semua query laporan dibatasi oleh authenticated `user_id` dan menggunakan index/query plan yang diuji pada data contoh realistis.

### 5.8 Ekspor dan privasi data

**FR-PRIV-01 — Export:** pengguna dapat mengekspor histori transaksinya sendiri dalam CSV pada MVP. Format, zona waktu, dan currency dijelaskan di UI.

**FR-PRIV-02 — Privacy policy:** aplikasi menyediakan privacy policy yang dapat diakses secara publik dan dari dalam aplikasi. Dokumen menjelaskan data yang dikumpulkan, tujuan pemrosesan, retensi, penyedia layanan yang relevan, serta proses hak pengguna.

**FR-PRIV-03 — Account deletion:** pengguna dapat memulai penghapusan akun dalam aplikasi. URL web publik untuk permintaan penghapusan juga disediakan. Proses menghapus data akun dan data finansial terkait kecuali retensi tertentu memang diwajibkan hukum; pengecualian harus jelas dalam privacy policy dan ditinjau secara hukum.

**FR-PRIV-04 — Data minimization:** jangan meminta akses kontak, lokasi, SMS, foto, atau permission lain yang tidak diperlukan oleh fungsi MVP.

**FR-PRIV-05 — Store disclosures:** isi Google Play Data safety dan Apple App Privacy harus cocok dengan praktik aktual aplikasi, backend, analytics, crash-reporting SDK, dan vendor pihak ketiga. Data disclosure ditinjau ulang pada setiap perubahan signifikan.

### 5.9 Pengalaman aplikasi dan setting

**FR-APP-01 — First-run onboarding:** onboarding menjelaskan fungsi utama, batasan transfer sebagai pencatatan internal, dan privasi dengan bahasa singkat.

**FR-APP-02 — Currency:** semua nominal diformat sebagai Rupiah (IDR) pada MVP.

**FR-APP-03 — Balance privacy:** sediakan kontrol untuk menyamarkan nominal saldo saat pengguna berada di tempat umum.

**FR-APP-04 — Network/error state:** semua alur memiliki loading, empty, offline/network error, validation error, dan retry state yang tidak menyebabkan transaksi ganda.

**FR-APP-05 — Platform adaptation:** navigasi, form, keyboard, ukuran jendela, safe area, dan interaksi dirancang sesuai platform. Desktop tidak boleh sekadar meregangkan tampilan ponsel.

## 6. Model Data dan Aturan Database

### 6.1 Entitas inti

#### `users`

| Kolom | Tipe konseptual | Ketentuan |
|---|---|---|
| `id` | UUID PK | Dibuat server |
| `email` | text/citext unique | Dinormalisasi; tidak boleh duplikat |
| `password_hash` | text | Bcrypt; tidak pernah dikirim kembali ke client |
| `display_name` | text | Wajib, batas panjang ditentukan |
| `status` | enum/text | Misalnya active, pending_verification, deletion_pending |
| `email_verified_at` | timestamptz nullable | Terisi jika diverifikasi |
| `created_at`, `updated_at` | timestamptz | Audit lifecycle |
| `deleted_at` | nullable | Opsional untuk soft-delete tahap awal; bukan pengganti proses penghapusan data sebenarnya |

#### `wallets`

| Kolom | Tipe konseptual | Ketentuan |
|---|---|---|
| `id` | UUID PK | Dibuat server |
| `user_id` | UUID FK users | Wajib; index |
| `name` | text | Wajib, panjang terbatas |
| `wallet_type` | enum/text | cash, bank, e_wallet, investment, other |
| `currency` | char(3) | `IDR` untuk MVP |
| `balance` | BIGINT | Saldo terkini dalam rupiah; CHECK >= 0 |
| `is_default` | boolean | Satu wallet default aktif per user |
| `is_archived` | boolean | Wallet arsip tidak boleh dipakai transaksi baru |
| `created_at`, `updated_at` | timestamptz | Audit lifecycle |

#### `transactions`

| Kolom | Tipe konseptual | Ketentuan |
|---|---|---|
| `id` | UUID PK | ID transaksi bisnis |
| `user_id` | UUID FK users | Wajib; semua operasi dibatasi owner |
| `type` | enum/text | income, expense, transfer, opening_balance, reversal |
| `amount` | BIGINT | Nominal pokok positif; dalam IDR |
| `admin_fee` | BIGINT | Default 0; >= 0; digunakan pada transfer |
| `source_wallet_id` | UUID FK wallets nullable | Terisi untuk expense, transfer, dan tipe relevan lainnya |
| `destination_wallet_id` | UUID FK wallets nullable | Terisi untuk income, opening balance, transfer |
| `category_id` | UUID FK categories nullable | Hanya untuk tipe yang sesuai |
| `description` | text nullable | Keterangan pengguna |
| `transaction_at` | timestamptz | Waktu transaksi secara finansial |
| `status` | enum/text | posted, reversed; status draft dapat ditambahkan jika diperlukan |
| `reversal_of_transaction_id` | UUID nullable | Menghubungkan koreksi dengan transaksi asal |
| `idempotency_key` | text nullable | Unique per user/operasi; untuk request yang mendukung idempotency |
| `created_at` | timestamptz | Waktu dicatat di sistem |

Aturan kombinasi kolom: income menggunakan `destination_wallet_id`; expense menggunakan `source_wallet_id`; transfer menggunakan kedua wallet; opening balance menggunakan wallet tujuan (atau aturan konsisten yang dipilih); reversal mengacu ke transaksi asal dan menghasilkan ledger entries pembalik. Kombinasi wajib ditegakkan melalui validasi service dan CHECK constraints yang sesuai.

#### `ledger_entries`

| Kolom | Tipe konseptual | Ketentuan |
|---|---|---|
| `id` | UUID PK | Satu entry mutasi |
| `user_id` | UUID FK users | Berguna untuk ownership filtering dan validasi |
| `transaction_id` | UUID FK transactions | Transaksi bisnis asal |
| `wallet_id` | UUID FK wallets | Wallet yang saldonya berubah |
| `amount_delta` | BIGINT | Nilai signed; positif menambah saldo, negatif mengurangi saldo; tidak boleh nol |
| `created_at` | timestamptz | Waktu entry dibukukan |

Constraint yang disarankan: `UNIQUE(transaction_id, wallet_id)` apabila desain menjamin maksimal satu entry per wallet dalam satu transaksi; `CHECK(amount_delta <> 0)`; foreign keys; index pada `(wallet_id, created_at)` dan `transaction_id`. Reversal dibuat sebagai transaksi baru, sehingga tidak perlu mengubah entry lama.

#### `categories`

| Kolom | Tipe konseptual | Ketentuan |
|---|---|---|
| `id` | UUID PK | Dibuat server |
| `user_id` | UUID FK users | Kategori scoped per user pada MVP |
| `name` | text | Wajib; keunikan case-insensitive per user dan type |
| `type` | enum/text | income atau expense |
| `is_archived` | boolean | Kategori yang sudah dipakai tetap tersimpan |
| `is_system` | boolean | Melindungi kategori bawaan tertentu, termasuk Biaya Admin |
| `created_at`, `updated_at` | timestamptz | Audit lifecycle |

#### `refresh_sessions` / `auth_sessions`

Simpan `id`, `user_id`, hash refresh token, expiry, revoked timestamp, created timestamp, dan metadata minimal yang diperlukan untuk keamanan. Jangan simpan refresh token plaintext.

#### `audit_events` (direkomendasikan)

Simpan event penting seperti login berhasil/gagal (tanpa rahasia), perubahan keamanan, permintaan penghapusan akun, dan koreksi transaksi. Batasi akses, masa retensi, serta data yang dicatat. Jangan memasukkan password, token, atau seluruh payload finansial ke log aplikasi secara otomatis.

### 6.2 Aturan mutasi saldo

- **Income A:** ledger entry wallet `+A`; `wallets.balance += A`.
- **Expense A:** ledger entry wallet `-A`; `wallets.balance -= A` setelah validasi saldo.
- **Transfer A, fee F:** entry wallet sumber `-(A + F)` dan wallet tujuan `+A`; `wallets.balance` sumber turun `A + F`, wallet tujuan naik `A`.
- **Opening balance A:** entry `+A` dan saldo wallet naik A melalui transaksi pembukaan saldo.
- **Reversal:** buat entry berlawanan dengan dampak transaksi asal lalu tandai relasi reversal; jangan menghapus entry asal.

Untuk pelaporan, transfer pokok tidak dianggap income/expense pada total gabungan wallet; `admin_fee` dihitung sebagai pengeluaran. Pastikan rumus laporan tidak menjumlah biaya admin dua kali.

### 6.3 Konsistensi dan rekonsiliasi

Transaksi database harus mencakup seluruh operasi berikut sesuai jenis transaksi: lock wallet terkait, validasi ownership dan status, validasi saldo, pembuatan transaksi, pembuatan ledger entries, update saldo, pencatatan idempotency key, lalu commit. Jika terjadi error, rollback semuanya.

Reconciliation job/command menghitung `SUM(amount_delta)` per wallet dan membandingkannya dengan `wallets.balance`. Karena saldo awal wallet juga harus dibukukan sebagai ledger, hasil sum seharusnya cocok dengan saldo tersimpan. Rekonsiliasi sebaiknya dijalankan pada jadwal yang ditetapkan dan dapat dijalankan manual saat investigasi. Jangan melakukan auto-correction tanpa event audit.

### 6.4 Index dan migration

- Index foreign key dan kolom filter yang sering dipakai.
- Index transaksi menurut owner dan tanggal, misalnya `(user_id, transaction_at DESC, id)`.
- Unique constraint untuk normalized email, idempotency scope, dan satu wallet default aktif per user.
- Gunakan migration berversi dan review perubahan skema.
- Hindari cascade delete dari `users`/`wallets` ke ledger saat transaksi normal. Penghapusan akun harus menggunakan workflow eksplisit dan aman.

## 7. API Specification

Semua endpoint dilayani melalui HTTPS. Kecuali endpoint publik, request wajib menyertakan `Authorization: Bearer <access_token>`. Endpoint tulis finansial yang mendukung idempotency menerima `Idempotency-Key`.

### 7.1 Endpoint utama

| Method | Endpoint | Access | Tujuan |
|---|---|---|---|
| GET | `/api/v1/health` | Public | Liveness sederhana, tanpa detail internal |
| GET | `/api/v1/ready` | Internal/controlled | Readiness termasuk koneksi dependency; jangan bocorkan secret |
| POST | `/api/v1/auth/register` | Public | Registrasi + provisioning awal atomik |
| POST | `/api/v1/auth/login` | Public | Validasi kredensial dan token |
| POST | `/api/v1/auth/refresh` | Public + refresh token | Rotasi refresh token dan access token baru |
| POST | `/api/v1/auth/logout` | Protected | Revoke refresh session |
| POST | `/api/v1/auth/forgot-password` | Public | Memulai reset password dengan respons yang tidak membocorkan email |
| POST | `/api/v1/auth/reset-password` | Public + reset token | Mengganti password |
| GET | `/api/v1/users/me` | Protected | Profil pengguna aktif |
| PATCH | `/api/v1/users/me` | Protected | Mengubah nama tampilan |
| POST | `/api/v1/users/me/export` | Protected | Memulai atau menghasilkan ekspor data |
| DELETE | `/api/v1/users/me` | Protected + re-auth | Memulai penghapusan akun dan data |
| GET | `/api/v1/wallets` | Protected | Daftar wallet user |
| POST | `/api/v1/wallets` | Protected | Membuat wallet/initial balance transaction |
| GET | `/api/v1/wallets/{id}` | Protected | Detail wallet milik user |
| PATCH | `/api/v1/wallets/{id}` | Protected | Memperbarui metadata atau default status |
| POST | `/api/v1/wallets/{id}/archive` | Protected | Mengarsipkan wallet |
| DELETE | `/api/v1/wallets/{id}` | Protected | Menghapus wallet kosong yang memenuhi aturan |
| GET | `/api/v1/transactions` | Protected | Histori terfilter dan berpaginasi |
| POST | `/api/v1/transactions` | Protected | Membuat income/expense |
| GET | `/api/v1/transactions/{id}` | Protected | Detail transaksi milik user |
| POST | `/api/v1/transactions/{id}/reverse` | Protected | Reversal transaksi dan koreksi |
| POST | `/api/v1/transactions/transfer` | Protected | Transfer antar-wallet atomik |
| GET | `/api/v1/categories` | Protected | Daftar kategori |
| POST | `/api/v1/categories` | Protected | Membuat kategori |
| PATCH | `/api/v1/categories/{id}` | Protected | Mengubah metadata kategori |
| POST | `/api/v1/categories/{id}/archive` | Protected | Mengarsipkan kategori |
| GET | `/api/v1/dashboard/summary` | Protected | Ringkasan keuangan sesuai periode |
| GET | `/api/v1/reports/category-breakdown` | Protected | Laporan kategori untuk suatu periode |

Endpoint dapat berkembang, tetapi semua perubahan harus masuk dokumentasi kontrak API dan automated tests.

### 7.2 API conventions

- Gunakan JSON dengan nama field konsisten (misalnya `snake_case` untuk API).
- `amount` dan `admin_fee` dikirim sebagai integer rupiah, bukan floating-point.
- Gunakan status HTTP yang sesuai: `200`, `201`, `204`, `400`, `401`, `403` atau `404`, `409`, `422`, `429`, dan `500`.
- Error response konsisten, misalnya `code`, `message`, dan `request_id`; jangan mengirim stack trace, query SQL, token, atau detail internal ke client.
- Pagination menggunakan `limit` dengan cursor atau pola lain yang terdokumentasi. Tetapkan limit maksimum server.
- Semua filter dan sort memiliki allowlist; jangan memasukkan nama kolom dari input client langsung ke SQL.
- Semua resource query wajib memasukkan ownership condition pada level database query/service.

## 8. Keamanan, Privasi, dan Multi-User

### 8.1 Data isolation

- Identitas owner berasal dari token/session yang telah tervalidasi.
- Jangan percaya `user_id` dari body, query parameter, atau client state.
- Query untuk wallet, transactions, ledger, kategori, ekspor, dan dashboard harus scoped ke user aktif.
- Setiap endpoint detail/mutasi harus menjalankan authorization check, bukan sekadar memvalidasi bahwa ID ada.
- Tulis integration tests untuk IDOR/BOLA (user A mencoba mengakses ID milik user B).

### 8.2 Proteksi aplikasi dan API

- HTTPS wajib di produksi.
- Rate limit login, password reset, register, export, dan endpoint mahal.
- CORS dibatasi jika ada target web; CORS bukan mekanisme authorization.
- Validasi input di server dan database; gunakan parameterized queries melalui GORM.
- Tetapkan request body limit, timeout, graceful shutdown, serta batas pagination.
- Simpan secret di secret manager atau environment deployment, bukan dalam source control atau build artifacts.
- Update dependencies, jalankan vulnerability/dependency scanning, dan lakukan review saat menambah SDK pihak ketiga.
- Log keamanan tidak boleh berisi password, JWT, refresh token, atau data transaksi lengkap yang tidak diperlukan.
- Gunakan least privilege pada role database, migration credentials, dan akses operasional.

### 8.3 Privasi dan pengelolaan data

- Kumpulkan data minimum yang diperlukan: nama tampilan, email, hash password, data wallet, dan histori transaksi yang pengguna masukkan.
- Sediakan privacy policy, ketentuan penggunaan, kanal bantuan, kebijakan retensi, dan alur account deletion.
- Rancang proses ekspor dan penghapusan data sebagai fitur produk, bukan pekerjaan manual yang tidak terdokumentasi.
- Pastikan data yang dikumpulkan oleh backend dan SDK pihak ketiga diungkapkan secara akurat dalam store forms.
- Lakukan penilaian kewajiban hukum yang relevan sebelum layanan komersial diluncurkan di Indonesia, termasuk pelindungan data pribadi dan kemungkinan kewajiban pendaftaran PSE. Penentuan kewajiban spesifik harus dikonfirmasi berdasarkan model bisnis, lokasi pengoperasian, dan ketentuan terbaru; PRD ini bukan nasihat hukum.

### 8.4 Batasan regulasi produk

Pada MVP, produk merupakan alat pencatatan keuangan pribadi. Aplikasi tidak melakukan eksekusi transfer dana, tidak menyimpan uang pengguna, dan tidak menarik data bank secara otomatis. Jika nanti scope berubah menjadi layanan pembayaran, agregasi rekening, pemberian kredit, atau layanan keuangan lain, arsitektur, lisensi, kebijakan risiko, dan review regulasi harus dinilai ulang sebelum implementasi.

## 9. UI/UX dan Identitas Visual Bertema Kucing

### 9.1 Prinsip desain

- **Friendly, not childish:** visual hangat dan approachable, tetapi angka, histori, dan kontrol finansial tetap profesional.
- **Clarity first:** saldo, nominal, tanggal, dan aksi utama mempunyai hierarki visual yang jelas.
- **Trust and calm:** hindari animasi berlebihan, pop-up yang mengganggu, atau karakter yang menutupi informasi finansial.
- **Privacy by design:** saldo dapat disamarkan; informasi sensitif tidak ditampilkan pada notifikasi lock screen tanpa izin.
- **Accessible:** kontras warna yang memadai, ukuran teks dapat dibaca, target sentuh cukup besar, label ikon jelas, dan warna bukan satu-satunya pembeda status.
- **Reduced motion:** sediakan pengalaman yang tidak bergantung pada animasi dan hormati preferensi reduced motion pada sistem bila tersedia.

### 9.2 Arah visual

Arah awal yang disarankan adalah palet netral hangat dengan satu warna utama dan aksen warna kucing (misalnya cream, charcoal, dan orange/coral), kemudian diuji untuk kontras light/dark mode. Warna final belum diputuskan dan harus didokumentasikan sebagai design tokens.

Komponen inti: dashboard saldo; wallet cards; tombol tambah transaksi; form income/expense/transfer; kategori; filter histori; ringkasan/grafik; pengaturan; privacy/account deletion. Pada mobile, navigasi utama dapat menggunakan 4-5 tujuan yang jelas. Pada macOS, manfaatkan lebar layar dengan sidebar dan area konten.

### 9.3 Strategi mascot dan animasi

Membuat karakter dan animasi sendiri **bukan syarat teknis** untuk merilis aplikasi. Strategi bertahap:

1. **MVP:** gunakan satu ilustrasi kucing statis (SVG/PNG) atau aset siap pakai yang lisensi komersial dan hak modifikasinya telah diverifikasi. Gunakan di onboarding, empty state, dan pesan sukses seperlunya.
2. **Konsistensi:** tentukan bentuk, warna, ekspresi, dan aturan penggunaan agar kucing tampil konsisten antar-halaman. Jangan gunakan aset yang lisensinya tidak jelas.
3. **Micro-animation opsional:** gunakan Lottie atau Rive yang berlisensi sesuai, atau animasi kecil yang dibuat oleh designer. Prioritaskan animasi sukses, onboarding, dan empty state, bukan seluruh UI.
4. **Branding jangka panjang:** bila aplikasi mendapatkan pengguna dan identitas merek unik diperlukan, buat mascot original atau pekerjakan ilustrator/motion designer. Simpan sumber kerja, hak cipta/lisensi, versi, dan varian aset.
5. **Performance:** animasi harus ringan, tidak menambah waktu buka secara nyata, memiliki static fallback, dan dapat dinonaktifkan atau dikurangi.

Aset boleh dibuat sendiri, dipesan dari desainer, atau dipilih dari library berlisensi. Untuk penggunaan komersial, simpan bukti lisensi dan cek ketentuan penggunaan, redistribusi, modifikasi, serta atribusi sebelum rilis.

### 9.4 UX state wajib

Untuk setiap fitur inti, desain state sukses, loading, empty, error, validasi, retry, dan offline/network failure. Jika request transfer timeout setelah mungkin diproses, UI harus mengecek status/idempotency yang sama alih-alih membuat transfer baru tanpa kontrol.

## 10. Non-Functional Requirements

| Area | Requirement |
|---|---|
| Performance | Target awal p95 API baca <= 250 ms dan tulis <= 500 ms pada workload uji yang terdokumentasi, tidak termasuk latency jaringan client |
| Integrity | Tidak boleh ada saldo parsial atau ledger parsial pada kegagalan transaction database |
| Concurrency | Transfer bersamaan tidak boleh menghasilkan saldo negatif, debit/credit hilang, atau pemrosesan key duplikat |
| Availability | Target awal MVP dapat ditetapkan setelah memilih host; semua dependency harus memiliki health/readiness check |
| Security | OWASP API Security risks dan risiko mobile umum dipertimbangkan dalam threat model dan test plan |
| Maintainability | Konfigurasi development, test, staging, dan production terpisah; code structure jelas dan migration versioned |
| Backup | Backup database otomatis, retensi ditentukan, dan restore drill dijalankan sebelum rilis serta berkala setelahnya |
| Observability | Structured logs, request/correlation ID, metrik error/latency, alert transaksi gagal dan mismatch reconciliation |
| Compatibility | Uji pada Android nyata/emulator, iPhone/simulator, dan macOS desktop jika platform ini termasuk rilis |
| Accessibility | Contrast, semantics/screen reader labels, scalable text, keyboard support pada desktop, dan reduced-motion fallback |
| Localization | MVP berbahasa Indonesia dan IDR; format tanggal/angka konsisten. Dukungan bahasa lain ditunda |
| Reliability | Timeout, retries terbatas, graceful shutdown, pool database, dan handling database contention ditetapkan |

## 11. Strategi Pengujian dan Acceptance Criteria

### 11.1 Unit tests

- Validasi nominal, tipe transaksi, wallet asal/tujuan, admin fee, kategori, dan owner.
- Perhitungan perubahan saldo untuk income, expense, transfer, opening balance, dan reversal.
- Rumus ringkasan income, expense, transfer principal, dan admin fee.
- Validasi expiry/rotation/revocation token dan error handling.

### 11.2 Integration tests PostgreSQL

Gunakan PostgreSQL untuk integration tests finansial; jangan mengandalkan SQLite untuk membuktikan perilaku row locking/transaction yang dipakai pada production PostgreSQL.

- Registrasi membuat user, default wallet, dan kategori secara atomik.
- Transfer sukses mengubah saldo dan membuat ledger entries yang sesuai.
- Saldo kurang, wallet sama, wallet lintas user, wallet arsip, admin fee negatif, dan amount nol ditolak.
- Simulasi error di tengah transaksi memastikan rollback penuh.
- Request dengan idempotency key sama tidak menggandakan mutasi; payload berbeda menggunakan key sama menghasilkan conflict.
- Concurrent transfer dengan banyak goroutine/client menghasilkan saldo dan ledger yang sesuai expected total.
- Reconciliation menemukan saldo yang sengaja dibuat mismatch pada fixture pengujian.
- Semua endpoint terlindungi terhadap akses silang user.

### 11.3 Frontend tests

- Widget tests untuk form, validasi, saldo tersembunyi, filter, state loading/error/empty, dan format IDR.
- Integration tests untuk register/login, add wallet, income/expense, transfer, dashboard, ekspor, logout, dan account deletion request.
- Uji ukuran layar mobile, orientasi/resizing, keyboard desktop, tema terang/gelap, dan aksesibilitas dasar.

### 11.4 Acceptance criteria transfer

Transfer dapat dianggap selesai jika:

1. Source dan destination berbeda, dimiliki user yang sama, dan aktif.
2. Debit source tepat `amount + admin_fee`; credit destination tepat `amount`.
3. Satu transaksi bisnis dan ledger entries terkait berhasil dibuat.
4. Kedua `wallets.balance` berubah tepat sesuai nominal.
5. Kegagalan di langkah mana pun tidak menghasilkan perubahan persisten parsial.
6. Request ulang dengan idempotency key sama tidak menggandakan transfer.
7. Histori dan dashboard melaporkan biaya admin satu kali dan tidak mengklasifikasikan transfer pokok sebagai income/expense.

### 11.5 Operational tests

- Restore database dari backup ke environment terpisah.
- Rotasi secret dan pencabutan sesi dapat dilakukan.
- Error/latency monitoring aktif di staging.
- Tidak ada credential/test user sensitif dalam bundle produksi atau repository.
- Privacy policy, export/deletion workflows, dan store declarations cocok dengan implementasi nyata.

## 12. Roadmap Implementasi

### Phase 0 — Product decisions and design foundation

- Tetapkan nama/branding awal, mata uang IDR, aturan opening balance, correction/reversal, data retention, dan batasan produk.
- Buat user flow, wireframe, design tokens, serta keputusan asset mascot.
- Definisikan API contract awal dan acceptance criteria.

### Phase 1 — Backend foundation (sebagian telah dimulai)

- Monorepo, konfigurasi environment, database connection, migration, model, dan health endpoints.
- Audit model GORM agar sesuai schema final dan constraints.
- Buat CI dasar untuk linting dan automated tests.

### Phase 2 — Authentication and account lifecycle

- Register/login, password hashing, JWT access + refresh sessions, refresh rotation, logout, rate limiting.
- Email verification/password reset.
- Default wallet/categories dibuat dalam transaksi yang sama dengan registration.
- User ownership middleware dan authorization tests.

### Phase 3 — Wallet, transactions, and ledger engine

- Wallet CRUD/archive dan opening balance transaction.
- Income/expense, immutable ledger, saldo projection, transfer ACID, row locks, idempotency.
- Reversal/correction workflow dan reconciliation command.
- Integration tests PostgreSQL dan concurrent transfer tests.

### Phase 4 — Read API and reporting

- Transaction history, pagination/filtering, dashboard summary, category breakdown, dan export CSV.
- Query/index profiling dan test data volume yang realistis.

### Phase 5 — Flutter MVP

- Design system dan mascot statis.
- Auth, dashboard, wallet list/detail, income/expense forms, transfer, history, category management, settings.
- Secure token storage, API error mapping, responsive mobile UI dan macOS layout sesuai target rilis.

### Phase 6 — Beta, security, and operational readiness

- End-to-end testing, accessibility checks, review dependency/SKD, backup/restore test, privacy review, security review.
- Deploy staging, pilot pengguna terbatas, perbaikan usability dan crash/error findings.

### Phase 7 — Commercial launch

- Production hosting, custom domain/API HTTPS, privacy policy, terms, support/contact page, account deletion web route.
- Google Play listing, Data safety form, app content declarations, test tracks, dan review.
- Apple App Store Connect listing, App Privacy disclosures, privacy policy URL, signing/provisioning, test via TestFlight, dan review.
- Siapkan monitoring, support workflow, response plan untuk insiden, changelog, serta prosedur restore.

## 13. Kesiapan Komersial dan Distribusi Store

Sebelum mengirim aplikasi ke store, checklist berikut harus selesai. Kebijakan store dapat berubah; lakukan verifikasi ulang di dokumentasi resmi tepat sebelum submit.

- [ ] Nama produk, ikon app, screenshot, deskripsi, kategori, support contact, dan website siap.
- [ ] Privacy policy publik tersedia dan dapat dibuka dari aplikasi.
- [ ] Account deletion dapat dimulai dari aplikasi dan tersedia juga melalui URL web yang relevan.
- [ ] Data Safety Google Play dan App Privacy Apple mencerminkan data yang benar-benar dikumpulkan oleh app/backend/SDK.
- [ ] Email/password recovery serta dukungan pengguna diuji.
- [ ] Tidak ada data test, credential, debug endpoint, atau secret di build produksi.
- [ ] SSL/TLS, backup, monitoring, error reporting, dan prosedur incident response aktif.
- [ ] Database restore test berhasil dan target RPO/RTO awal terdokumentasi.
- [ ] Batasan transfer internal dijelaskan; tidak ada klaim bahwa aplikasi memindahkan uang sungguhan.
- [ ] Lisensi seluruh font, ikon, ilustrasi kucing, sound effect, dan animasi mengizinkan penggunaan komersial.
- [ ] Ketentuan hukum/privacy Indonesia ditinjau sesuai model bisnis aktual, termasuk penilaian kebutuhan pendaftaran PSE dan kepatuhan pelindungan data pribadi.
- [ ] Jika ada monetisasi berlangganan/digital goods, aturan pembayaran store yang berlaku diperiksa kembali sebelum fitur diimplementasikan.

### 13.1 Model bisnis

Model monetisasi belum diputuskan. MVP dapat diluncurkan sebagai aplikasi gratis untuk menguji retensi dan kebutuhan pengguna. Pilihan berikutnya dapat berupa freemium, langganan, atau fitur premium, tetapi pricing, billing, subscription lifecycle, refund/cancel flow, dan store payment compliance harus ditambahkan sebagai scope terpisah jika dipilih.

### 13.2 Privasi dan kepatuhan di Indonesia

Sebelum peluncuran komersial, lakukan peninjauan hukum atas Undang-Undang Pelindungan Data Pribadi dan kemungkinan kewajiban pendaftaran PSE Lingkup Privat berdasarkan layanan, model operasi, serta data yang diproses. Portal PSE Komdigi menyediakan kriteria dan panduan pendaftaran; PRD ini tidak menyimpulkan status hukum akhir dari produk.

## 14. Risiko Utama dan Mitigasi

| Risiko | Mitigasi |
|---|---|
| `wallets.balance` berbeda dari ledger | Single write path, ACID transactions, constraints, reconciliation job, concurrency tests |
| Transfer dibukukan dua kali | Idempotency key, unique constraint, client retry policy yang aman |
| Akses data user lain | Owner-scoped queries, authorization tests, IDOR/BOLA testing, least privilege |
| Histori finansial berubah tanpa jejak | Ledger append-only, reversal/replacement, audit trail |
| Akun tidak dapat dihapus sesuai kebijakan store | Implement account deletion in-app + web route sebelum submit |
| Aset mascot melanggar lisensi | Gunakan aset original atau aset dengan lisensi komersial yang terdokumentasi |
| Scope membesar sebelum MVP stabil | Kunci non-goals dan pindahkan budgeting, recurring transactions, multi-currency, serta bank sync ke roadmap berikutnya |
| Kehilangan data produksi | Automated backup, restore drill, alerting, dan target recovery |
| Biaya hosting meningkat tanpa kebutuhan | Mulai dengan arsitektur modular monolith dan managed PostgreSQL; ukur sebelum menambah cache/service |

## 15. Keputusan Produk yang Masih Perlu Dikunci

Keputusan di bawah tidak menghalangi penyusunan PRD, tetapi perlu ditetapkan sebelum fase terkait dikerjakan.

1. Nama produk, logo, dan karakter kucing final.
2. Apakah verifikasi email diwajibkan sebelum transaksi pertama atau cukup untuk pemulihan akun.
3. Target rilis pertama: Android + iOS bersama-sama atau Android lebih dahulu; macOS desktop sebagai rilis paralel atau fase setelah mobile.
4. Kebijakan transaksi yang salah: reversal + transaksi pengganti sebagai default yang direkomendasikan.
5. Batas retensi backup dan target pemulihan produksi (RPO/RTO).
6. Model bisnis setelah MVP; subscription tidak termasuk scope awal.
7. Pemilihan penyedia hosting/API/database berdasarkan biaya, lokasi data, aksesibilitas, backup, dan persyaratan hukum.

## 16. Referensi Kebijakan Eksternal

Referensi berikut adalah sumber resmi untuk checklist distribusi dan operasional. Persyaratan dapat berubah; periksa kembali sebelum rilis.

1. Google Play Console Help — Account deletion requirements: https://support.google.com/googleplay/android-developer/answer/13327111
2. Google Play Console Help — Data safety form: https://support.google.com/googleplay/android-developer/answer/10787469
3. Apple Developer — Offering account deletion in your app: https://developer.apple.com/support/offering-account-deletion-in-your-app/
4. Apple App Store Connect — App privacy: https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy
5. Komdigi — Kriteria pendaftaran PSE Lingkup Privat: https://pse.komdigi.go.id/panduan/kriteria-pendaftaran-pse-lingkup-privat
6. Komdigi — Informasi pendaftaran PSE Lingkup Privat: https://pse.komdigi.go.id/tentang-kami

---

**Prinsip penutup:** bangun MVP yang sempit tetapi benar: multi-user isolation, ledger append-only, saldo terkini yang diperbarui secara atomik, transfer idempoten, histori yang dapat ditelusuri, serta proses privasi yang layak produksi. Fitur dan animasi tambahan tidak boleh mengorbankan prinsip tersebut.
