# Aplikasi Manajemen Stok & Pemindahan Barang

Aplikasi mobile berbasis **Flutter** dan **Cloud Firestore** untuk mencatat kartu stok per kategori, mengelola surat jalan/pemindahan barang, menyinkronkan mutasi gudang rusak ke kategori utama, serta menghitung ulang saldo stok berjalan secara otomatis.

## Fitur Utama
- **Kartu Stok per Kategori:** Menampilkan daftar barang pada kategori tertentu beserta stok akhir dan riwayat mutasi masuk/keluar.
- **Input Pemindahan Barang:** Pencatatan mutasi barang berdasarkan tanggal, jenis mutasi, kategori, dan nomor surat jalan dengan tombol simpan yang tetap mudah dijangkau di bagian bawah layar.
- **Daftar & Rincian Surat Jalan:** Pengurutan nomor surat jalan, penambahan/pengubahan/penghapusan item, serta penghapusan surat jalan dengan perhitungan ulang stok.
- **Sinkronisasi Mutasi Gudang Rusak (`RSK - CKR`):** Menyinkronkan mutasi dari kategori gudang rusak (`GUDANG RUSAK KIPAS`, `GUDANG RUSAK LAMPU`, `GUDANG RUSAK SAKLAR`) ke kategori utama pasangannya (`KIPAS`, `LAMPU`, `SAKLAR`) dan memperbarui saldo ledger terkait.
- **Kalkulasi Ledger Otomatis (`StokLedgerService`):** Parsing angka yang aman serta hitung ulang saldo masuk, keluar, dan `stok_akhir` secara konsisten.

## Teknologi yang Digunakan
- **Framework & Bahasa:** Flutter, Dart
- **Backend / Database:** Cloud Firestore

## Struktur Utama Proyek
- `lib/pages/main_shell_page.dart` — Navigasi utama aplikasi.
- `lib/pages/pemindahan_barang_page.dart` — Daftar surat jalan dan pencarian/navigasi input.
- `lib/pages/input_pemindahan_page.dart` — Form input pemindahan barang dan keranjang item.
- `lib/pages/rincian_pemindahan_page.dart` — Rincian item dalam surat jalan serta aksi ubah/hapus.
- `lib/pages/kartu_stok_page.dart` — Tampilan kartu stok dan saldo barang per kategori.
- `lib/services/stok_ledger_service.dart` — Logika parsing angka, sinkronisasi mutasi rusak, dan hitung ulang saldo stok.

## Catatan Portofolio
Repositori ini disusun sebagai bagian dari portofolio pengembangan aplikasi mobile. File konfigurasi sensitif dan artefak build tidak disertakan pada repositori publik.