# Alterra

Task manager bergaya laptop untuk HP Android, dibuat dengan Flutter dan Kotlin.
Memantau perangkat, mengatur proses dan startup, mengelola berkas dan arsip, membersihkan
cache, dan mengurangi iklan. Tanpa akun, tanpa iklan, tanpa analitik, tanpa root.

## Fitur

| Bagian | Tanpa ADB | Dengan ADB |
| --- | --- | --- |
| Performa | CPU (perkiraan), RAM, penyimpanan, jaringan, baterai, info perangkat | pemakaian CPU per inti, suhu, GPU |
| Bersihkan | file APK di Download dan Sampah | proses latar dan cache aplikasi |
| Proses | daftar aplikasi aktif, pintasan ke Setelan | CPU dan memori per proses, paksa berhenti |
| Startup | melihat aplikasi dengan pemicu boot | membatasi aktivitas latar belakang |
| Berkas | jelajah, salin, pindah, ganti nama, hapus, Sampah, arsip (butuh izin akses semua berkas) | `Android/data` dan folder terbatas |
| Blokir iklan sistem | - | DNS anti-iklan, mematikan layanan iklan dan analitik bawaan |

Data yang tidak disediakan HP (misalnya beban GPU) tidak ditampilkan.

### File manager

- Tekan lama untuk memilih banyak: Kirim, Pindah, Salin, Hapus, Lainnya.
- Menempel tidak pernah menimpa; nama yang bentrok menjadi `nama (1)`.
- Arsip: ekstrak ZIP, 7z, RAR/RAR5, TAR, GZ, dan lainnya; kompres ZIP atau 7z, dengan kata sandi.
  Untuk berkas sensitif pakai 7z.
- Menu berkas: cari nama, peta penyimpanan, folder tersembunyi, berkas tanpa ekstensi, rentang
  tanggal, deteksi jenis berkas, dan pelacak folder.
- Pemindaian besar bisa memakan hampir satu menit pada penyimpanan berisi ratusan ribu berkas.

- Tampilan daftar atau kisi dengan gambar kecil.
- **Sampah HP**: foto dan video yang dihapus galeri tetapi belum kedaluwarsa, bisa dipulihkan
  atau dihapus permanen.

### Analisis penyimpanan

Di tab Performa: berkas di atas 20 MB, berkas ganda di atas 1 MB (isi dibandingkan, satu salinan
selalu disisakan), dan ukuran media WhatsApp per folder. Cadangan chat ditandai.

### Pelacak folder

Menu berkas, **Pelacak**. Di atas File Manager bawaan, tekan tombol **PATH** untuk melihat dan
menyalin lokasi folder yang sedang dibuka. Seret ke bawah tengah untuk menutup.

## Menyambungkan ADB

Buka **Pengaturan** (ikon gerigi):

1. Nyalakan Wi-Fi.
2. Tekan **Sambungkan**, lalu aktifkan **Proses debug nirkabel**.
3. Pilih **Sambungkan perangkat dengan kode penyambungan**.
4. Ketik kodenya di notifikasi Alterra.

Setelah HP direstart, cukup nyalakan Wi-Fi dan debug nirkabel. Shizuku dan root tersedia
sebagai cadangan.

## Hal yang perlu diketahui

- **Gunakan tanpa Wi-Fi** membuka port ADB di jaringan. Matikan di jaringan yang tidak dipercaya.
- Sebagian aplikasi perbankan menolak jalan saat debugging aktif. Tekan **Matikan ADB** dan
  matikan debugging lebih dulu.
- DNS anti-iklan dan layanan yang dimatikan tetap berlaku setelah aplikasi dicopot.
- Menghapus cache tidak menghapus login atau data, tetapi aplikasi akan memuat ulang isinya.
- Menutup proses latar hanya berefek sementara; Android mengelola RAM sendiri.
- Hanya Android. Perilaku fitur sistem berbeda antar merek dan versi.

## Build

```powershell
flutter build apk --release --split-per-abi --target-platform android-arm64,android-arm
```

Hasilnya di `build/app/outputs/flutter-apk/`: `app-arm64-v8a-release.apk` untuk HP sekarang pada
umumnya dan `app-armeabi-v7a-release.apk` untuk HP 32-bit. Salinan untuk dibagikan ada di `dist/`.

APK ditandatangani dengan kunci debug di komputer pembuat. Pembaruan harus dibuat di komputer
yang sama, dan naikkan `version` di `pubspec.yaml` tiap membagikan versi baru.

Butuh Android 7 ke atas. Penyambungan ADB nirkabel dan izin akses semua berkas butuh
Android 11 ke atas.

```powershell
flutter test
```

## Struktur

| Lokasi | Isi |
| --- | --- |
| `lib/pages/` | layar aplikasi |
| `lib/system.dart` | jembatan ke sisi Android |
| `lib/parsers.dart`, `lib/file_ops.dart` | pengolah keluaran dan perintah berkas, diuji di `test/` |
| `android/app/src/main/kotlin/` | ADB, arsip, pelacak folder, info perangkat |

## Kredit

- Animasi "Rocket in space" oleh Ilya Pavlov dan "success check" oleh Deepak Suthar, dari
  [LottieFiles](https://lottiefiles.com) (Lottie Simple License).
- Komponen: Flutter, libadb-android, Shizuku, 7-Zip-JBinding-4Android, lottie, video_player.

Pengembang: Leonard Putra Sanjaya.
