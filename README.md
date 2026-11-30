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

## Catatan platform
- **Floating icon**: butuh izin *Tampilkan di atas aplikasi lain*. Perilakunya sangat bergantung pada perangkat dan produsen, jadi uji di HP asli. Floating icon tidak ikut terkunci oleh kunci aplikasi.
- **Pengingat**: izin notifikasi (Android 13+) diminta saat aplikasi dibuka. Pengingat muncul saat tenggat tiba, lalu tugas yang terlambat diingatkan tiap jam lewat alarm latar belakang sampai ditandai selesai, juga saat aplikasi tertutup. Waktunya tidak presisi sampai menit, dan optimasi baterai di beberapa merek HP bisa menundanya. Jika pengingat tidak muncul, matikan optimasi baterai untuk Ceila.
- **Kunci aplikasi**: memakai biometrik atau PIN perangkat, jadi HP harus punya kunci layar. Ceila terkunci saat dibuka dan setiap kali kembali dari latar belakang.
- **Cadangan**: ekspor berisi semua catatan dan kendaraan. Pemulihan mengganti semuanya setelah konfirmasi. File yang rusak atau versinya tidak didukung ditolak tanpa mengubah data.
