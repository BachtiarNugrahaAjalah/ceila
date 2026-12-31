# Ceila

Aplikasi Android untuk mencatat tugas, keuangan, dan perawatan kendaraan. Data disimpan lokal dan semua fitur inti berjalan offline; internet hanya dipakai kalau asisten AI diaktifkan. Catatan bisa ditambah cepat lewat floating icon yang tampil di atas aplikasi lain.

Target: Android 10 ke atas (minSdk 29).

## Arsitektur
- **Clean Architecture + Feature-First**: tiap fitur punya lapisan domain/data/presentation sesuai kebutuhannya
- State: **BLoC/Cubit** (`flutter_bloc`)
- Data lokal: **Drift/SQLite** (`lib/core/database`), tabel `entries`, `vehicles`, `chat_messages`, dan `assistant_memories`
- DI: **get_it** (`lib/core/di/injection.dart`)
- Plugin platform: `flutter_local_notifications` dan `android_alarm_manager_plus` (pengingat), `local_auth` (kunci aplikasi)

## Struktur
- `lib/core/` — database, DI, usecase, utils
- `lib/features/entries/` — daftar, form, filter, dan pencarian catatan
- `lib/features/finance/` — ringkasan pemasukan, pengeluaran, dan saldo per periode
- `lib/features/vehicles/` — kendaraan, kilometer, dan kendaraan default
- `lib/features/overlay/` — floating icon (layanan Android `BubbleService`) dan panel catat cepat (entry point `overlayMain`)
- `lib/features/reminders/` — pengingat tenggat dan pengingat tugas terlambat tiap jam
- `lib/features/app_lock/` — kunci aplikasi (biometrik/PIN perangkat)
- `lib/features/settings/` — pengaturan (pengingat, floating icon, kunci, cadangan)
- `lib/features/home/` — kerangka halaman utama (tab Catatan dan Asisten)
- `lib/features/assistant/` — asisten chat: perintah offline, atau AI dengan API key sendiri
- `lib/features/notification_capture/` — menawarkan pencatatan transaksi dari notifikasi bank dan e-wallet
- `lib/features/backup/` — ekspor dan pemulihan cadangan JSON

## Menjalankan
```bash
flutter pub get
flutter run
```

`lib/core/database/app_database.g.dart` sudah ada di repo. Jalankan ulang code generator hanya setelah mengubah tabel di `tables.dart` atau `app_database.dart`:

```bash
dart run build_runner build
```

Perhatikan peringatannya: kalau `drift_dev` tidak bisa membaca sebuah tabel, ia hanya memberi peringatan dan melewatkan bagian itu. Setiap perubahan tabel juga butuh kenaikan `schemaVersion`, langkah di `onUpgrade`, dan test di `test/core/database/migration_test.dart`.

Menjalankan tes:

```bash
flutter test
cd android && ./gradlew :app:testDebugUnitTest   # parser notifikasi (Kotlin)
```

CI (`.github/workflows/ci.yml`) menjalankan analyzer, semua tes, pengecekan kode generator, dan build debug di setiap pull request.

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
- **Floating icon**: butuh izin *Tampilkan di atas aplikasi lain*. Perilakunya sangat bergantung pada perangkat dan produsen, jadi uji di HP asli. Floating icon tidak ikut terkunci oleh kunci aplikasi. Ketukan membuka menu berisi *Catat*, *Buka Ceila*, *Matikan ikon*, dan sampai 6 pintasan aplikasi yang dipilih sendiri.
- **Pengingat**: izin notifikasi (Android 13+) diminta saat aplikasi dibuka. Pengingat muncul saat tenggat tiba, lalu tugas yang terlambat diingatkan tiap jam lewat alarm latar belakang sampai ditandai selesai, juga saat aplikasi tertutup. Waktunya tidak presisi sampai menit, dan optimasi baterai di beberapa merek HP bisa menundanya. Jika pengingat tidak muncul, matikan optimasi baterai untuk Ceila.
- **Kunci aplikasi**: memakai biometrik atau PIN perangkat, jadi HP harus punya kunci layar. Ceila terkunci saat dibuka dan setiap kali kembali dari latar belakang. Selama kunci aktif, tangkapan layar diblokir dan isi aplikasi tidak tampil di daftar aplikasi terakhir.
- **Asisten**: bawaannya offline dan hanya memahami perintah singkat. Kalau AI diaktifkan (Gemini atau API yang kompatibel dengan OpenAI), isi chat, memori, dan data yang dibaca asisten dikirim ke penyedia itu. API key disimpan terenkripsi lewat Android Keystore. Mengubah dan menghapus catatan lewat AI selalu butuh konfirmasi. Base URL harus `https`, kecuali server di jaringan lokal.
- **Deteksi transaksi**: butuh izin *Akses notifikasi*. Notifikasi dibaca di perangkat, dan transaksi baru disimpan setelah tombol *Simpan* ditekan. Setelah Android menyambungkan ulang pembaca notifikasi, Ceila memeriksa notifikasi yang masih ada di panel. Matikan optimasi baterai untuk Ceila supaya tidak sering terputus.
- **Ingatkan setelah bayar**: butuh izin *Akses penggunaan* dan deteksi transaksi yang aktif. Ceila bertanya sekitar 10 detik setelah aplikasi bank atau e-wallet ditinggalkan, kalau dipakai minimal 5 detik dan tidak mengirim notifikasi transaksi. Yang dibaca hanya aplikasi mana yang sedang dibuka, bukan isi layarnya. Gojek dan Shopee tidak ikut dipantau karena lebih sering dibuka bukan untuk membayar.
- **Cadangan**: ekspor berisi semua catatan dan kendaraan, tanpa riwayat chat, memori asisten, dan API key. Pemulihan mengganti semuanya setelah konfirmasi. File yang rusak atau versinya tidak didukung ditolak tanpa mengubah data.
