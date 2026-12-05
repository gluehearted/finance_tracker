# KucingKeuangan · Design

Spesifikasi redesign untuk Android dan macOS. Basis integrasi Git `61bea20` di `main`, 5 Desember 2026. Commit performa `e1c15b3` sudah masuk lewat PR #4. Nama maskot **Kosi**. Dokumen ini menetapkan desain yang akan diimplementasikan. Demo gerak Kosi berjalan sendiri di browser dengan skenario simulasi.

## 1. Tujuan dan batas perubahan

- Di Samsung Galaxy S20 FE, pengguna bisa membaca saldo dan membuka pencatatan yang sesuai dari Beranda dengan satu sentuhan.
- Gunakan navy untuk struktur, teal untuk aksi utama dan pemasukan, coral untuk pengeluaran, serta gold untuk **+ Catat**, peringatan, dan koin Kosi.
- Tempatkan seluruh fitur yang tersedia saat ini di navigasi baru. Pakai ulang validasi, callback, model, penyimpanan aman, serta alur request yang sudah ada.
- Ruang implementasi redesign mencakup presentasi, aset Flutter, dan pengikatan state ke layar. Gunakan kontrak REST `/api/v1`, aturan ledger, penyimpanan sesi, dan mekanisme sinkronisasi dari basis tersebut.
- Target utama rilis visual pertama adalah Android. macOS mengadopsi token visual yang sama dan menggunakan shell desktop serta shortcut ⌘N yang ada. Light mode masuk tahap pertama. Dark mode masuk tahap berikutnya setelah semua layar dan status memiliki pemetaan lengkap.

## 2. System design

### 2.1 Arsitektur yang dipakai

```mermaid
flowchart TD
  A["Flutter Android · S20 FE"] --> B["UI Flutter adaptif"]
  M["Flutter macOS"] --> B
  B --> C["Riverpod · AppController"]
  C --> D["Dio · ApiClient"]
  D <--> E["SecureVault · sesi dan pending"]
  D -->|"REST HTTPS /api/v1"| F["Go Gin · middleware dan controllers"]
  F --> G["Services · validasi, transaksi, laporan"]
  G --> H["GORM · PostgreSQL"]
```

| Komponen | Pemilik tanggung jawab | Implikasi desain |
|---|---|---|
| Shell dan layar Flutter | `frontend/lib/main.dart` dan `frontend/lib/features/` | Nav, layout, modal, salinan UI, dan visual Kosi menjadi perubahan utama. Navigasi mobile dan lebar mengakses fitur yang sama. |
| State dan format | `core/state.dart`, `core/models.dart`, `core/widgets.dart` | `AppData` membawa tab aktif, snapshot, `ready`, `loading`, `syncedAt`, `walletsFresh`, dan pending. `AppController` menjaga katalog, filter, cursor, serta deduplikasi. Pakai format IDR dan WIB yang ada. |
| Transport dan sesi | `core/api.dart` | `ApiClient` menangani token Bearer, refresh sesi bersama, secure storage, error, deduplikasi pengiriman klien, dan retry payload yang dibekukan. UI melanjutkan percobaan lewat `retryPending()`. |
| API Go | `backend/routes`, `controllers`, dan `middleware` | Auth menetapkan akun dari sesi aktif. `401` menandai autentikasi gagal. `503 SERVICE_UNAVAILABLE` untuk gangguan sementara saat validasi sesi memberi jalur coba lagi dengan sesi yang sama. |
| Domain dan data | `backend/services`, `models`, dan migrasi SQL | Service dan transaksi database mengatur validasi serta ledger. Saldo, ringkasan, dan histori dari API adalah sumber data aplikasi. |
| Hosting | `render.yaml`, `docs/DEPLOYMENT.md`, `ops/` | Konfigurasi repo mendokumentasikan Go di Render dan PostgreSQL di Supabase. Kedua perangkat memakai URL API yang sama. Konfigurasi ini menggambarkan topologi repo. Status layanan live memerlukan verifikasi terpisah. |

Rilis Flutter menggunakan HTTPS lewat `API_BASE_URL`. Supabase berperan sebagai PostgreSQL di belakang Go. Sesi JWT perangkat aktif diverifikasi di backend, refresh token dirotasi dan disimpan sebagai hash di sisi server, dan logout mencabut sesi perangkat tersebut. Pembatasan akses data per akun berlaku pada jalur backend. Sesi dan percobaan belum terkonfirmasi memakai secure storage klien. Data server tidak digunakan sebagai sumber input untuk animasi selain status tindakan dan jenis transaksi.

### 2.2 Model data dan invariant

| Entitas | Relasi dan fungsi |
|---|---|
| `users` | Akun memiliki dompet, kategori, transaksi, sesi perangkat, ledger, dan receipt. Registrasi terkontrol membuat Tunai dan kategori bawaan dalam satu transaksi. |
| `refresh_sessions` | Banyak sesi per akun. Satu sesi ditautkan ke access token lewat `sid`. |
| `wallets` | Satu dompet utama aktif per akun. Tipe cash, bank, e_wallet, investment, other. IDR integer dan saldo nonnegatif. Saldo tersimpan direkonsiliasi dengan jumlah delta ledger. |
| `categories` | Kategori pemasukan atau pengeluaran milik akun. Kategori sistem dilindungi. Kategori yang diarsipkan tetap terbaca dalam histori. |
| `transactions` | Pemasukan, pengeluaran, transfer, saldo awal, atau pembalikan. Relasi dompet asal/tujuan, kategori opsional sesuai jenis, dan tautan pembalikan. Status posted atau reversed. |
| `ledger_entries` | Delta bertanda per transaksi dan dompet. Transaksi, delta, mutasi saldo, dan receipt terkait dikomit atomik. |
| `mutation_receipts` | Key idempotensi per akun dan fingerprint operasi/payload. Pengulangan yang cocok mengembalikan hasil commit pertama. Konflik key dengan operasi atau payload berbeda menghasilkan 409. |
| `audit_events` | Jejak aksi backend. Event commit finansial disimpan bersama mutasinya. |

- Simpan nominal sebagai integer IDR. Nominal transaksi positif dengan batas server 10¹⁵ rupiah untuk input yang terkait. Biaya admin dan nominal koreksi saldo awal boleh nol sesuai endpoint. Form memakai separator tampilan dengan nilai kirim integer.
- Pemasukan menambah saldo tujuan. Pengeluaran mengurangi saldo asal. Transfer mencatat debit **pokok + biaya** ke dompet asal dan kredit **pokok** ke dompet tujuan. Pokok transfer dikeluarkan dari pemasukan/pengeluaran. Biaya admin masuk pengeluaran dan mengikuti dompet asal.
- Saldo awal menambah saldo dompet dan dikeluarkan dari pemasukan periode. Koreksi menghitung **saldo sekarang + saldo awal pengganti − saldo awal lama**. Contoh saldo sekarang Rp863.000, saldo awal lama Rp800.000, dan pengganti Rp43.000 menghasilkan saldo sekarang Rp106.000. Tampilkan saldo awal lama dan proyeksi hanya jika nilai lama terverifikasi dari data yang sudah tersedia. Saldo terkini berasal dari respons API.
- Pembatalan mencatat pembalikan satu kali dan menautkannya ke transaksi asal. Transfer yang dibatalkan membalik pokok dan biaya sesuai delta asli. **Catat ulang** mengisi draf dan melalui konfirmasi simpan tersendiri.
- Tampilan dan rentang tanggal memakai WIB. Kirim timestamp RFC3339. Hari terakhir pada pemilih tanggal diubah menjadi tengah malam hari berikutnya sebagai batas akhir eksklusif `[mulai, selesai)`. Urutan histori default terbaru dengan ID sebagai tie-breaker.

### 2.3 Simpan, retry, dan sinkronisasi

```mermaid
sequenceDiagram
  participant U as Form Flutter
  participant C as AppController dan ApiClient
  participant G as Go API
  participant D as PostgreSQL
  U->>C: Konfirmasi payload transaksi
  C->>C: Simpan path, payload, timestamp, dan key per akun
  C->>G: POST dengan Idempotency-Key
  G->>D: Lock akun, cek receipt, validasi dan commit atomik
  alt Respons commit diterima
    D-->>G: Hasil transaksi atau receipt
    G-->>C: Respons sukses
    C-->>U: Hasil simpan terkonfirmasi
    U->>U: Feedback sukses sekali sesuai jenis
    opt Penyegaran latar
      C->>G: Muat ulang data tab aktif
      C-->>U: Snapshot terbaru atau status penyegaran gagal
    end
  else Timeout atau kegagalan ambigu
    C-->>U: Simpanan belum terkonfirmasi
    U->>C: Coba lagi melalui retryPending
    C->>G: Kirim ulang operasi dan key yang sama
  else Penolakan definitif
    G-->>C: Error validasi atau konflik
    C-->>U: Tampilkan error dan pertahankan draf
  end
```

| Keadaan | Data yang dipakai | Tampilan |
|---|---|---|
| Pertama dibuka | `booting`, `ready`, dan snapshot yang tersedia | Tampilkan layar masuk bila sesi kosong. Saat tab pertama dimuat, beri skeleton atau placeholder tetap untuk bagian yang menunggu. Tampilkan Rp0 setelah respons mengonfirmasi saldo nol. |
| Memperbarui data | `loading` dengan snapshot sebelumnya | Pertahankan konten dan posisi scroll saat polling. Perubahan filter atau perpindahan halaman Riwayat menampilkan placeholder untuk hasil pilihan baru. |
| Simpan sedang diproses | Status form dan pengunci `ApiClient` | **Menyimpan…**, satu tindakan, tombol dan payload terkunci. |
| Commit terkonfirmasi | Hasil sukses `AppController.mutate()` pada akun aktif | Feedback Kosi untuk tiga jenis transaksi utama. Jika refresh gagal, tampilkan **Tersimpan** bersama status **Data terakhir diperbarui …**. |
| Hasil belum terkonfirmasi | Pending yang dimiliki akun aktif | Pesan pending, **Coba lagi**, isian asli tetap terkunci. Setelah restart, pulihkan bila sesi akun masih dapat digunakan. |
| Gagal definitif | Error API tanpa pending | Tampilkan pesan untuk ditindaklanjuti. Pertahankan input pada form yang masih aktif. |
| Refresh gagal | Error bagian aktif, `syncedAt` data utama tab, dan `walletsFresh` | Pertahankan snapshot yang sudah ada dengan waktu pembaruan terakhir. Tawarkan **Muat ulang**. Form Catat mengikuti kesiapan saldo dompet. Jika saldo perlu disegarkan, tampilkan status dan aksi coba lagi pada form. |
| Sesi berakhir/keluar | `AppController.expire/logout` dan `ApiClient.clear()` | Kembali ke login dan lepas tampilan akun lama. Jika ada percobaan yang tidak bisa dikonfirmasi setelah sesi dibersihkan, minta periksa Riwayat saat masuk kembali sebelum mencatat ulang. |

`AppController.mutate()` mengonfirmasi simpan setelah menerima respons server dan memperbarui tab aktif secara asinkron. Snapshot saldo bisa masih lama selama penyegaran. Jika penyegaran gagal setelah commit, tampilkan **Tersimpan** dan status pembaruan saldo secara terpisah. Gunakan satu efek Kosi untuk hasil tindakan lokal yang terkonfirmasi, termasuk retry yang berhasil. Polling, buka tab, login, dan perubahan dari perangkat lain hanya memperbarui data.

### 2.4 Pemuatan data per tab

Polling berjalan setiap **15 detik** saat aplikasi aktif. `AppController` menggabungkan request yang sama dan memeriksa generasi akun serta filter sebelum menerapkan hasil atau error. `syncedAt` mengikuti snapshot utama tab aktif. Pada Beranda, timestamp ini berasal dari ringkasan.

| Permukaan | Pemuatan normal | Implikasi desain |
|---|---|---|
| Beranda | Dompet, ringkasan periode, dan lima transaksi terbaru | Siklus Beranda hangat memakai tiga GET. Gunakan snapshot yang sudah tersedia saat bagian lain menyusul. |
| Dompet | Daftar dompet, termasuk arsip | Pembaruan saldo memakai daftar yang sama. Buka rincian sesuai aksi pengguna. |
| Riwayat | Satu halaman transaksi dengan filter aktif. Dompet dan kategori dimuat jika katalog kosong atau usang. | Gunakan `has_more` untuk tombol berikutnya dan tumpukan cursor untuk kembali. Perubahan filter, refresh manual, dan resume mengembalikan halaman ke awal. Polling biasa menyegarkan halaman aktif. |
| Laporan | Breakdown kategori sesuai periode dan dompet. Katalog dompet diambil bila perlu. | Menampilkan hasil filter saat ini dan status memuat atau gagal setempat. |
| Catat dan kategori | Katalog kategori per akun berlaku satu menit. Catat juga menyegarkan dompet bila snapshot belum siap atau berusia ≥15 detik. | Buka Catat melalui `prepareTransaction()`. Beri status memuat bila data form belum siap. Perubahan kategori lokal menginvalidasi katalog dan tampilan yang memakainya. |

Pergantian akun membersihkan snapshot dan cursor. Refresh manual serta resume menyegarkan tab aktif dan katalog pendukung. Setelah mutasi finansial terkonfirmasi, data terdampak diinvalidasi dan tab aktif disegarkan. Bagian di tab lain dimuat saat dibuka. Kedua perangkat membaca data dari API yang sama.

## 3. Pemetaan fitur dan kontrak

Endpoint pada tabel relatif terhadap `/api/v1`. Fungsi existing disebut agar pemindahan UI bisa dicek terhadap jalur sebenarnya.

| Area | Kemampuan dan lokasi setelah redesign | Integrasi yang dipakai |
|---|---|---|
| Akun | Login, daftar dengan undangan, pemulihan sesi, dan keluar dari perangkat ini. Pengelolaan nama di Profil. | `AuthScreen`, `AppController.login/restore/logout`, `/auth/register`, `/auth/login`, `/auth/refresh`, `/auth/logout`, GET/PATCH `/users/me`. Pemulihan operator tetap jalur ops. |
| Beranda | Saldo aktif, rincian per dompet, periode, pemasukan, pengeluaran, biaya admin, arus kas bersih, dan lima pencatatan terbaru. | `AppData.summary/wallets/recent`, GET `/dashboard/summary`, `/wallets?include_archived=true`, dan `/transactions/recent?limit=5`. Backend lama memakai fallback yang sudah ada di `AppController` saat route belum tersedia. |
| Catat | Pemasukan dan pengeluaran dengan nominal, dompet, kategori, waktu, dan catatan. Transfer dengan asal, tujuan, biaya, catatan, waktu, dan pratinjau dampak saldo. | `openTransaction`, `prepareTransaction`, `TransactionForm`, `AppController.mutate`, POST `/transactions` dan `/transactions/transfer`. |
| Dompet | Tambah, ubah, jadikan utama, arsipkan, aktifkan kembali, hapus permanen bila memenuhi syarat, dan koreksi saldo awal. Pisahkan daftar aktif dan arsip. | `WalletsScreen`, `WalletForm`, `OpeningBalanceForm`, GET/POST `/wallets`, PATCH/DELETE `/wallets/:id`, POST `/wallets/:id/{archive,restore,opening-balance}`. GET `/wallets/:id` tetap tersedia sebagai kontrak backend. |
| Riwayat | Filter jenis/dompet/kategori/tanggal, navigasi berikutnya dan sebelumnya, detail, biaya, status, pembatalan, dan catat ulang. | `HistoryScreen`, `TransactionDetail`, `HistoryFilter`, GET `/transactions?pagination=cursor`, GET `/transactions/:id`, dan POST `/transactions/:id/reverse`. Mode lama membaca metadata halaman bernomor saat responsnya memakai format legacy. |
| Laporan | Pilih periode dan dompet pengeluaran. Donat dan daftar kategori berisi nominal, persentase, dan jumlah pencatatan. | `ReportsScreen`, `PeriodPicker`, `AppController.setFilters`, GET `/reports/category-breakdown`. Laporan berfilter dompet memakai total dari respons laporan. Pengeluaran dan biaya transfer dikaitkan ke dompet asal. |
| Profil dan kategori | Ubah nama, samarkan saldo perangkat, buat/ubah/arsip kategori, cek status sinkronisasi, keluar. | `SettingsScreen`, `CategoriesScreen`, GET/POST `/categories`, PATCH `/categories/:id`, POST `/categories/:id/archive`, `toggleHidden()`, PATCH `/users/me`. GET `/categories/:id` tersedia sebagai kontrak backend. |
| Ekspor | Pilih rentang tanggal WIB, tampilkan **Menyiapkan CSV…**, lalu buka Share di Android atau Save di macOS. Biarkan pengguna memilih rentang lebih pendek jika ekspor melampaui batas 512 MiB. | `SettingsScreen`, POST `/users/me/export`, `ResponseType.stream` ke file sementara, `SharePlus` dan `file_selector`. Bersihkan file sementara setelah alur selesai. |
| Operasi | Health, readiness, rekonsiliasi, migrasi, backup dan restore. | GET `/health`, `/ready`, `/reports/reconciliation`, perintah operator dan `ops/`. Dokumentasi operasional mengikuti repo. |

Item ringkas Beranda dan Riwayat memuat nominal, biaya, waktu, status, serta ID dan nama relasi yang dibutuhkan daftar. Satu ketukan memuat detail lengkap untuk catatan, tautan pembalikan, dan **Catat ulang**. Cursor hanya berlaku untuk kombinasi filter dan urutan terbaru yang memintanya. Ada halaman berikutnya bila `has_more=true`; angka halaman boleh ditampilkan sebagai posisi lokal ketika total halaman tidak tersedia.

Receipt diperlukan oleh POST buat dompet, transaksi, transfer, pembatalan, dan koreksi saldo awal. Jalur `metadata()` untuk pembaruan profil, kategori, serta aksi pengelolaan dompet yang memang sudah menggunakannya. Kemampuan yang hanya tercantum di PRD lama atau hanya tersedia lewat API, seperti impor CSV, recurring, lampiran, dan offline penuh, berada di luar alur UI rilis redesign ini.

## 4. Design system

### 4.1 Token warna

| Peran | Light | Dark | Pemakaian |
|---|---|---|---|
| Canvas | `#F6F8FB` | `#101521` | Latar layar |
| Surface | `#FFFFFF` | `#191F2E` | Kartu, sheet, field |
| Teks utama | `#19223A` | `#F2F5FC` | Judul, nominal, label |
| Teks sekunder | `#52617A` | `#ABB8CD` | Metadata dan petunjuk |
| Kartu saldo / teks | `#232C54` / `#FFFFFF` | `#263359` / `#F2F5FC` | Kartu utama Beranda |
| Tombol utama / teks | `#176B5A` / `#FFFFFF` | `#8FDFC5` / `#10281F` | Simpan, konfirmasi positif |
| Gold / teks | `#F6C65B` / `#322308` | `#F6C65B` / `#322308` | Tombol + Catat dan koin |
| Pemasukan teks / latar | `#166451` / `#E7F5EF` | `#A0E7CD` / `#17342D` | Ikon panah masuk dan tanda + |
| Pengeluaran teks / latar | `#A33D36` / `#FCECE9` | `#FFC1B8` / `#43272A` | Ikon panah keluar, tanda −, error |
| Transfer teks / latar | `#28478F` / `#EAF0FF` | `#BED0FF` / `#273652` | Ikon ⇄ dan label dompet asal → tujuan |
| Pending teks / latar | `#74500C` / `#FFF2D5` | `#FFD783` / `#403217` | Status belum terkonfirmasi |
| Border kontrol | `#74819B` | `#8191AA` | Batas field dan kontrol yang perlu terlihat |
| Fokus | `#315BB4` | `#9FC1FF` | Ring fokus keyboard |

Target teks normal ≥4,5:1 dan pembeda kontrol penting ≥3:1 terhadap warna yang bersisian. Rasio dihitung dari hex sRGB. Kartu saldo 13,46:1 light dan 11,32:1 dark. Teal CTA 6,39:1 light dan 10,06:1 dark. Teks pengeluaran 5,59:1 light dan 8,69:1 dark. Border kontrol pada surface 3,92:1 light dan 5,14:1 dark. Uji ulang semua pasangan aktual, termasuk fokus, disabled, pressed, overlay, dan skala teks. [WCAG 2.2 · Contrast Minimum](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum) · [WCAG 2.2 · Use of Color](https://www.w3.org/WAI/WCAG22/Understanding/use-of-color) · [WCAG 2.2 · Non-text Contrast](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast)

### 4.2 Tipografi dan layout

| Elemen | Spesifikasi |
|---|---|
| Font | Font sistem dengan gaya angka tabular untuk nominal. Pakai format IDR yang ada. |
| Hirarki | Judul layar 24/30 sp, judul bagian 18/24, isi 14/20, metadata 12/16, nominal utama mulai 32/38. Kelola wrapping dan tinggi konten saat skala sistem naik. |
| Jarak | 4, 8, 12, 16, 24, 32 dp. Padding halaman 16 dp pada mobile. Antarbagian umumnya 24 dp. |
| Bentuk | Field dan chip 12 dp, kartu 16 dp, kartu saldo dan sheet 24 dp. Gunakan elevasi rendah dan batas yang cukup terlihat. |
| Mobile | Uji 320, 360 dan 390 dp. Bottom navigation memakai safe area. Sheet modal bisa digulir, menyesuaikan keyboard, dan memprioritaskan nominal serta tombol utama. |
| Desktop | Pertahankan rail dari 900 logical px sebagai titik awal. Gunakan dialog terpusat, tab order, Esc/Kembali yang aman, dan shortcut ⌘N. |
| Aksesibilitas | Target sentuh ≥48 dp dan focus indicator jelas. TalkBack/VoiceOver membacakan arah transaksi, nominal, status, label tombol ikon, dan kondisi saldo disamarkan. Maskot dekoratif dikecualikan dari semantik. |

Gunakan `+Rp…` dengan label **Pemasukan** dan `−Rp…` dengan label **Pengeluaran**. Transfer di histori memakai ikon, label, pokok, dan asal → tujuan. Detail transfer menampilkan debit/kredit dan biaya terpisah. Pakai label **Dibatalkan** untuk data reversed, dan **Saldo awal** untuk pembukuan awal. Grafik menyertakan daftar kategori, nominal, dan persentase yang bisa dibaca tanpa membedakan warna.

### 4.3 Komponen dan tata urutan layar

| Layar | Komponen dan alur |
|---|---|
| Login/daftar | Identitas aplikasi, field berlabel, toggle kata sandi, bantuan undangan pada jalur daftar, error inline, dan tombol masuk. Kosi dapat tampil statis dalam ruang kosong yang tersedia. |
| Beranda | Header Profil → kartu saldo dengan tombol samarkan → aksi cepat tiga jenis → ringkasan periode → saldo per dompet dan pencatatan terbaru. Kosi di sudut kartu dengan ruang aman dari nominal. Saat lebar terbatas atau teks diperbesar, pindahkan maskot ke posisi yang tidak mengganggu angka. |
| Catat | Jenis → nominal → dompet dan kategori, atau pasangan asal/tujuan → rincian biaya/waktu/catatan → tinjau → simpan. Keyboard numerik, validasi inline, dan fokus ke field yang perlu dibetulkan. |
| Dompet | Baris ikonik per tipe, nominal, label utama/arsip, dan menu tindakan. Konfirmasi operasi sensitif menampilkan nama dompet, dampak, dan tombol tindakan eksplisit. |
| Riwayat | Ringkasan filter → daftar per tanggal → **Sebelumnya** dan **Berikutnya**. Tampilkan keadaan kosong setelah respons sukses. Buka catatan dan hubungan pembalikan dari detail. |
| Laporan | Periode dan dompet → total kategori → grafik donat dan daftar → keterangan fee, transfer, dan saldo awal. Tampilkan arus kas sebagai ringkasan global Beranda agar konteks filter dompet tetap jelas. |
| Profil | Nama dan alias → privasi tampilan → kategori → CSV → status sinkronisasi → keluar perangkat. Saat saldo disamarkan, nominal yang dilindungi ikut tersamar di label semantik. Ekspor menunggu file siap sebelum menampilkan dialog sistem. |

Di mobile, empat destinasi tetap Beranda, Dompet, Riwayat, dan Laporan. **+ Catat** adalah tindakan modal di tengah, sehingga tidak mengubah tab aktif. Tombol profil tetap mudah ditemukan. Saat dialog ditutup, kembalikan fokus ke pemicu yang sesuai. Satu komponen status untuk memuat, kosong, gagal, dan pending mengurangi perbedaan pesan antarlayar.

## 5. Motion design Kosi

Karakter Kosi mengikuti ilustrasi referensi kucing tabby oranye dengan satu mata mengedip, telapak terangkat, ekor melengkung, dompet hijau, dan koin emas. Demo menggunakan versi transparan yang disiapkan dari referensi. Gerakan tahap awal memakai transformasi satu ilustrasi dan elemen koin terpisah.

| Klip | Durasi demo | Gerakan | Pemicu Flutter yang dirancang |
|---|---:|---|---|
| Sapa Beranda | 820 ms | Badan sedikit naik dan miring, garis sapaan mengikuti area telapak. | Sekali pada kemunculan pertama Beranda dalam sesi aktif. |
| Pemasukan tercatat | 700 ms | Kosi melompat kecil. Koin jatuh menuju mulut dompet dan menghilang. | Operasi pemasukan pada akun aktif berhasil disimpan. |
| Pengeluaran tercatat | 540 ms | Kosi mengangguk pendek. Koin bergerak keluar dari dompet tanpa selebrasi. | Operasi pengeluaran berhasil disimpan. |
| Transfer tercatat | 760 ms | Kosi bergoyang ringan mengikuti koin yang melintas dari dompet asal ke tujuan. | Operasi transfer berhasil disimpan. |
| Belum terkonfirmasi | 650 ms | Kosi diam dengan ikon jam. Ikon berdenyut sekali untuk menunjukkan status menunggu. | API melaporkan hasil ambigu dan ada percobaan pending. Tindakan **Coba lagi** tetap terlihat. |

Setiap klip adalah feedback sekali jalan. Ikuti preferensi pengurangan gerak di sistem, tampilkan pose diam dan pertahankan teks status. Efek diputar setelah hasil yang relevan tersedia, terputus saat layar ditutup atau akun berganti, dan tidak menunda tombol **Selesai**. Efek transaksi hanya diputar pada hasil lokal yang relevan. Jika retry berhasil tetapi jenis operasi tidak diketahui pada layar aktif, berikan teks konfirmasi generik. Kesalahan definitif memakai pesan dan tindakan yang jelas. Gunakan `AnimationController`, `Transform` dan aset lokal. Independensi telapak, kepala, mata, dan ekor masuk penghalusan setelah aset per bagian tersedia. [Flutter · disableAnimationsOf](https://api.flutter.dev/flutter/widgets/MediaQuery/disableAnimationsOf.html)

## 6. Tahapan dan penerimaan

| Tahap | Deliverable | Kriteria masuk tahap berikutnya |
|---|---|---|
| 0 · Spesifikasi dan motion | Dokumen ini, roadmap, dan lima klip Kosi dalam demo mandiri. | Palet, urutan layar, keterjangkauan fungsi, dan gerak bisa ditinjau. Demo tidak memakai akun atau API. |
| 1 · Foundation | Token warna/tipe/jarak, komponen saldo/nominal/status, shell Android, Beranda, dan akses ke semua fitur lama. | Saldo benar, fitur dapat dijangkau, layout sempit dan lebar bekerja, ⌘N membuka Catat, dan trace Beranda hangat mencatat tiga GET. |
| 2 · Catat dan Kosi | Sheet mobile, review transfer, pemetaan status, empat feedback utama dan pending cue. Desktop menggunakan dialog. | Sukses ditampilkan ketika commit terkonfirmasi, termasuk ketika penyegaran tertunda atau gagal. Retry mengirim key dan payload yang sama. |
| 3 · Layar pendukung | Dompet, Riwayat, Laporan, Profil, Kategori, ekspor. | Semua aksi lama terjangkau. Saldo awal, fee, cursor, filter, status, dan ekspor CSV bertahap sesuai data backend. |
| 4 · Polesan dan verifikasi | Dark mode konsisten, aksesibilitas, performa, pengujian perangkat. | Satu rangkaian regresi selesai pada build Flutter dan perangkat target dengan akun uji. Penghalusan rig bisa dilakukan setelah versi gerak awal stabil. |

| Skenario uji | Hasil yang diharapkan |
|---|---|
| Akun dummy dan perangkat ganda | Samsung dan Mac masuk dengan akun sama. Hasil simpan muncul di perangkat kedua setelah refresh atau polling saat aktif dan API sehat. Logout satu perangkat tidak mencabut perangkat lain. |
| Pencatatan dan fee | Pemasukan/pengeluaran mengubah saldo dan ringkasan dengan benar. Transfer tanpa fee tidak mengubah total saldo aktif. Transfer dengan fee mengurangi total sebesar fee. |
| Koreksi Tunai | Uji saldo awal lama, saldo awal pengganti nol/non-nol, dan transaksi lanjutan. Setelah konfirmasi, saldo kini mengikuti delta backend dan pemasukan periode konsisten. |
| Retry dan konkurensi | Double tap, koneksi putus, pending setelah restart, penolakan validasi, dan commit diikuti refresh gagal. Satu operasi finansial terkonfirmasi, draf tetap sesuai status, tanpa animasi duplikat. |
| Permintaan data | Beranda hangat hanya meminta dompet, ringkasan, dan recent. Laporan dan Riwayat mengambil data saat tab aktif. Respons sukses maupun error dari filter atau akun lama diabaikan. |
| Histori dan laporan | Uji cursor berikutnya/sebelumnya dan transaksi dengan timestamp sama. Perubahan filter dan refresh manual kembali ke awal. Buka detail lengkap dari daftar ringkas. Cocokkan tanggal WIB, pembatalan, biaya, arus kas, dan laporan per dompet. |
| Sesi dan gangguan sementara | `503` pada refresh mempertahankan sesi dan memberi jalur coba lagi. Sesi tidak sah mengikuti refresh token atau login ulang. |
| Profil, kategori, dan ekspor | Privasi saldo, rename, kategori arsip, invalidasi katalog, share sheet Android, simpan atau batal Save di macOS, serta ekspor besar atau gagal. |
| Aksesibilitas dan ukuran | TalkBack/VoiceOver, reduced motion, keyboard, skala teks besar, angka panjang, fokus, dan layout 320–390 dp serta macOS ≥900 dp. |

Jalankan `flutter analyze`, `flutter test`, dan `frontend/integration_test/prd_flow_test.dart` pada lingkungan uji yang sudah disiapkan. Jalur GUI lintas perangkat membutuhkan akun uji dan backend uji. Gunakan staging yang sudah menjalankan migrasi indeks `00005` dan mengembalikan status 200 dari `/api/v1/ready`. Tetapkan trace request dan hasil pengujian PR #4 sebagai baseline. Angka performa dari fixture lokal dipakai untuk membandingkan perubahan, sedangkan latensi HTTPS dan sinkronisasi Samsung/macOS diverifikasi di staging.

### Rujukan proyek

[Rencana optimasi backend](./BACKEND_PERFORMANCE_PLAN.md) memuat hasil benchmark dan urutan rilis. [Kontrak API](./API_CONTRACTS.md), [alur kerja Flutter](./FRONTEND_WORKFLOW.md), dan [panduan deploy](./DEPLOYMENT.md) memuat rincian integrasi. [PR #4](https://github.com/gluehearted/finance_tracker/pull/4) menjadi basis pengujian sebelum redesign.

`docs/API_CONTRACTS.md`, `docs/IMPLEMENTATION_AUDIT.md`, `docs/DEPLOYMENT.md`, `backend/routes/routes.go`, `backend/services/atomic.go`, `backend/services/wallet_service.go`, `frontend/lib/core/state.dart`, dan `frontend/lib/core/api.dart`.
