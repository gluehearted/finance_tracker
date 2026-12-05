# KucingKeuangan · Design

Spesifikasi redesign untuk Android dan macOS. Basis implementasi Git `331de0d`, 5 Desember 2026. Nama maskot **Kosi**. Dokumen ini menetapkan desain yang akan diimplementasikan. Demo gerak Kosi berjalan sendiri di browser dengan skenario simulasi.

## 1. Tujuan dan batas perubahan

- Di Samsung Galaxy S20 FE, pengguna bisa membaca saldo dan membuka pencatatan yang sesuai dari Beranda dengan satu sentuhan.
- Gunakan navy untuk struktur, teal untuk aksi utama dan pemasukan, coral untuk pengeluaran, serta gold untuk **+ Catat**, peringatan, dan koin Kosi.
- Tempatkan seluruh fitur yang tersedia saat ini di navigasi baru. Pakai ulang validasi, callback, model, penyimpanan aman, serta alur request yang sudah ada.
- Ruang perubahan implementasi adalah presentasi dan aset Flutter. Go, skema dan migrasi PostgreSQL, kontrak REST `/api/v1`, aturan pembukuan, mekanisme login, penyimpanan sesi, dan alur sinkronisasi memakai implementasi yang ada.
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
| State dan format | `core/state.dart`, `core/models.dart`, `core/widgets.dart` | `AppData` berisi profil, ringkasan, laporan, histori, dompet, kategori, timestamp sync, penyamaran, dan pending. Pakai format IDR dan WIB yang ada. |
| Transport dan sesi | `core/api.dart` | `ApiClient` menangani token Bearer, refresh sesi bersama, secure storage, error, deduplikasi pengiriman klien, dan retry payload yang dibekukan. UI melanjutkan percobaan lewat `retryPending()`. |
| API Go | `backend/routes`, `controllers`, dan `middleware` | Auth menetapkan akun dari sesi aktif. Resource UUID, request ID, status/error, dan otorisasi tetap mengikuti kontrak. |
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
    C->>G: Refresh ringkasan, dompet, laporan, dan histori
    C-->>U: Hasil simpan dan status refresh
    U->>U: Feedback sukses sekali sesuai jenis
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
| Pertama dibuka | `booting` dan hasil refresh pertama | Skeleton tetap pada area saldo, atau layar masuk jika sesi kosong. Tampilkan Rp0 setelah server benar-benar mengembalikan saldo nol. |
| Memperbarui data | `loading` dengan snapshot lama | Pertahankan konten, scroll, dan filter. Tampilkan indikator kecil. |
| Simpan sedang diproses | Status form dan pengunci `ApiClient` | **Menyimpan…**, satu tindakan, tombol dan payload terkunci. |
| Commit terkonfirmasi | Hasil sukses `AppController.mutate()` pada akun aktif | Feedback Kosi untuk tiga jenis transaksi utama. Jika refresh gagal, tampilkan **Tersimpan** bersama status **Data terakhir diperbarui …**. |
| Hasil belum terkonfirmasi | Pending yang dimiliki akun aktif | Pesan pending, **Coba lagi**, isian asli tetap terkunci. Setelah restart, pulihkan bila sesi akun masih dapat digunakan. |
| Gagal definitif | Error API tanpa pending | Tampilkan pesan untuk ditindaklanjuti. Pertahankan input pada form yang masih aktif. |
| Refresh gagal | `online=false`, `syncedAt` terakhir jika ada | Bedakan snapshot lama dari data baru. Aksi finansial baru mengikuti pengunci offline yang sudah berlaku. |
| Sesi berakhir/keluar | `AppController.expire/logout` dan `ApiClient.clear()` | Kembali ke login dan lepas tampilan akun lama. Jika ada percobaan yang tidak bisa dikonfirmasi setelah sesi dibersihkan, minta periksa Riwayat saat masuk kembali sebelum mencatat ulang. |

Sinkronisasi memakai polling **15 detik ketika aplikasi aktif** dan refresh saat resume, pindah layar, tindakan manual, dan setelah mutasi. `AppController` menggabungkan fetch yang berjalan dan memeriksa akun/filter sebelum menerapkan hasil sukses. Mac dan Samsung membaca perubahan dari backend yang sama. Kosi dipicu hasil tindakan pengguna saat ini. Refresh, login kembali, perubahan filter, dan transaksi yang masuk dari perangkat lain tidak memicu efek sukses.

## 3. Pemetaan fitur dan kontrak

Endpoint pada tabel relatif terhadap `/api/v1`. Fungsi existing disebut agar pemindahan UI bisa dicek terhadap jalur sebenarnya.

| Area | Kemampuan dan lokasi setelah redesign | Integrasi yang dipakai |
|---|---|---|
| Akun | Login, daftar dengan undangan, pemulihan sesi, dan keluar dari perangkat ini. Pengelolaan nama di Profil. | `AuthScreen`, `AppController.login/restore/logout`, `/auth/register`, `/auth/login`, `/auth/refresh`, `/auth/logout`, GET/PATCH `/users/me`. Pemulihan operator tetap jalur ops. |
| Beranda | Saldo aktif, rincian per dompet, periode, pemasukan, pengeluaran, biaya admin, arus kas bersih, dan lima pencatatan terbaru. | `AppData.summary/wallets/recent`, GET `/dashboard/summary`, `/wallets?include_archived=true`, `/transactions?limit=5`. |
| Catat | Pemasukan dan pengeluaran dengan nominal, dompet, kategori, waktu, dan catatan. Transfer dengan asal, tujuan, biaya, catatan, waktu, dan pratinjau dampak saldo. | `openTransaction`, `TransactionForm`, `AppController.mutate`, POST `/transactions` dan `/transactions/transfer`. |
| Dompet | Tambah, ubah, jadikan utama, arsipkan, aktifkan kembali, hapus permanen bila memenuhi syarat, dan koreksi saldo awal. Pisahkan daftar aktif dan arsip. | `WalletsScreen`, `WalletForm`, `OpeningBalanceForm`, GET/POST `/wallets`, PATCH/DELETE `/wallets/:id`, POST `/wallets/:id/{archive,restore,opening-balance}`. GET `/wallets/:id` tetap tersedia sebagai kontrak backend. |
| Riwayat | Filter jenis/dompet/kategori/tanggal, pagination, detail, status, biaya, tautan pembalikan, batalkan, dan catat ulang. | `HistoryScreen`, `TransactionDetail`, `HistoryFilter`, GET `/transactions`, GET `/transactions/:id`, POST `/transactions/:id/reverse`. Pertahankan filter yang sudah ada di UI. |
| Laporan | Pilih periode dan dompet pengeluaran. Donat dan daftar kategori berisi nominal, persentase, dan jumlah pencatatan. | `ReportsScreen`, `PeriodPicker`, `AppController.setFilters`, GET `/reports/category-breakdown`. Laporan berfilter dompet memakai total dari respons laporan. |
| Profil dan kategori | Ubah nama, samarkan saldo perangkat, buat/ubah/arsip kategori, cek status sinkronisasi, keluar. | `SettingsScreen`, `CategoriesScreen`, GET/POST `/categories`, PATCH `/categories/:id`, POST `/categories/:id/archive`, `toggleHidden()`, PATCH `/users/me`. GET `/categories/:id` tersedia sebagai kontrak backend. |
| Ekspor | Pilih rentang tanggal WIB. Bagikan/simpan lewat sistem Android dan pemilih file macOS. | `SettingsScreen`, POST `/users/me/export`, respons bytes CSV, `SharePlus` dan `file_selector`. |
| Operasi | Health, readiness, rekonsiliasi, migrasi, backup dan restore. | GET `/health`, `/ready`, `/reports/reconciliation`, perintah operator dan `ops/`. Dokumentasi operasional mengikuti repo. |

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
| Riwayat | Ringkasan filter aktif → filter → daftar per tanggal → pagination. Detail mencantumkan hubungan pembalikan sesuai data. Tampilkan keadaan kosong sesuai filter. |
| Laporan | Periode dan dompet → total kategori → grafik donat dan daftar → keterangan fee, transfer, dan saldo awal. Tampilkan arus kas sebagai ringkasan global Beranda agar konteks filter dompet tetap jelas. |
| Profil | Nama dan alias → privasi tampilan → kategori → CSV → status sinkronisasi → keluar perangkat. Saat saldo disamarkan, nominal yang sudah dilindungi tetap tersamar termasuk label semantik. |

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
| 1 · Foundation | Token warna/tipe/jarak, komponen saldo/nominal/status, shell Android, Beranda, dan akses ke semua fitur lama. | Saldo benar, halaman lama tetap dapat dijangkau, layout sempit dan lebar bekerja, ⌘N masih membuka Catat. |
| 2 · Catat dan Kosi | Sheet mobile, review transfer, pemetaan status, empat feedback utama dan pending cue. Desktop menggunakan dialog. | Pemasukan, pengeluaran, transfer, retry, dan pembatalan mengikuti alur existing. Berhasil hanya setelah commit terkonfirmasi. |
| 3 · Layar pendukung | Dompet, Riwayat, Laporan, Profil, Kategori, ekspor. | Semua aksi lama terjangkau. Saldo awal, fee, pagination, filter, status, dan CSV cocok dengan data backend. |
| 4 · Polesan dan verifikasi | Dark mode konsisten, aksesibilitas, performa, pengujian perangkat. | Satu rangkaian regresi selesai pada build Flutter dan perangkat target dengan akun uji. Penghalusan rig bisa dilakukan setelah versi gerak awal stabil. |

| Skenario uji | Hasil yang diharapkan |
|---|---|
| Akun dummy dan perangkat ganda | Samsung dan Mac masuk dengan akun sama. Hasil simpan muncul di perangkat kedua setelah refresh atau polling saat aktif dan API sehat. Logout satu perangkat tidak mencabut perangkat lain. |
| Pencatatan dan fee | Pemasukan/pengeluaran mengubah saldo dan ringkasan dengan benar. Transfer tanpa fee tidak mengubah total saldo aktif. Transfer dengan fee mengurangi total sebesar fee. |
| Koreksi Tunai | Uji saldo awal lama, saldo awal pengganti nol/non-nol, dan transaksi lanjutan. Setelah konfirmasi, saldo kini mengikuti delta backend dan pemasukan periode konsisten. |
| Retry dan konkurensi | Double tap, koneksi putus, pending setelah restart, penolakan validasi, dan commit diikuti refresh gagal. Satu operasi finansial terkonfirmasi, draf tetap sesuai status, tanpa animasi duplikat. |
| Histori dan laporan | Filter/pagination dan tanggal WIB di batas hari/bulan. Status pembatalan, link detail, biaya, arus kas, dan laporan per dompet sesuai respons masing-masing. |
| Profil, kategori, dan ekspor | Privasi saldo, rename, kategori arsip, share sheet Android, simpan CSV macOS, dan keluar. |
| Aksesibilitas dan ukuran | TalkBack/VoiceOver, reduced motion, keyboard, skala teks besar, angka panjang, fokus, dan layout 320–390 dp serta macOS ≥900 dp. |

Jalankan `flutter analyze`, `flutter test`, dan `frontend/integration_test/prd_flow_test.dart` pada lingkungan uji yang sudah disiapkan. Jalur GUI lintas perangkat membutuhkan akun uji dan backend uji. Gunakan hasil audit implementasi repo sebagai baseline historis. Dokumen dan demo ini adalah rancangan sebelum perubahan Flutter.

### Rujukan proyek

[Rencana optimasi backend](./BACKEND_PERFORMANCE_PLAN.md) memuat hasil benchmark, urutan perubahan API dan refresh, serta kriteria uji sebelum rollout.

`docs/API_CONTRACTS.md`, `docs/IMPLEMENTATION_AUDIT.md`, `docs/DEPLOYMENT.md`, `backend/routes/routes.go`, `backend/services/atomic.go`, `backend/services/wallet_service.go`, `frontend/lib/core/state.dart`, dan `frontend/lib/core/api.dart`.
