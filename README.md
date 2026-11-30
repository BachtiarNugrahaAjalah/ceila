# Ceila

Aplikasi Android untuk mencatat tugas, keuangan, dan perawatan kendaraan (offline, data lokal). Catatan bisa ditambah cepat lewat floating icon yang tampil di atas aplikasi lain.

Target: Android 10 ke atas (minSdk 29).

## Arsitektur
- **Clean Architecture + Feature-First**: tiap fitur punya lapisan domain/data/presentation sesuai kebutuhannya
- State: **BLoC/Cubit** (`flutter_bloc`)
- Data lokal: **Drift/SQLite** (`lib/core/database`), tabel `entries` dan `vehicles`
- DI: **get_it** (`lib/core/di/injection.dart`)
- Plugin platform: `flutter_overlay_window` (floating icon), `flutter_local_notifications` dan `android_alarm_manager_plus` (pengingat), `local_auth` (kunci aplikasi)

## Struktur
- `lib/core/` — database, DI, error, usecase
- `lib/features/entries/` — daftar, form, filter, dan pencarian catatan
- `lib/features/finance/` — ringkasan pemasukan, pengeluaran, dan saldo per periode
- `lib/features/vehicles/` — kendaraan, kilometer, dan kendaraan default
- `lib/features/overlay/` — floating icon dan form tambah cepat (entry point `overlayMain`)
- `lib/features/reminders/` — pengingat tenggat dan pengingat tugas terlambat tiap jam
- `lib/features/app_lock/` — kunci aplikasi (biometrik/PIN perangkat)
- `lib/features/settings/` — pengaturan (pengingat, floating icon, kunci, cadangan)
- `lib/features/backup/` — ekspor dan pemulihan cadangan JSON

## Menjalankan
```bash
flutter pub get
flutter run
```

`lib/core/database/app_database.g.dart` sudah ada di repo. Jalankan ulang code generator hanya setelah mengubah tabel di `tables.dart` atau `app_database.dart`:

```bash
dart run build_runner build --delete-conflicting-outputs
```

Menjalankan tes:

```bash
flutter test
```

## Build rilis
APK rilis harus selalu ditandatangani dengan kunci yang sama. APK dengan kunci lain tidak bisa meng-update Ceila yang sudah terpasang.

1. Buat keystore sekali saja, dan simpan **di luar** folder repo. `keytool` ikut terpasang bersama JDK atau Android Studio (`<Android Studio>/jbr/bin/keytool`):
   ```bash
   keytool -genkey -v -keystore C:/Users/<nama>/keys/ceila-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias ceila
   ```
2. Buat `android/key.properties`. File ini sudah dikecualikan oleh `android/.gitignore`, jadi jangan di-commit:
   ```properties
   storePassword=<password keystore>
   keyPassword=<password kunci>
   keyAlias=ceila
   storeFile=C:/Users/<nama>/keys/ceila-release.jks
   ```
   Pakai garis miring `/` di `storeFile`, karena `\` dibaca sebagai karakter escape di file `.properties`.
3. Build:
   ```bash
   flutter build apk --release
   ```

Tanpa `key.properties`, build rilis memakai kunci debug. Cara ini hanya cocok untuk uji coba.

**Simpan cadangan keystore dan password-nya di tempat aman.** Kalau keduanya hilang, Ceila tidak bisa di-update lagi dan harus dipasang ulang sebagai aplikasi baru.

## Catatan platform
- **Floating icon**: butuh izin *Tampilkan di atas aplikasi lain*. Perilakunya sangat bergantung pada perangkat dan produsen, jadi uji di HP asli. Floating icon tidak ikut terkunci oleh kunci aplikasi.
- **Pengingat**: izin notifikasi (Android 13+) diminta saat aplikasi dibuka. Pengingat muncul saat tenggat tiba, lalu tugas yang terlambat diingatkan tiap jam lewat alarm latar belakang sampai ditandai selesai, juga saat aplikasi tertutup. Waktunya tidak presisi sampai menit, dan optimasi baterai di beberapa merek HP bisa menundanya. Jika pengingat tidak muncul, matikan optimasi baterai untuk Ceila.
- **Kunci aplikasi**: memakai biometrik atau PIN perangkat, jadi HP harus punya kunci layar. Ceila terkunci saat dibuka dan setiap kali kembali dari latar belakang.
- **Cadangan**: ekspor berisi semua catatan dan kendaraan. Pemulihan mengganti semuanya setelah konfirmasi. File yang rusak atau versinya tidak didukung ditolak tanpa mengubah data.
