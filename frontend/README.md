# Flutter KucingKeuangan

Flutter 3.35.7 / Dart 3.9.2 atau stable kompatibel. State memakai Riverpod, REST Dio, sesi dan percobaan finansial aktif memakai platform secure storage.

```sh
flutter pub get
flutter emulators
flutter emulators --launch Medium_Phone_API_36.0
flutter devices
flutter run -d emulator-5554
```

Backend lokal harus berjalan pada port 8080. Emulator menggunakan `10.0.2.2`, Mac menggunakan `localhost`. Override:

```sh
flutter run -d emulator-5554 --dart-define=API_BASE_URL=https://your-service.onrender.com/api/v1
```

Tidak ada kode undangan atau secret database dalam build. UI signup meminta undangan yang dikonfigurasi operator.

```sh
flutter analyze
flutter test
flutter build apk --debug
```

## Uji alur Android terhadap backend nyata

Gunakan database dummy **kosong** terpisah. Backend gate harus mengizinkan `emulator@example.com` dan kode dummy `local-test-invitation`. Password akun dummy hanya untuk test ini: `TestPassword123!`. Jangan jalankan pengujian ini pada data pribadi.

```sh
# Dari backend/, koneksi PostgreSQL disesuaikan lingkungan lokal:
DB_NAME=financial_emulator_db REGISTRATION_ENABLED=true REGISTRATION_ALLOWED_EMAILS=emulator@example.com REGISTRATION_INVITATION_CODE=local-test-invitation BCRYPT_COST=4 go run .

# Dari frontend/:
flutter test integration_test/prd_flow_test.dart -d emulator-5554
```

Test melakukan login, membuat BCA/GoPay, pemasukan, pengeluaran, transfer, pembatalan, dan perubahan dari sesi kedua yang terbaca melalui polling. Untuk mengulang, kosongkan **hanya** database dummy atau buat database dummy baru. Test tidak mereset database sendiri.

## Rilis pribadi

Android application ID: `id.kucingkeuangan.personal`. Salin `android/key.properties.example` ke `android/key.properties`, isi lokasi keystore privat dan kredensial lokal. Release tidak memakai debug signing. Untuk update gunakan kunci yang sama dan pastikan build number lebih tinggi dari versi yang terpasang. Nomor versi dan build bawaan berasal dari `pubspec.yaml`.

```sh
flutter build apk --release --dart-define=API_BASE_URL=https://your-service.onrender.com/api/v1
flutter build macos --release --dart-define=API_BASE_URL=https://your-service.onrender.com/api/v1
```

macOS target minimum 12.0 dan bundle ID `id.kucingkeuangan.personal`. Build debug dan profile memakai ad hoc signing dan login Keychain, dengan layanan sesi tersendiri. Untuk distribusi macOS release, pilih tim dan sertifikat Apple di Xcode agar build bisa memakai entitlement Keychain dan data protection Keychain.

Panduan memasang APK di Samsung dan mengganti bundel `.app` di Finder ada pada **Rilis ikon dan update KucingKeuangan** di indeks Obsidian proyek.

Untuk mengekspor ulang ikon Android dan macOS, jalankan `swift frontend/tool/generate_app_icons.swift` dari root repo.

⌘N membuka Catat di desktop; Tab mengubah fokus dan Esc menutup dialog saat tidak menyimpan. Android memakai navigasi bawah dan form yang dapat di-scroll saat keyboard terbuka.
