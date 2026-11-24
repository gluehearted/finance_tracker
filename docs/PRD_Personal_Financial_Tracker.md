# PRD · KucingKeuangan

| Atribut | Keputusan |
| --- | --- |
| Versi dokumen | 2.0 · 24 November 2026 |
| Status | Acuan implementasi MVP pribadi |
| Nama kerja | KucingKeuangan. Nama proyek di Stitch adalah Purrfect Ledger Finance App |
| Perangkat rilis pertama | MacBook Apple Silicon dan Samsung Galaxy S20 FE milik pengguna |
| Bahasa, mata uang, zona waktu | Bahasa Indonesia, IDR, `Asia/Jakarta` |
| Referensi UI | [Purrfect Ledger Finance App di Stitch](https://stitch.google.com/projects/12367758533251178061) |

## 1. Tujuan produk

Gabriel dapat mencatat pengeluaran dari Samsung saat beraktivitas, lalu membuka Mac dan melihat transaksi, saldo, dan laporan terbaru dengan akun yang sama. Aplikasi membantu menjawab tiga pertanyaan harian: berapa saldo tiap dompet, uang dipakai untuk apa, dan berapa yang berpindah antar-dompet atau habis untuk biaya admin.

Pengguna mencatat transaksi secara manual. Dompet merepresentasikan uang tunai, rekening bank, e-wallet, atau saldo lain yang ingin dipantau. Fitur transfer mencatat perpindahan uang yang sudah dilakukan melalui bank, e-wallet, atau tunai.

| Target keberhasilan | Cara verifikasi |
| --- | --- |
| Pencatatan praktis | Setelah setup awal, catat satu pengeluaran rutin dari Beranda di S20 FE dalam ≤20 detik pada uji manual |
| Data sinkron dua arah | Perubahan dari Mac muncul di S20 FE dan sebaliknya dalam ≤20 detik saat layar terkait terbuka, kedua perangkat online, dan API sehat |
| Saldo bisa dipercaya | Saldo tiap dompet sama dengan jumlah mutasi ledger. Retry dan transaksi bersamaan menghasilkan satu pembukuan per operasi berhasil |
| Rilis bisa dipakai harian | Build rilis terpasang pada kedua perangkat, bisa masuk dengan akun yang sama di jaringan berbeda, dan bisa diperbarui tanpa kehilangan data |

## 2. Ruang lingkup rilis

| Prioritas | Cakupan |
| --- | --- |
| P0 · Rilis pribadi | Daftar terbatas, masuk, sesi per perangkat, kelola dompet dan kategori, catat pemasukan/pengeluaran/transfer, riwayat dan koreksi, dashboard, laporan kategori, sinkronisasi online dua arah, ekspor CSV, backup server |
| P1 · Setelah rilis stabil | Pencatatan offline dan antrean sinkronisasi, transaksi rutin, anggaran, lampiran struk, impor CSV, pengingat, biometrik, dark mode, dan pemulihan mandiri lewat email yang bisa diakses |
| Fase terpisah | iOS/Web, publikasi ke store, bank sync, pembayaran, multi-mata uang, pencatatan utang/kartu kredit sebagai liabilitas, akun bersama, dan monetisasi |

Beberapa contoh pencatatan sehari-hari:

| Kejadian | Cara mencatat | Dampak |
| --- | --- | --- |
| Gaji Rp5.000.000 masuk ke BCA | Pemasukan, BCA, Gaji | BCA dan pemasukan periode bertambah Rp5.000.000 |
| Makan Rp35.000 dengan tunai | Pengeluaran, Tunai, Makanan | Tunai berkurang Rp35.000 |
| Top-up GoPay Rp250.000 dari BCA dengan admin Rp2.500 | Transfer, BCA → GoPay | BCA −Rp252.500, GoPay +Rp250.000, pengeluaran admin Rp2.500 |
| Tarik tunai dari ATM | Transfer, rekening → Tunai | Saldo berpindah antar-dompet. Biaya ATM, jika ada, masuk biaya admin |
| Bayar seseorang melalui transfer bank | Pengeluaran dari rekening yang dipakai, dengan kategori sesuai tujuan | Saldo dompet sendiri berkurang |
| Terima penggantian uang atau refund | Pemasukan dengan kategori Penggantian atau Refund | Laporan mencatat kas masuk pada tanggal dana diterima |
| Masukkan saldo yang sudah ada saat mulai menggunakan aplikasi | Buat dompet dengan saldo awal | Saldo dompet bertambah, angka pemasukan periode tetap sama |

## 3. Kebutuhan fungsional

| ID | Fitur P0 | Perilaku |
| --- | --- | --- |
| AUTH-01 | Daftar akun pribadi | Pengguna mengisi nama tampilan, email alias buatan sendiri, kata sandi, dan kode undangan. Backend memakai email alias sebagai identitas login dan membuat akun, kategori bawaan, serta dompet Tunai bersaldo nol dalam satu transaksi. |
| AUTH-02 | Masuk dan keluar | Masuk dengan email alias dan kata sandi di kedua perangkat. Aplikasi membuka data setelah sesi tervalidasi. Keluar menghentikan dan membersihkan sesi perangkat tersebut. |
| WAL-01 | Kelola dompet | Buat, lihat, ubah nama/tipe, dan pilih dompet utama. Tipe termasuk Tunai, Bank, E-wallet, Investasi, dan Lainnya. Saldo awal opsional dicatat sebagai mutasi saldo awal. |
| WAL-02 | Arsip, pulihkan, hapus dompet | Dompet aktif non-utama bersaldo nol bisa diarsipkan. Dompet arsip tetap muncul di histori dan dapat diaktifkan kembali. Hapus permanen tersedia untuk dompet non-utama dengan saldo nol dan tanpa histori, setelah konfirmasi. |
| CAT-01 | Kelola kategori | Pengguna dapat membuat, mengganti nama, atau mengarsipkan kategori pemasukan/pengeluaran. Kategori arsip tetap terbaca di histori. Biaya Admin dikelola sistem. |
| TX-01 | Catat pemasukan dan pengeluaran | Isi nominal, dompet, kategori sesuai jenis, tanggal/waktu yang default ke saat ini, dan catatan opsional. Tanggal lampau dapat dipilih. Dompet utama terpilih saat form dibuka dan dapat diganti. |
| TX-02 | Catat transfer | Pilih dua dompet aktif yang berbeda, nominal yang diterima tujuan, biaya admin opsional, tanggal/waktu, dan catatan opsional. Pratinjau menampilkan total debit, kredit tujuan, dan perkiraan saldo sesudah transfer. |
| TX-03 | Lihat riwayat | Urutkan terbaru, paginasi dengan urutan stabil, kelompokkan per tanggal WIB, dan sediakan filter periode, tipe, dompet, serta kategori. Detail memuat status, rincian transfer dan biaya, serta hubungan pembatalan bila ada. |
| TX-04 | Koreksi transaksi | Pilih **Batalkan pencatatan**, konfirmasi dampak saldo, lalu sistem membuat mutasi pembalik. Tawarkan **Catat ulang** dengan isian lama sebagai draf. Pembatalan dan transaksi pengganti masing-masing mendapat konfirmasi. |
| DASH-01 | Lihat Beranda | Tampilkan total saldo dompet aktif saat ini, saldo per dompet, pemasukan, pengeluaran, biaya admin yang sudah termasuk pengeluaran, arus kas bersih periode ini, dan transaksi terbaru. Pengguna dapat menyamarkan nominal saldo di perangkatnya. |
| REP-01 | Lihat laporan pengeluaran | Preset Hari ini, Minggu ini, dan Bulan ini. Tampilkan total, grafik donat per kategori, serta daftar nominal dan persentase. Filter dompet berlaku untuk pengeluaran dari dompet itu, termasuk biaya transfer yang dibebankan ke dompet asal. |
| SYNC-01 | Sinkronkan dua perangkat | Setelah penyimpanan dikonfirmasi server, tampilan diperbarui pada perangkat asal. Perangkat lain memuat data terbaru saat aplikasi aktif kembali, melalui refresh manual, atau melalui refresh berkala. |
| DATA-01 | Ekspor CSV | Unduh histori akun untuk rentang tanggal yang dipilih. Sertakan tipe, tanggal WIB, nominal rupiah, dompet terkait, kategori, biaya admin, status, dan relasi pembatalan. Berkas CSV dapat dibuka di Excel dan merupakan ekspor histori. |

### Perilaku akun smurf

- Pengguna memilih sendiri email alias dengan format email yang valid dan bisa memakai alamat sekunder. Akun aplikasi berdiri sendiri, dengan login memakai email alias dan kata sandi. Daftar menyimpan nama tampilan yang boleh berupa nama panggilan.
- Untuk instalasi pribadi, pemilik mengatur email alias yang diizinkan dan kode undangan pada server. Pendaftaran dibuka saat setup, lalu ditutup lewat konfigurasi setelah akun dibuat. Kode undangan tidak tertanam di build. Mac dan S20 FE masing-masing login ke akun yang sudah dibuat.
- Verifikasi email dan kirim tautan reset berada di fase lanjutan. Simpan kredensial di password manager. Jika kata sandi hilang, prosedur pemulihan pemilik dijalankan dengan akses operator melalui perintah yang menerima kata sandi baru secara interaktif, mengganti hash, dan mencabut semua sesi akun.
- Sesi kedua perangkat independen. Gunakan access token berumur pendek dengan ID sesi yang dapat diperiksa server, dan refresh token yang dirotasi serta disimpan di secure storage perangkat dan sebagai hash di server. Refresh paralel pada klien digabung menjadi satu request. Logout mencabut sesi perangkat yang meminta, sementara perangkat lain tetap bisa sinkron.

### Aturan nominal, saldo, dan laporan

1. Simpan nominal sebagai integer rupiah (`int64`/PostgreSQL `BIGINT`). Pemasukan, pengeluaran, dan pokok transfer harus positif. Biaya admin bisa nol. Backend menegakkan IDR dan memeriksa batas input serta overflow sebelum menghitung debit, kredit, atau saldo.
2. Pemasukan menambah dompet tujuan. Pengeluaran mengurangi dompet asal. Transfer Rp250.000 dengan biaya Rp2.500 membuat dua mutasi, yaitu `−252500` pada dompet asal dan `+250000` pada dompet tujuan. Pengeluaran, transfer, dan pembatalan yang akan menurunkan saldo di bawah nol ditolak tanpa perubahan parsial.
3. `ledger_entries` menyimpan mutasi yang sudah dibukukan. `wallets.balance` menyimpan hasil penjumlahan terkini untuk pembacaan cepat. Backend menyimpan transaksi, entri ledger, dan saldo dalam satu transaksi database. Dompet untuk operasi yang sama dikunci dalam urutan ID yang konsisten. [PostgreSQL · Explicit Locking](https://www.postgresql.org/docs/current/explicit-locking.html)
4. Pembatalan membuat entri kebalikan dari mutasi asal, termasuk mengembalikan biaya admin pada pembatalan transfer. Transaksi asal tetap ditampilkan dengan label **Dibatalkan** dan menjadi rujukan transaksi pembalik. Setiap transaksi asal dapat dibatalkan sekali. Aktifkan kembali dompet arsip yang terkait sebelum pembatalan. Koreksi saldo awal menggunakan pembatalan mutasi asal dan pembukuan saldo awal pengganti pada dompet yang sama, dengan validasi saldo akhir dan commit atomik. Saldo awal pengganti tetap dikecualikan dari pemasukan periode.
5. **Saldo total** adalah total saldo aktif saat ini. **Pemasukan periode** adalah jumlah transaksi pemasukan berstatus aktif. **Pengeluaran periode** adalah jumlah pengeluaran aktif ditambah biaya transfer aktif sekali. **Arus kas bersih** adalah pemasukan dikurangi pengeluaran. Pokok transfer, saldo awal, dan transaksi pembalik dikecualikan dari agregat. Transaksi yang dibatalkan berhenti berkontribusi pada periode asal, meski pembatalannya tercatat pada hari lain.
6. Gunakan hari, minggu kalender yang dimulai Senin, dan bulan kalender dengan batas tengah malam WIB. Gunakan batas periode `[awal, akhir)` untuk dashboard, histori, laporan, dan ekspor. Simpan timestamp sebagai `timestamptz`, kirim sebagai RFC 3339, dan tampilkan dalam WIB. Filter tanggal berpatokan pada waktu transaksi yang sudah terjadi, sedangkan tanggal entri pembatalan merupakan waktu operasi pembatalan.

## 4. UI/UX berbasis Stitch

Kanvas Stitch yang ditinjau memuat **Beranda, Dompet, Pengeluaran, Pemasukan, Transfer, Riwayat, Laporan, Login, Notif, Profil dan Pengaturan, dan Informasi Akun**. Alur Daftar, status sinkronisasi, dan tata letak macOS perlu dirancang di Flutter dengan komponen visual yang sama. [Kanvas Purrfect Ledger Finance App](https://stitch.google.com/projects/12367758533251178061)

| Area | Adaptasi untuk implementasi |
| --- | --- |
| Identitas visual | Dasar netral, aksen terracotta, hijau lembut untuk pemasukan, ikon kaki kucing untuk Catat. Gunakan ulang ilustrasi kucing statis dari Stitch jika aset dapat diekspor dan hak pemakaiannya jelas. Gunakan satu ilustrasi pada login atau empty state. |
| Android | Navigasi bawah **Beranda · Dompet · Catat 🐾 · Riwayat · Laporan**. Catat membuka pilihan Pengeluaran, Pemasukan, atau Transfer. Perhatikan safe area, tombol simpan saat keyboard terbuka, dan label yang nyaman dibaca. |
| macOS | Sidebar Beranda, Dompet, Riwayat, Laporan dengan aksi **Catat** yang mudah dijangkau. Gunakan form dialog atau panel samping, detail di panel sebelah daftar bila ruang cukup, dan dukung fokus keyboard, Tab, Esc, dan ⌘N. |
| Beranda dan Dompet | Gunakan urutan informasi dari Stitch, saldo besar dan mudah dipindai, ringkasan dompet, serta akses cepat ke transaksi. Saldo dan status selalu dapat dibaca tanpa mengandalkan warna. |
| Form dan Transfer | Jadikan nominal, dompet, kategori, dan simpan sebagai alur utama. Terapkan pratinjau debit/kredit Stitch pada transfer. Kode transaksi dan detail ledger tersedia pada detail bila berguna. |
| Laporan dan Riwayat | Grafik donat ditemani daftar kategori. Status menggunakan label Indonesia seperti **Tercatat** dan **Dibatalkan**. Filter ada di atas daftar; transaksi transfer tampil satu baris dengan kedua dompet. |
| Login dan Profil | Pertahankan persona kucing, hierarki form login, profil, serta pengaturan ekspor dan status koneksi. Untuk MVP, tampilkan hanya kontrol yang berfungsi. |
| Status layar | Siapkan loading, kosong, gagal mengambil data, gagal validasi, berhasil tersimpan, dan hasil simpan belum terkonfirmasi. Tampilkan waktu sinkronisasi terakhir bila refresh gagal. |

## 5. Sinkronisasi dan keandalan

**Satu sumber data.** Flutter Android dan macOS memakai URL HTTPS yang sama. API Go membaca dan menulis PostgreSQL. Backend untuk pemakaian harian berjalan di cloud agar S20 FE tetap bisa digunakan saat Mac mati atau ketika perangkat memakai jaringan berbeda.

| Kondisi | Perilaku MVP |
| --- | --- |
| Aplikasi masuk, dibuka kembali, atau berganti ke layar yang membutuhkan data | Validasi sesi lalu ambil data terbaru. Setelah resume atau koneksi pulih, refresh layar aktif. |
| Aplikasi terbuka pada layar utama | Refresh berkala setiap 15 detik pada layar yang aktif dan relevan. Jeda ketika aplikasi di latar belakang. Gabungkan request yang tumpang tindih dan abaikan respons lama setelah pergantian akun atau filter. |
| Penyimpanan dikonfirmasi | Tampilkan berhasil setelah respons commit diterima. Segarkan saldo, ringkasan, histori, dan laporan yang terpengaruh. |
| Koneksi putus sebelum kirim | Pertahankan isian pada form selama sesi berjalan, beri status offline, dan aktifkan ulang Simpan setelah koneksi kembali. Saldo terakhir yang masih di memori diberi penanda data lama. |
| Koneksi putus setelah kirim atau respons timeout | Tampilkan **Simpanan belum terkonfirmasi**. Pertahankan key dan payload dari percobaan pertama, termasuk timestamp yang sudah dibekukan. Ulangi dengan key dan payload yang sama sampai menerima hasil definitif. Simpan percobaan aktif secara aman dan scoped per akun agar dapat dilanjutkan setelah restart. |
| Dua perangkat menulis bersamaan | Server menentukan saldo final dan memvalidasi setiap transaksi secara atomik. Jika saldo berubah, muat ulang dan tampilkan error yang sesuai. Untuk transaksi yang sama, server mengembalikan hasil awal saat menerima ulang key dan payload yang sama. |

- Buat satu UUID `Idempotency-Key` per operasi mutasi finansial client, termasuk buat dompet dengan saldo awal dan pembatalan. Key dilingkupkan pada akun. Bedakan operasi dan payload, dan kembalikan konflik saat key didaur ulang untuk request lain. Uji retry yang datang bersamaan, termasuk race pada unique constraint setelah transaksi pertama commit.
- MVP memakai polling, refresh manual, dan refresh saat resume. Sinkronisasi otomatis berlaku saat aplikasi sedang digunakan. Pencatatan sepenuhnya offline dan pengiriman latar belakang membutuhkan desain antrean terpisah.
- Bersihkan tampilan dan draf lokal saat logout. Bila suatu percobaan sudah dikirim tetapi hasilnya belum diketahui, jelaskan bahwa pengguna perlu memeriksa riwayat setelah login kembali. Saat refresh token tidak sah, arahkan kembali ke login.

## 6. Arsitektur dan kesiapan repo

| Lapisan | Keputusan implementasi |
| --- | --- |
| Flutter | Satu codebase di `frontend/`, shell adaptif, widget Material, Riverpod untuk state, Dio untuk REST, dan secure storage berbasis platform. Susun per fitur `auth`, `wallets`, `transactions`, `reports`, dan `settings`. |
| Go | Pertahankan `backend/` dengan Gin, GORM, handler, dan service domain. Pakai versi Go yang disyaratkan `backend/go.mod` serta Flutter stable yang memenuhi constraint Dart dan kompatibel dengan kedua perangkat. |
| PostgreSQL | Lokal untuk development dan database terkelola untuk pemakaian harian. Pertahankan tabel `users`, `wallets`, `categories`, `transactions`, `ledger_entries`, `refresh_sessions`, dan `audit_events`. |
| API | JSON REST versi `/api/v1`. Aktifkan HTTPS untuk build rilis. Konfirmasi bentuk respons dan kode error aktual sebelum membuat model Flutter. Database hanya diakses backend. |
| Hosting | Satu service/container Go dengan PostgreSQL terkelola, env terpisah, secret server, dan backup otomatis. Penyedia dipilih saat deployment berdasarkan dukungan Go/container, TLS, backup, dan biaya. |
| Migrasi dan recovery | Gunakan migrasi SQL berversi di rilis. Uji alur database kosong dan database lokal yang sebelumnya memakai AutoMigrate. Buat backup sebelum migrasi data, dan lakukan restore ke database terpisah untuk verifikasi. |

### Kontrak integrasi awal

Path pada tabel relatif terhadap `/api/v1`. Endpoint yang tercantum sebagai tersedia berarti routenya terlihat pada kode, sementara perilakunya perlu diverifikasi dengan PostgreSQL.

| Area | Route yang terlihat | Pekerjaan P0 sebelum rilis |
| --- | --- | --- |
| Akun | `POST /auth/register`, `/auth/login`, `/auth/refresh`, `/auth/logout`, `GET /users/me` | Tambahkan gate registrasi pribadi. Ubah logout dari mencabut semua sesi menjadi sesi perangkat yang meminta. Rotasi token perlu atomik per sesi. |
| Dompet dan kategori | `/wallets`, `/categories`, endpoint pengarsipan | Tambahkan restore dan koreksi saldo awal. Tegakkan arsip hanya saat saldo nol, tepat satu dompet utama aktif, perlindungan penghapusan dompet utama, dan idempotensi pembukuan saldo awal. |
| Transaksi | `GET/POST /transactions`, `POST /transactions/transfer`, `GET /transactions/:id`, `POST /transactions/:id/reverse` | Uji saldo dan ledger terhadap kegagalan, pastikan idempotensi termasuk retry pembatalan, dan kunci aturan filter serta respons validasi. |
| Dashboard dan laporan | `GET /dashboard/summary`, `/reports/category-breakdown`, `/reports/reconciliation` | Pakai timezone eksplisit, periode kalender, filter dompet pada breakdown, dan perlakuan fee/pembatalan yang konsisten di semua layar. |
| Ekspor dan status | `POST /users/me/export`, `GET /health`, `GET /ready` | Uji format CSV dan respons pada kedua perangkat. Verifikasi backup dan readiness dari environment rilis. |

Backend sudah punya model, route, logika ledger, dan migrasi baseline dalam working tree. Frontend masih template Flutter dan belum memiliki layar aplikasi terhubung ke API. Saat implementasi, gunakan `backend/routes/routes.go`, DTO aktual, dan migrasi sebagai dasar pengecekan kontrak. `docs/API_CONTRACTS.md` dan `docs/TODO_BACKEND.md` membantu menelusuri rancangan awal.

### Keamanan dan operasi minimum

- Semua query bisnis dibatasi oleh `user_id` dari sesi yang tervalidasi. Filter kepemilikan juga berlaku untuk dompet asal, dompet tujuan, kategori, laporan, dan ekspor.
- Gunakan Bcrypt dengan cost yang diukur dan validasi panjang byte sesuai implementasi. Tambahkan pembatasan percobaan login, registrasi, dan refresh. Redaksi password, token, kode undangan, payload finansial, dan parameter sensitif dari log aplikasi dan SQL. [OWASP · Authentication Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Authentication_Cheat_Sheet.html)
- Terapkan least privilege pada akun database runtime, simpan rahasia hanya di server, dan uji rotasi serta pencabutan sesi. Deploy dengan TLS, koneksi database terenkripsi, serta log request ID, latensi, dan kode error.
- Jalankan backup otomatis harian dan uji restore sebelum memasukkan data pribadi. Target awal pemulihan adalah kehilangan data maksimal 24 jam dan service kembali dalam maksimal 4 jam. Jalankan rekonsiliasi untuk membandingkan saldo dengan jumlah ledger dan catat mismatch untuk ditelusuri.
- Pisahkan database lokal/test dari data harian. Smoke test dan skenario kegagalan memakai data dummy.

## 7. Urutan development

| Milestone | Pekerjaan | Syarat lanjut |
| --- | --- | --- |
| M0 · Satu alur ujung ke ujung | Jalankan Go dan PostgreSQL lokal, cocokkan migrasi dan kontrak auth/wallet dengan kode, buat shell adaptif, lalu hubungkan Daftar → Masuk → Beranda → Dompet. Gunakan base URL development per perangkat dan hanya data uji. | Daftar dapat membuat dompet Tunai. Login dari dua target Flutter membaca saldo akun yang sama. |
| M1 · Pembukuan harian | Tambahkan dompet dan kategori, pemasukan/pengeluaran, transfer, preview biaya, histori, koreksi, dan idempotensi. Jalankan uji integrasi PostgreSQL. | Satu skenario Tunai/BCA/GoPay lolos, termasuk saldo kurang, retry, dan reversal. |
| M2 · Sinkronisasi dan laporan | Lengkapi refresh saat resume/foreground, status offline/timeout, ringkasan, laporan donat, filter, CSV, dan polesan UI dari Stitch. | Dua perangkat membaca perubahan dua arah dan laporan konsisten dengan ledger. |
| M3 · Rilis pribadi | Deploy API dan DB, aktifkan gate registrasi dan hardening sesi, uji backup/restore, lalu pasang dan uji build release pada perangkat fisik. | Seluruh acceptance criteria P0 terpenuhi. Akun pribadi dapat dibuat melalui alur undangan. |

### Build dan pembaruan pribadi

- **Samsung Galaxy S20 FE:** tetapkan application ID, tambahkan izin Internet di manifest utama, lalu buat APK release yang ditandatangani dengan keystore privat dan pasang ke perangkat. Gunakan application ID serta kunci tanda tangan yang sama dan naikkan build number setiap pembaruan. [Flutter · Build and release an Android app](https://docs.flutter.dev/deployment/android)
- **MacBook:** tetapkan bundle ID, konfigurasi `com.apple.security.network.client` untuk target yang memakai sandbox, dan uji konfigurasi Keychain. Buat build release macOS untuk Apple Silicon dan uji instalasi aplikasi `.app` di Mac pengguna dengan signing yang sesuai. [Flutter · Building macOS apps](https://docs.flutter.dev/platform-integration/macos/building)
- **Siklus update:** rilis APK dan `.app` dengan versi dan catatan perubahan yang sama. Pada MVP, pasang versi baru secara manual. Uji pembaruan di atas versi lama pada kedua perangkat. Lakukan perubahan API secara kompatibel dengan satu versi build sebelumnya agar pengguna dapat memperbarui Mac dan HP pada waktu berbeda.

## 8. Acceptance criteria sebelum digunakan harian

| ID | Pengujian | Hasil yang harus terlihat |
| --- | --- | --- |
| AC-01 | Daftar dengan alias yang diizinkan, login di Mac dan S20 FE, lalu logout dari salah satu | Kedua perangkat melihat Tunai dan kategori yang sama. Logout menghapus sesi di perangkat tersebut. Perangkat lain tetap masuk. Percobaan daftar publik ditolak. |
| AC-02 | Buat BCA dengan saldo awal Rp1.000.000 dan GoPay Rp0. Catat gaji Rp500.000 ke BCA, makan Rp35.000 dari BCA, dan transfer BCA → GoPay Rp250.000 dengan biaya Rp2.500 | BCA Rp1.212.500, GoPay Rp250.000, total saldo Rp1.462.500. Bila transaksi pada periode yang sama, pemasukan Rp500.000, pengeluaran Rp37.500, biaya admin Rp2.500, arus kas Rp462.500. |
| AC-03 | Simpan di HP saat Mac membuka Beranda. Ulangi arah sebaliknya dari Mac saat HP membuka Riwayat. Uji juga setelah resume di jaringan berbeda | Pencatatan, saldo, dan data laporan menjadi konsisten dalam ≤20 detik pada kondisi uji online. Mac boleh dimatikan saat HP mencatat lewat jaringan seluler. |
| AC-04 | Simulasikan timeout setelah commit, tutup dan buka kembali aplikasi, lalu ulangi dengan key yang sama | Riwayat, saldo, dan ledger berubah sekali. Key yang sama dengan payload berbeda mendapat konflik. |
| AC-05 | Kirim dua transaksi pada dompet yang dananya hanya cukup untuk satu. Simulasikan error setelah debit di dalam transaksi database | Maksimal satu transaksi pada skenario pertama berhasil. Skenario kedua tidak menyisakan perubahan saldo, transaksi, atau ledger parsial. |
| AC-06 | Batalkan transfer pada AC-02 lalu refresh kedua perangkat | BCA Rp1.465.000, GoPay Rp0, biaya admin Rp0, pengeluaran Rp35.000. Riwayat menandai transaksi asal dan mencatat pembatalan sekali. |
| AC-07 | Uji dompet non-utama bersaldo nol, dompet arsip, dan kategori arsip. Koreksi saldo awal BCA dari Rp1.000.000 ke Rp1.050.000 | Arsip, pulihkan, atau hapus sesuai aturan WAL-02. Histori masih menunjukkan nama yang direferensikan, dan form baru memakai pilihan aktif. Koreksi menambah saldo BCA Rp50.000 tanpa mengubah total pemasukan. |
| AC-08 | Uji transaksi dekat pergantian hari, Senin, dan awal bulan. Filter GoPay lalu BCA pada laporan | Pengelompokan sesuai WIB. Biaya transfer hanya muncul pada filter dompet asal dan dihitung sekali pada laporan gabungan. CSV menampilkan nominal dan status yang sama dengan histori untuk rentang yang diekspor. |
| AC-09 | Akses data milik akun uji lain, periksa expiry/rotasi sesi, dan jalankan restore backup ke DB uji | API menolak akses silang, sesi mengikuti aturan, dan laporan rekonsiliasi hasil restore sesuai ledger. |
| AC-10 | Pasang APK dan `.app` release pada perangkat target, lalu upgrade di atas versi lama | Kedua build tertaut ke API yang sama melalui HTTPS, dapat membaca data setelah pembaruan, dan berfungsi pada keyboard/touch sesuai platform. |

## 9. Keputusan yang dapat ditunda

Finalisasi logo, warna dan font persis dari aset Stitch, penyedia cloud, mekanisme pembaruan otomatis, dan rilis publik dapat mengikuti setelah alur inti stabil. Pekerjaan pertama adalah milestone M0 dengan PostgreSQL lokal dan data uji.
