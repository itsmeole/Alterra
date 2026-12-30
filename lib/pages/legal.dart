import 'package:flutter/material.dart';

import '../prefs.dart';

const privacyTitle = 'Kebijakan Privasi';
const termsTitle = 'Persyaratan Layanan';

const _updated = 'Terakhir diperbarui: 30 Desember 2026';
const _developer = 'Leonard Putra Sanjaya';
const _contact = 'Nama: $_developer\nEmail: leoadventure01@gmail.com';

// Every statement here must stay true to what the app really does: update it with the code.
const _privacyIntro =
    'Aplikasi Alterra (“Aplikasi”) dikembangkan oleh $_developer (“kami”). Aplikasi adalah '
    'pengelola tugas dan berkas untuk HP Android.\n\n'
    'Kebijakan Privasi ini menjelaskan data apa yang dibaca Aplikasi, untuk apa, di mana '
    'disimpan, dan hak Anda atas data tersebut.';

const _privacy = [
  (
    '1. Informasi yang Kami Kumpulkan',
    'Kami tidak mengumpulkan data pribadi. Aplikasi tidak memiliki akun atau pendaftaran, dan '
        'tidak mengirim data ke server kami.'
  ),
  (
    '2. Data yang Dibaca di Perangkat',
    'Untuk menjalankan fiturnya, Aplikasi membaca data berikut langsung di HP Anda:\n\n'
        '• Daftar aplikasi terpasang, proses yang berjalan, dan pemicu startup.\n'
        '• Nama, ukuran, tanggal, dan isi berkas yang Anda kelola, buka, arsipkan, atau kirim.\n'
        '• Info perangkat: model, versi Android, CPU, GPU, memori, penyimpanan, suhu, baterai, '
        'dan lalu lintas jaringan (jumlah byte, bukan isinya).\n'
        '• Teks yang tampil di layar saat Anda menekan tombol pelacak, untuk mencari path folder.\n'
        '• Papan klip, hanya saat Anda memilih membuka path dari papan klip.'
  ),
  (
    '3. Cara Kami Menggunakan Informasi',
    'Data tersebut hanya dipakai untuk menampilkan dan menjalankan fitur yang Anda minta. Kami '
        'tidak memakainya untuk iklan, tidak menjualnya, dan tidak memasang layanan analitik atau '
        'iklan pihak ketiga.'
  ),
  (
    '4. Izin dan Akses di Perangkat',
    '• Akses semua berkas: mengelola berkas dan membuat atau mengekstrak arsip.\n'
        '• ADB, Shizuku, atau root (opsional): melihat proses, memaksa berhenti, mengatur '
        'startup, pengaturan blokir iklan, dan membuka folder yang dibatasi.\n'
        '• Tampilan di atas aplikasi lain: tombol pelacak.\n'
        '• Notifikasi: memasukkan kode penyambungan dan menandai pelacak yang aktif.\n'
        '• Daftar semua aplikasi: tab Proses dan Startup.\n'
        '• Jaringan: menemukan dan menyambung ADB.\n\n'
        'Aplikasi tidak meminta akses lokasi, kontak, kamera, mikrofon, atau SMS.'
  ),
  (
    '5. Penyimpanan dan Keamanan Data',
    '• Persetujuan Anda, warna aksen, dan kunci penyambungan ADB disimpan di penyimpanan '
        'pribadi Aplikasi, dan tidak ikut dicadangkan ke cloud.\n'
        '• Salinan sementara untuk pratinjau dan pengiriman disimpan di cache Aplikasi.\n'
        '• Berkas yang dihapus ke Sampah dipindahkan ke folder .AlterraSampah sampai Anda '
        'menghapusnya.\n\n'
        'Fitur “Gunakan tanpa Wi-Fi” membuka port ADB di HP. Perangkat lain di jaringan yang '
        'sama dapat mencoba menyambung dan tetap memerlukan izin Anda. Matikan fitur ini di '
        'jaringan yang tidak Anda percaya.'
  ),
  (
    '6. Berbagi Informasi',
    '• Berkas hanya keluar dari Aplikasi saat Anda sendiri mengirim atau membukanya di aplikasi '
        'lain.\n'
        '• Jika DNS anti-iklan dinyalakan, permintaan DNS dari HP diproses server AdGuard sesuai '
        'kebijakan privasi mereka.\n\n'
        'Selain itu kami tidak membagikan data kepada pihak mana pun, karena kami tidak '
        'menerimanya.'
  ),
  (
    '7. Data Anak',
    'Aplikasi tidak mengumpulkan data pribadi, termasuk dari anak. Pengguna di bawah 18 tahun '
        'sebaiknya memakai fitur hapus dan pengaturan sistem dengan pendampingan orang tua atau '
        'wali.'
  ),
  (
    '8. Hak Pengguna dan Penghapusan Data',
    'Sesuai Undang-Undang Nomor 27 Tahun 2022 tentang Pelindungan Data Pribadi, Anda berhak '
        'mengetahui, memperbaiki, dan menghapus data pribadi Anda. Data Alterra ada di HP Anda:\n\n'
        '• Hapus data atau copot Aplikasi untuk menghilangkan pengaturan dan kunci ADB.\n'
        '• Cabut izin di Setelan Android kapan saja.\n'
        '• Kosongkan folder .AlterraSampah bila tidak dibutuhkan lagi.'
  ),
  (
    '9. Perubahan Kebijakan',
    'Kebijakan ini dapat diperbarui bersama versi baru Aplikasi, dengan memperbarui tanggal '
        '“Terakhir diperbarui”.'
  ),
  (
    '10. Kontak',
    'Jika Anda memiliki pertanyaan, permintaan, atau keluhan terkait kebijakan privasi ini, '
        'silakan hubungi:\n\n$_contact'
  ),
];

const _termsIntro =
    'Aplikasi Alterra (“Aplikasi”) dikembangkan oleh $_developer (“kami”). Aplikasi membantu '
    'memantau HP, mengelola proses dan startup, mengelola berkas dan arsip, serta mengurangi '
    'iklan.\n\n'
    'Dengan menggunakan Aplikasi, Anda menyetujui Persyaratan Layanan ini. Jika tidak setuju, '
    'mohon tidak menggunakan Aplikasi.';

const _terms = [
  (
    '1. Penggunaan Aplikasi',
    'Aplikasi boleh digunakan pada perangkat milik Anda, atau yang pemiliknya mengizinkan. Anda '
        'bertanggung jawab atas setiap tindakan yang Anda jalankan, termasuk memastikan berkas '
        'dan aplikasi yang dipilih sudah benar.'
  ),
  (
    '2. Larangan',
    'Anda dilarang:\n\n'
        '• Mengakses, menyalin, atau menyebarkan berkas dan data orang lain tanpa izin.\n'
        '• Memakai Aplikasi untuk memata-matai atau merusak perangkat.\n'
        '• Menyebarkan versi Aplikasi yang diubah dengan nama Alterra tanpa izin tertulis.'
  ),
  (
    '3. Akses Lanjutan (ADB, Shizuku, Root)',
    'Akses ini memberi Aplikasi kemampuan yang tidak dimiliki aplikasi biasa, dan bersifat '
        'opsional. Sebagian aplikasi, misalnya perbankan, dapat menolak berjalan saat debugging '
        'aktif. Matikan ADB dan debugging sebelum memakainya.'
  ),
  (
    '4. Risiko Penggunaan',
    '• Menghapus permanen tidak bisa dibatalkan.\n'
        '• Menghentikan, membatasi, atau mematikan aplikasi sistem bisa membuat notifikasi, '
        'alarm, atau fungsi HP lain terganggu.\n'
        '• Pengaturan DNS dan layanan yang dimatikan tetap berlaku setelah Aplikasi dicopot. '
        'Kembalikan dulu lewat Pengaturan Aplikasi.\n'
        '• Pemulihan berkas yang hilang tidak dijamin berhasil.\n\n'
        'Cadangkan berkas penting sebelum mengubah apa pun.'
  ),
  (
    '5. Blokir Iklan',
    'Fitur ini mengurangi iklan, tidak menjamin menghilangkan semuanya. Sebagian HP tidak '
        'mengizinkan layanan bawaan dimatikan, dan sebagian aplikasi bisa terganggu oleh DNS '
        'anti-iklan.'
  ),
  (
    '6. Data dan Privasi',
    'Pengolahan data dijelaskan dalam Kebijakan Privasi, yang merupakan bagian dari Persyaratan '
        'Layanan ini.'
  ),
  (
    '7. Hak Cipta',
    'Nama, logo, dan tampilan Alterra milik pengembang. Komponen pihak ketiga, antara lain '
        'Flutter, libadb-android, Shizuku, dan 7-Zip-JBinding, tetap milik pemiliknya sesuai '
        'lisensi masing-masing.'
  ),
  (
    '8. Ketersediaan Layanan',
    'Kemampuan tiap fitur bergantung pada merek HP dan versi Android. Kami berupaya memperbaiki '
        'gangguan, tetapi tidak menjamin Aplikasi bebas kesalahan atau cocok di semua perangkat.'
  ),
  (
    '9. Batasan Tanggung Jawab',
    'Aplikasi disediakan “sebagaimana adanya”. Sejauh diizinkan hukum, kami tidak bertanggung '
        'jawab atas kehilangan data, gangguan perangkat, atau kerugian lain akibat penggunaan '
        'Aplikasi.'
  ),
  (
    '10. Perubahan Persyaratan',
    'Persyaratan ini dapat diubah bersama versi baru Aplikasi, dengan memperbarui tanggal '
        '“Terakhir diperbarui”. Dengan tetap menggunakan Aplikasi, Anda menyetujui perubahannya.'
  ),
  (
    '11. Hukum yang Berlaku',
    'Persyaratan ini tunduk pada hukum Negara Republik Indonesia. Perselisihan diselesaikan '
        'lebih dahulu secara musyawarah.'
  ),
  (
    '12. Kontak',
    'Jika Anda memiliki pertanyaan, permintaan, atau keluhan terkait persyaratan ini, silakan '
        'hubungi:\n\n$_contact'
  ),
];

void openLegal(BuildContext context, String title) => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) {
          final privacy = title == privacyTitle;
          final text = Theme.of(context).textTheme;
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: SelectionArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  Text(_updated, style: text.bodySmall),
                  const SizedBox(height: 12),
                  Text(privacy ? _privacyIntro : _termsIntro),
                  for (final (heading, body) in privacy ? _privacy : _terms) ...[
                    const SizedBox(height: 24),
                    Text(heading, style: text.titleMedium),
                    const SizedBox(height: 8),
                    Text(body),
                  ],
                  const SizedBox(height: 32),
                  Text('© 2026 Alterra. Semua hak dilindungi.', style: text.bodySmall),
                ],
              ),
            ),
          );
        },
      ),
    );

/// Shown until the person agrees, before anything else in the app starts.
class ConsentPage extends StatefulWidget {
  const ConsentPage({super.key});

  @override
  State<ConsentPage> createState() => _ConsentPageState();
}

class _ConsentPageState extends State<ConsentPage> {
  bool _checked = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(),
                Text('Selamat datang di Alterra',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall),
                const Spacer(),
                for (final title in [privacyTitle, termsTitle])
                  ListTile(
                    title: Text(title),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openLegal(context, title),
                  ),
                CheckboxListTile(
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Saya menyetujui keduanya'),
                  value: _checked,
                  onChanged: (value) => setState(() => _checked = value!),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _checked ? prefs.accept : null,
                  child: const Text('Lanjut'),
                ),
              ],
            ),
          ),
        ),
      );
}
