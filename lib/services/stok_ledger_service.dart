import 'package:cloud_firestore/cloud_firestore.dart';

class StokLedgerService {
  /// Mengubah nilai angka (termasuk ribuan berkoma seperti "1,200" atau bertitik
  /// seperti "1.200") menjadi int secara aman.
  static int parseAngka(dynamic val) {
    if (val == null) return 0;
    if (val is int) return val;
    if (val is num) return val.toInt();

    String raw = val.toString().trim();
    if (raw.isEmpty) return 0;

    raw = raw.replaceAll('\u00A0', '').replaceAll(' ', '').replaceAll('"', '');
    final bool isNegative = raw.startsWith('-');

    if (RegExp(r'^-?\d{1,3}(,\d{3})+$').hasMatch(raw)) {
      raw = raw.replaceAll(',', '');
    } else if (RegExp(r'^-?\d{1,3}(\.\d{3})+$').hasMatch(raw)) {
      raw = raw.replaceAll('.', '');
    } else if (raw.contains(',') && raw.contains('.')) {
      final lastComma = raw.lastIndexOf(',');
      final lastDot = raw.lastIndexOf('.');
      if (lastComma > lastDot) {
        raw = raw.substring(0, lastComma).replaceAll('.', '');
      } else {
        raw = raw.substring(0, lastDot).replaceAll(',', '');
      }
    } else if (RegExp(r',\d{1,2}$').hasMatch(raw)) {
      raw = raw.replaceAll(RegExp(r',\d{1,2}$'), '').replaceAll('.', '');
    }

    final digitsOnly = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) return 0;

    final parsed = int.tryParse(digitsOnly) ?? 0;
    return isNegative ? -parsed : parsed;
  }

  /// Memformat angka bulat menjadi ribuan dengan pemisah titik (default: "12.000")
  /// atau koma ("12,000") khusus untuk tampilan di UI.
  static String formatRibuan(dynamic val, {String separator = '.'}) {
    final int angka = val is int ? val : parseAngka(val);
    final bool isNegative = angka < 0;
    final String digits = angka.abs().toString();

    final String formatted = digits.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
          (match) => separator,
    );

    return isNegative ? '-$formatted' : formatted;
  }

  static String _normNama(String s) =>
      s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  static String? targetKategoriFromRusak(String kategoriAsal) {
    switch (kategoriAsal.trim().toUpperCase()) {
      case 'GUDANG RUSAK SAKLAR':
        return 'SAKLAR';
      case 'GUDANG RUSAK LAMPU':
        return 'LAMPU';
      case 'GUDANG RUSAK KIPAS':
        return 'KIPAS';
      default:
        return null;
    }
  }

  static bool isRskToCkr(Map<String, dynamic> d) {
    final arah = (d['arah_mutasi'] ?? d['keterangan'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    if (arah.contains('RSK - CKR') || arah.contains('RSK-CKR')) {
      return true;
    }
    final noSurat = (d['no_surat_jalan'] ?? d['no_ckr'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    return noSurat.startsWith('RSK-CKR');
  }

  /// Mencari ID dokumen barang di `items` pada kategori tujuan berdasarkan nama barang.
  static Future<String?> findMatchingItemId({
    required String targetKategori,
    required String namaBarang,
  }) async {
    final normTarget = _normNama(namaBarang);
    if (normTarget.isEmpty) return null;

    final snap = await FirebaseFirestore.instance
        .collection('items')
        .where('kategori', isEqualTo: targetKategori.trim())
        .get();

    for (final doc in snap.docs) {
      final d = doc.data();
      final nama = _normNama((d['nama_barang'] ?? '').toString());
      if (nama == normTarget) {
        return doc.id;
      }
    }
    return null;
  }

  /// Menyinkronkan dokumen mutasi masuk `RSK-CKR` ke kategori utama tujuan
  /// (misalnya `GUDANG RUSAK KIPAS` -> `KIPAS`) dan menghitung ulang ledger
  /// pada item asal maupun item tujuan.
  static Future<void> syncRskMutasiToTargetCategory({
    required String kategoriAsal,
    required String namaBarang,
    required String noSuratJalan,
    required int qty,
    required String keterangan,
    required String dibuatOleh,
    required Timestamp tanggal,
    String? asalItemId,
  }) async {
    final targetKategori = targetKategoriFromRusak(kategoriAsal);
    if (targetKategori == null) return;

    final targetItemId = await findMatchingItemId(
      targetKategori: targetKategori,
      namaBarang: namaBarang,
    );
    if (targetItemId == null || targetItemId.isEmpty) return;

    final db = FirebaseFirestore.instance;
    final cleanNoSurat = noSuratJalan.trim();

    final existingSnap = await db
        .collection('kartu_stok')
        .where('item_id', isEqualTo: targetItemId)
        .where('no_surat_jalan', isEqualTo: cleanNoSurat)
        .get();

    final payload = <String, dynamic>{
      'item_id': targetItemId,
      'kategori': targetKategori,
      'nama_barang': namaBarang.trim(),
      'no_ckr': cleanNoSurat,
      'no_surat_jalan': cleanNoSurat,
      'tipe': 'masuk',
      'arah_mutasi': 'RSK - CKR',
      'mutasi_rusak': true,
      'qty': qty,
      'masuk': qty,
      'keluar': 0,
      'keterangan': keterangan.trim(),
      'dibuat_oleh': dibuatOleh,
      'tanggal': tanggal,
      'updated_at': FieldValue.serverTimestamp(),
    };

    if (existingSnap.docs.isNotEmpty) {
      await existingSnap.docs.first.reference.update(payload);
    } else {
      await db.collection('kartu_stok').add(payload);
    }

    await recalculateItemLedger(targetItemId);
    if (asalItemId != null &&
        asalItemId.isNotEmpty &&
        asalItemId != targetItemId) {
      await recalculateItemLedger(asalItemId);
    }
  }

  static DateTime _extractDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  static bool _isSaldoAwalDoc(Map<String, dynamic> d) {
    if (d['sumber_import_csv'] == true) return true;
    final noDoc = (d['no_ckr'] ?? d['no_surat_jalan'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    return noDoc == 'SALDO AWAL';
  }

  /// Menghitung ulang saldo berjalan pada koleksi `kartu_stok` untuk `itemId`
  /// dimulai dari SALDO AWAL (jika ada), lalu setiap transaksi pemindahan berikutnya.
  static Future<int> recalculateItemLedger(String itemId) async {
    final db = FirebaseFirestore.instance;
    final itemRef = db.collection('items').doc(itemId);
    final itemSnap = await itemRef.get();
    final itemData = itemSnap.data() ?? {};

    final byIdSnap = await db
        .collection('kartu_stok')
        .where('item_id', isEqualTo: itemId)
        .get();

    final allDocs = byIdSnap.docs.toList()
      ..sort((a, b) {
        final da = a.data();
        final dbData = b.data();

        final aAwal = _isSaldoAwalDoc(da);
        final bAwal = _isSaldoAwalDoc(dbData);
        if (aAwal != bAwal) return aAwal ? -1 : 1;

        final tA = _extractDate(da['tanggal']);
        final tB = _extractDate(dbData['tanggal']);
        final cmp = tA.compareTo(tB);
        if (cmp != 0) return cmp;
        return a.id.compareTo(b.id);
      });

    int runningSaldo = 0;
    WriteBatch batch = db.batch();
    int ops = 0;

    for (final doc in allDocs) {
      final d = doc.data();
      final isAwal = _isSaldoAwalDoc(d);
      final tipe = (d['tipe'] ?? '').toString().trim().toLowerCase();
      final qty = parseAngka(d['qty']);

      int masuk = parseAngka(d['masuk']);
      int keluar = parseAngka(d['keluar']);

      if (isAwal) {
        final awalQty = masuk > 0
            ? masuk
            : (qty > 0 ? qty : parseAngka(itemData['saldo_awal']));
        masuk = awalQty;
        keluar = 0;
        runningSaldo = awalQty;
      } else {
        if (masuk == 0 && keluar == 0 && qty > 0) {
          if (tipe == 'keluar') {
            keluar = qty;
          } else {
            masuk = qty;
          }
        }
        runningSaldo = runningSaldo + masuk - keluar;
      }

      batch.update(doc.reference, {
        'masuk': masuk,
        'keluar': keluar,
        'saldo': runningSaldo,
        'saldo_setelah': runningSaldo,
      });

      ops++;
      if (ops >= 400) {
        await batch.commit();
        batch = db.batch();
        ops = 0;
      }
    }

    if (ops > 0) {
      await batch.commit();
    }

    if (allDocs.isEmpty && itemSnap.exists) {
      runningSaldo = parseAngka(itemData['saldo_awal']);
    }

    if (itemSnap.exists) {
      await itemRef.update({
        'stok_akhir': runningSaldo,
        'updated_at': FieldValue.serverTimestamp(),
      });
    }

    return runningSaldo;
  }
}