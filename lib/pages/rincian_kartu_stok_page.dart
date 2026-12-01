import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/stok_ledger_service.dart';
import '../theme/app_theme.dart';

class RincianKartuStokPage extends StatefulWidget {
  final String itemId;
  final String namaBarang;
  final String kategori;
  final bool isAdmin;

  const RincianKartuStokPage({
    super.key,
    required this.itemId,
    required this.namaBarang,
    required this.kategori,
    required this.isAdmin,
  });

  @override
  State<RincianKartuStokPage> createState() => _RincianKartuStokPageState();
}

class _RincianKartuStokPageState extends State<RincianKartuStokPage> {
  DateTime? _dariTanggal;
  DateTime? _sampaiTanggal;

  @override
  void initState() {
    super.initState();
    StokLedgerService.recalculateItemLedger(widget.itemId);
  }

  int _toInt(dynamic val) => StokLedgerService.parseAngka(val);

  String _fmt(dynamic val) => StokLedgerService.formatRibuan(val);

  DateTime? _extractDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    return null;
  }

  String _tglPendek(DateTime? dt) {
    if (dt == null) return '-';
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final yy = (dt.year % 100).toString().padLeft(2, '0');
    return '$dd-$mm-$yy';
  }

  String _tglPenuh(DateTime dt) {
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    return '$dd-$mm-${dt.year}';
  }

  bool _isSaldoAwal(Map<String, dynamic> d) {
    if (d['sumber_import_csv'] == true) return true;
    final noDoc = (d['no_ckr'] ?? d['no_surat_jalan'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    return noDoc == 'SALDO AWAL';
  }

  bool _inRange(DateTime? dt) {
    if (_dariTanggal == null && _sampaiTanggal == null) return true;
    if (dt == null) return false;
    if (_dariTanggal != null && dt.isBefore(_dariTanggal!)) return false;
    if (_sampaiTanggal != null && dt.isAfter(_sampaiTanggal!)) return false;
    return true;
  }

  Future<void> _pickDate({required bool isDari}) async {
    final initial = isDari
        ? (_dariTanggal ?? _sampaiTanggal ?? DateTime.now())
        : (_sampaiTanggal ?? _dariTanggal ?? DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isDari) {
        _dariTanggal = DateTime(picked.year, picked.month, picked.day);
      } else {
        _sampaiTanggal =
            DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
      }
    });
  }

  Map<String, dynamic> _hitungRincian(
      Map<String, dynamic> itemData,
      List<QueryDocumentSnapshot> allDocs,
      ) {
    final saldoAwalItem = _toInt(itemData['saldo_awal']);
    final namaTarget =
    (itemData['nama_barang'] ?? widget.namaBarang).toString().trim();
    final katTarget =
    (itemData['kategori'] ?? widget.kategori).toString().trim();

    final matched = allDocs.where((doc) {
      final d = (doc.data() as Map<String, dynamic>?) ?? {};
      if ((d['item_id'] ?? '').toString().trim() == widget.itemId) return true;
      final nama = (d['nama_barang'] ?? '').toString().trim();
      final kat = (d['kategori'] ?? '').toString().trim();
      return namaTarget.isNotEmpty &&
          nama.toLowerCase() == namaTarget.toLowerCase() &&
          (katTarget.isEmpty ||
              kat.isEmpty ||
              kat.toLowerCase() == katTarget.toLowerCase());
    }).toList()
      ..sort((a, b) {
        final da = (a.data() as Map<String, dynamic>?) ?? {};
        final db = (b.data() as Map<String, dynamic>?) ?? {};
        final aAwal = _isSaldoAwal(da);
        final bAwal = _isSaldoAwal(db);
        if (aAwal != bAwal) return aAwal ? -1 : 1;
        final ta = _extractDate(da['tanggal']) ?? DateTime(1970);
        final tb = _extractDate(db['tanggal']) ?? DateTime(1970);
        return ta.compareTo(tb);
      });

    final List<dynamic> entries = [];
    final hasAwalDoc = matched.any(
          (doc) => _isSaldoAwal((doc.data() as Map<String, dynamic>?) ?? {}),
    );

    if (!hasAwalDoc && saldoAwalItem != 0) {
      final dt = _extractDate(itemData['updated_at']) ?? DateTime.now();
      entries.add({
        'is_awal': true,
        'dt': dt,
        'no_surat': 'SALDO AWAL',
        'masuk': saldoAwalItem > 0 ? saldoAwalItem : 0,
        'keluar': saldoAwalItem < 0 ? saldoAwalItem.abs() : 0,
        'keterangan': 'Saldo awal import CSV',
      });
    }

    for (final doc in matched) {
      final d = (doc.data() as Map<String, dynamic>?) ?? {};
      final isAwal = _isSaldoAwal(d);
      final tipe = (d['tipe'] ?? '').toString().toLowerCase();
      final qty = _toInt(d['qty']);
      int masuk = _toInt(d['masuk']);
      int keluar = _toInt(d['keluar']);

      if (isAwal) {
        final val = masuk > 0 ? masuk : (qty > 0 ? qty : saldoAwalItem);
        masuk = val > 0 ? val : 0;
        keluar = val < 0 ? val.abs() : 0;
      } else if (masuk == 0 && keluar == 0 && qty > 0) {
        if (tipe == 'keluar') {
          keluar = qty;
        } else {
          masuk = qty;
        }
      }

      final ketRaw = (d['keterangan'] ?? '').toString().trim();
      entries.add({
        'is_awal': isAwal,
        'dt': _extractDate(d['tanggal']),
        'no_surat': isAwal
            ? 'SALDO AWAL'
            : (d['no_ckr'] ?? d['no_surat_jalan'] ?? '-').toString(),
        'masuk': masuk,
        'keluar': keluar,
        'keterangan':
        ketRaw.isEmpty ? (isAwal ? 'Saldo awal import CSV' : '-') : ketRaw,
      });
    }

    int saldoAwal = 0;
    int totalMasuk = 0;
    int totalKeluar = 0;
    int running = 0;
    final List<dynamic> rows = [];

    for (final rawEntry in entries) {
      final e = rawEntry as Map<String, dynamic>;
      final isAwal = e['is_awal'] == true;
      final masuk = _toInt(e['masuk']);
      final keluar = _toInt(e['keluar']);
      running = running + masuk - keluar;

      if (isAwal) {
        saldoAwal += masuk - keluar;
      } else {
        totalMasuk += masuk;
        totalKeluar += keluar;
      }

      if (_inRange(e['dt'] as DateTime?)) {
        rows.add({
          'is_awal': isAwal,
          'tanggal': _tglPendek(e['dt'] as DateTime?),
          'no_surat': e['no_surat'],
          'masuk': masuk,
          'keluar': keluar,
          'saldo': running,
          'keterangan': e['keterangan'],
        });
      }
    }

    return {
      'saldo_awal': saldoAwal,
      'masuk': totalMasuk,
      'keluar': totalKeluar,
      'saldo_akhir': running,
      'rows': rows,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgMinimal,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.namaBarang,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              'Kategori: ${widget.kategori}',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Container(
            color: AppColors.surfaceWhite,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pickDate(isDari: true),
                    icon: const Icon(
                      Icons.calendar_today,
                      size: 14,
                      color: AppColors.textMuted,
                    ),
                    label: Text(
                      _dariTanggal == null
                          ? 'Dari tanggal'
                          : _tglPenuh(_dariTanggal!),
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pickDate(isDari: false),
                    icon: const Icon(
                      Icons.calendar_today,
                      size: 14,
                      color: AppColors.textMuted,
                    ),
                    label: Text(
                      _sampaiTanggal == null
                          ? 'Sampai tanggal'
                          : _tglPenuh(_sampaiTanggal!),
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (_dariTanggal != null || _sampaiTanggal != null)
                  IconButton(
                    color: AppColors.textMuted,
                    onPressed: () => setState(() {
                      _dariTanggal = null;
                      _sampaiTanggal = null;
                    }),
                    icon: const Icon(Icons.close, size: 18),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: StreamBuilder<DocumentSnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('items')
                  .doc(widget.itemId)
                  .snapshots(),
              builder: (context, itemSnap) {
                return StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('kartu_stok')
                      .snapshots(),
                  builder: (context, ledgerSnap) {
                    if (!ledgerSnap.hasData &&
                        ledgerSnap.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    final itemData =
                        (itemSnap.data?.data() as Map<String, dynamic>?) ?? {};
                    final data = _hitungRincian(
                      itemData,
                      ledgerSnap.data?.docs ?? [],
                    );
                    final List<dynamic> rows =
                        (data['rows'] as List<dynamic>?) ?? [];

                    return Column(
                      children: [
                        Container(
                          color: AppColors.headerSteel,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          child: const Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: Text(
                                  'Tanggal',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  'No. Surat Jalan',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 1,
                                child: Text(
                                  'Masuk',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 1,
                                child: Text(
                                  'Keluar',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 1,
                                child: Text(
                                  'Saldo',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  'Keterangan',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: rows.isEmpty
                              ? const Center(
                            child: Text(
                              'Belum ada rincian pemindahan pada rentang ini.',
                              style: TextStyle(color: AppColors.textMuted),
                            ),
                          )
                              : ListView.separated(
                            itemCount: rows.length,
                            separatorBuilder: (_, _) =>
                            const Divider(height: 1),
                            itemBuilder: (context, i) {
                              final r = rows[i] as Map<String, dynamic>;
                              final isAwal = r['is_awal'] == true;
                              final masuk = _toInt(r['masuk']);
                              final keluar = _toInt(r['keluar']);
                              return Container(
                                color: isAwal
                                    ? AppColors.saldoAwalTint
                                    : AppColors.surfaceWhite,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 9,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      flex: 2,
                                      child: Text(
                                        '${r['tanggal']}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: Text(
                                        '${r['no_surat']}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textPrimary,
                                          fontWeight: isAwal
                                              ? FontWeight.w600
                                              : FontWeight.normal,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Expanded(
                                      flex: 1,
                                      child: Text(
                                        masuk > 0
                                            ? '+${_fmt(masuk)}'
                                            : '0',
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 1,
                                      child: Text(
                                        keluar > 0
                                            ? '-${_fmt(keluar)}'
                                            : '0',
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 1,
                                      child: Text(
                                        _fmt(r['saldo']),
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textPrimary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: Text(
                                        '${r['keterangan']}',
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textMuted,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}