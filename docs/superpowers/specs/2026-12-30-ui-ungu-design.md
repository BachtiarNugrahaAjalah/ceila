# Tampilan baru Ceila (ungu)

**Tujuan:** Ceila enak dibuka tiap hari dan hal penting langsung terlihat. Data dan fungsi tidak berubah.

## Keputusan pengguna
- Rancangan "susunan baru" disetujui: ringkasan di atas, bagian *Perlu perhatian*, daftar per hari, dan tab Uang serta Kendaraan.
- Warna utama ungu, bukan hijau. Warna kombinasi diserahkan ke perancang.

## Pendekatan
- **Ganti warna saja:** cepat, tetapi tugas penting tetap tenggelam. Tidak dipilih.
- **Susunan baru di atas tema yang ada (dipilih):** semua layar ikut lewat `CeilaColors`, dan hanya Catatan, Uang, Kendaraan, serta navigasi yang disusun ulang.

## Token
| Peran | Terang | Gelap |
|---|---|---|
| Header (ungu terong) | `#3A1A70` | `#2A1650` |
| Tombol utama | `#6233C4` | `#C4A7FF` |
| Latar | `#F7F6FB` | `#14101F` |
| Penanda perhatian (kuning marka) | `#FFC93C` | `#FFC93C` |
| Pemasukan (biru) | `#1857A8` | `#8CBBFF` |
| Pengeluaran (merah raspberi) | `#B3203F` | `#FF8FA3` |

Font: Plus Jakarta Sans, dibundel di aplikasi (lisensi OFL).

## Perilaku
- Angka uang dan kilometer bergulir seperti odometer saat berubah, dan langsung berganti kalau animasi dimatikan di HP.
- *Perlu perhatian* berisi tugas terlambat atau jatuh tempo hari ini, dan servis yang jatuh tempo atau mendekati jadwal.
- Sisa catatan dikelompokkan per tanggal dibuat, dengan selisih uang per hari.
- Tombol kembali dari tab lain menuju tab Catatan dulu.
