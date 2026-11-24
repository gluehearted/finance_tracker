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

Android application ID: `id.kucingkeuangan.personal`. Salin `android/key.properties.example` ke `android/key.properties`, isi lokasi keystore privat dan kredensial lokal. Release tidak memakai debug signing. Naikkan build number dan gunakan kunci yang sama untuk update.

```sh
flutter build apk --release --build-number=2 --dart-define=API_BASE_URL=https://your-service.onrender.com/api/v1
flutter build macos --release --build-number=2 --dart-define=API_BASE_URL=https://your-service.onrender.com/api/v1
```

macOS target minimum 12.0, bundle ID `id.kucingkeuangan.personal`. Network client, Keychain, dan akses file pilihan pengguna sudah dikonfigurasi. Build bertanda tangan dengan entitlement Keychain memerlukan tim/sertifikat Apple pada Xcode. Kompilasi tanpa signing dapat diperiksa lewat `flutter build macos --debug --config-only` lalu `xcodebuild -workspace macos/Runner.xcworkspace -scheme Runner -configuration Debug -derivedDataPath build/macos CODE_SIGNING_ALLOWED=NO ARCHS=arm64 build`; hasil itu hanya bukti kompilasi, bukan validasi Keychain atau paket distribusi.

⌘N membuka Catat di desktop; Tab mengubah fokus dan Esc menutup dialog saat tidak menyimpan. Android memakai navigasi bawah dan form yang dapat di-scroll saat keyboard terbuka.
