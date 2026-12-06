# Ubah UI KucingKeuangan dan jalankan di Samsung atau Mac

KucingKeuangan memakai satu frontend Flutter untuk Android dan macOS. Ubah widget Dart, lihat hasilnya dengan hot reload, lalu pasang build baru jika tampilannya sudah sesuai. Untuk memakai akun dan data yang sudah ada, arahkan kedua perangkat ke API `https://kucingkeuangan-api.onrender.com/api/v1`.

## Mulai aplikasi di Mac

Dari root repo, jalankan:

```sh
cd frontend
flutter pub get
flutter run -d macos --dart-define=API_BASE_URL=https://kucingkeuangan-api.onrender.com/api/v1
```

Build debug dan profile macOS menggunakan ad hoc signing dan menyimpan sesi pada layanan tersendiri di login Keychain. Saat pertama membuka build debug, masuk dengan akun yang sama seperti di Samsung. Render menjalankan backend Go untuk sesi ini. Kalau `macos` belum muncul di `flutter devices`, pakai `flutter doctor -v` untuk memeriksa setup Xcode.

Untuk membuka app dari Finder sehari-hari, siapkan signing macOS sesuai [README Flutter](../frontend/README.md#rilis-pribadi), lalu dari `frontend/` jalankan:

```sh
flutter build macos --release --dart-define=API_BASE_URL=https://kucingkeuangan-api.onrender.com/api/v1 &&
  open build/macos/Build/Products/Release/KucingKeuangan.app
```

Setelah build bertanda tangan berhasil dan sesi login sudah diuji, kamu bisa memindahkan `KucingKeuangan.app` ke **Applications** dan membukanya dari Finder. Saat mengemas update, pakai bundle ID serta identitas signing yang sama dan naikkan build number.

## Jalankan versi pengembangan di Samsung

Hubungkan Samsung ke Mac dengan USB debugging aktif, atau gunakan Wireless debugging kalau koneksi USB kurang stabil. Dari folder `frontend/`, jalankan `flutter devices` dan salin ID pada baris **SM G780F**. Ganti `ID_SAMSUNG` di bawah dengan ID tersebut:

```sh
flutter run -d ID_SAMSUNG --dart-define=API_BASE_URL=https://kucingkeuangan-api.onrender.com/api/v1
```

Biarkan proses `flutter run` tetap terbuka selama mengedit. Untuk melihat versi Mac dan Samsung bersamaan, jalankan perintah Mac dan Samsung dari dua terminal berbeda. `r` dan `R` bekerja pada perangkat yang terhubung ke terminal masing-masing.

| Perubahan | Cara melihat hasilnya |
| --- | --- |
| Warna, teks, jarak, susunan widget, kartu | Simpan file Dart, lalu tekan **r** untuk hot reload. State tampilan saat ini biasanya dipertahankan. |
| Inisialisasi Dart, seperti nilai yang dibaca lewat `initState()` | Tekan **R** untuk hot restart. State sementara pada layar diinisialisasi ulang. |
| URL API lewat `--dart-define`, plugin native, konfigurasi Gradle atau Xcode | Hentikan proses dengan **q**, lalu jalankan ulang dengan konfigurasi yang baru. |

[Hot reload Flutter](https://docs.flutter.dev/tools/hot-reload)

## File yang mengatur tampilan

| Tampilan | File yang dibuka | Bagian yang dicari |
| --- | --- | --- |
| Tema seluruh aplikasi | [main.dart](../frontend/lib/main.dart) | `MyApp` → `ThemeData`. Warna umum, latar, input, tombol, dan kartu. |
| Navigasi HP dan Mac | [main.dart](../frontend/lib/main.dart) | `AppShell`. Layout di bawah 900 logical pixels memakai navigasi bawah. Layout lebar menampilkan sidebar. |
| Dashboard / Beranda | [main.dart](../frontend/lib/main.dart) | `HomeScreen`. Tata letak ringkasan saldo, informasi transaksi, dan beranda. |
| Komponen bersama | [core/widgets.dart](../frontend/lib/core/widgets.dart) | Warna `terracotta` dan `ink`, `MoneyField`, `FormFrame`, `SectionTitle`, `EmptyState`, dan `EntryTile`. |
| Login dan daftar | [auth_screen.dart](../frontend/lib/features/auth/auth_screen.dart) | `AuthScreen`. Tata letak form, tombol, dan pesan kesalahan. |
| Dompet | [wallets_screen.dart](../frontend/lib/features/wallets/wallets_screen.dart) | `WalletsScreen` dan form dompet. |
| Catat transaksi | [transaction_form.dart](../frontend/lib/features/transactions/transaction_form.dart) | `TransactionForm`. Input nominal, jenis transaksi, dan pemilihan dompet. |
| Riwayat dan detail | [history_screen.dart](../frontend/lib/features/transactions/history_screen.dart) | `HistoryScreen` dan `TransactionDetail`. |
| Laporan dan pengaturan | [reports_screen.dart](../frontend/lib/features/reports/reports_screen.dart), [settings_screen.dart](../frontend/lib/features/settings/settings_screen.dart) | Ringkasan laporan, filter periode, profil, dan kategori. |

Untuk desain ulang yang fokus ke HP, mulai dari `HomeScreen` dan cabang layout sempit di `AppShell`. Buat total saldo mudah dibaca, pertahankan akses **Catat** dalam satu ketukan, dan pastikan nominal rupiah yang panjang punya ruang. Uji form transaksi saat keyboard terbuka. Setelah alur itu nyaman, terapkan gaya komponen bersama ke Dompet dan Riwayat. Perubahan `ThemeData` dan widget bersama juga dipakai di Mac, jadi cek jendela kecil serta layout lebar dengan sidebar.

Saat memindahkan komponen visual, sambungkan kembali callback dan state yang sudah dipakai. Pertahankan indikator loading, pesan kegagalan, dan tombol coba lagi saat simpan transaksi belum terkonfirmasi. Perubahan tampilan cukup dibuat di Flutter ketika kontrak API dan perilaku transaksi tetap sama.

## Pasang update tampilan di Samsung

### Update build debug yang sudah terpasang

Untuk tes, menjalankan `flutter run` lagi dari kode terbaru akan membangun dan memasang versi debug. Jika proses berhenti di **Performing Streamed Install**, pasang APK yang baru dibuat secara langsung. Dari `frontend/`, ganti `ID_SAMSUNG` dengan ID HP:

```sh
adb_bin="$HOME/Library/Android/sdk/platform-tools/adb"
flutter build apk --debug --dart-define=API_BASE_URL=https://kucingkeuangan-api.onrender.com/api/v1 &&
  "$adb_bin" -s ID_SAMSUNG install --no-streaming -r \
    build/app/outputs/flutter-apk/app-debug.apk
```

Setelah ADB menampilkan `Success`, buka KucingKeuangan dari daftar aplikasi Samsung. Update debug di atas memerlukan APK dengan application ID dan signing yang cocok dengan instalasi yang ada. [ADB install](https://android.googlesource.com/platform/packages/modules/adb/+/refs/heads/main/docs/user/adb.1.md)

### Rilis pribadi untuk pemakaian harian

Siapkan `android/key.properties` dan keystore privat sesuai [README Flutter](../frontend/README.md#rilis-pribadi). Pertahankan application ID `id.kucingkeuangan.personal` dan keystore release yang sama untuk semua update berikutnya. Pilih build number yang lebih besar dari rilis sebelumnya. Contoh dari `frontend/`:

```sh
flutter build apk --release --build-number=2 \
  --dart-define=API_BASE_URL=https://kucingkeuangan-api.onrender.com/api/v1
```

Pasang `build/app/outputs/flutter-apk/app-release.apk` di Samsung. Saat pertama pindah dari APK debug ke APK release, Android bisa menolak pemasangan karena tanda tangannya berbeda. Kalau itu terjadi, pastikan semua transaksi sudah terkonfirmasi dan bisa dilihat di Mac sebelum mengganti instalasi. Menghapus aplikasi membersihkan sesi dan percobaan transaksi lokal. Setelah APK release terpasang, masuk lagi dengan akun yang sama untuk mengambil data yang sudah tersimpan di Supabase. [Android app signing](https://developer.android.com/studio/publish/app-signing)

APK dan aplikasi Mac menyimpan tampilan di masing-masing build. Terbitkan build Android baru untuk Samsung dan build macOS baru saat Mac juga perlu tampilan terbaru. Render tetap menjadi alamat API yang dituju kedua build.

## Cek sebelum dipakai harian

- Dari `frontend/`, jalankan `flutter analyze` dan `flutter test`.
- Pakai akun uji untuk login, membuka Beranda, lalu mencoba dompet, pemasukan, pengeluaran, dan transfer. Cek angka panjang, area yang tertutup keyboard, dan cara form menampilkan kegagalan.
- Cek Samsung secara langsung untuk navigasi bawah, area aman layar, scroll, dan tombol kembali. Cek Mac dengan jendela sempit dan lebar.
- Setelah memasang build baru, login dengan akun yang sama di kedua perangkat. Buat satu transaksi uji, cek tampilan dan saldo di perangkat lain, lalu buka ulang aplikasi untuk memastikan sesi bekerja.
