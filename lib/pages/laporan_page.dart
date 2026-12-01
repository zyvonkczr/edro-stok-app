import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../models/stok_categories.dart';
import '../services/excel_file_action_service.dart';
import '../services/stok_ledger_service.dart';
import '../theme/app_theme.dart';

class LaporanPage extends StatefulWidget {
  final String username;
  final bool isAdmin;
  final VoidCallback? onLogout;

  const LaporanPage({
    super.key,
    required this.username,
    required this.isAdmin,
    this.onLogout,
  });

  @override
  State<LaporanPage> createState() => LaporanPageState();
}

class LaporanPageState extends State<LaporanPage> {
  static const String _pilihKategoriLabel = 'PILIH KATEGORI';

  String _selectedCategory = _pilihKategoriLabel;
  String? _selectedItemName;
  final TextEditingController _cariBarangCtrl = TextEditingController();
  String _queryBarang = '';

  DateTime? _dariTanggal;
  DateTime? _sampaiTanggal;
  bool _isExporting = false;
  bool _isProcessingCsv = false;

  Map<String, dynamic>? _activeSingleItemData;
  List<dynamic> _activeSingleRows = [];

  void triggerImportCsv() => _importCsv();
  void triggerExportCsv() => _exportCsv();
  void triggerExportPerItemExcel() => _exportPerItemExcel();

  @override
  void initState() {
    super.initState();
    _cariBarangCtrl.addListener(() {
      final text = _cariBarangCtrl.text.trim();
      if (!mounted) return;
      setState(() {
        _queryBarang = text;
        if (_selectedItemName != null &&
            _selectedItemName!.toLowerCase() != text.toLowerCase()) {
          _selectedItemName = null;
          _activeSingleItemData = null;
          _activeSingleRows = [];
        }
      });
    });
  }

  @override
  void dispose() {
    _cariBarangCtrl.dispose();
    super.dispose();
  }

  void _resetPilihanBarang() {
    _cariBarangCtrl.clear();
    if (!mounted) return;
    setState(() {
      _queryBarang = '';
      _selectedItemName = null;
      _activeSingleItemData = null;
      _activeSingleRows = [];
    });
  }

  int _toInt(dynamic val) => StokLedgerService.parseAngka(val);

  String _fmt(dynamic val) => StokLedgerService.formatRibuan(val);

  String _rapikanNama(String raw) =>
      raw.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();

  Map<String, dynamic> _docMap(DocumentSnapshot doc) {
    final raw = doc.data();
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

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

  String _periodeText() {
    if (_dariTanggal == null && _sampaiTanggal == null) {
      return 'Semua Tanggal';
    }
    final dari = _dariTanggal != null ? _tglPenuh(_dariTanggal!) : 'Awal';
    final sampai = _sampaiTanggal != null ? _tglPenuh(_sampaiTanggal!) : 'Akhir';
    return '$dari s/d $sampai';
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

  Future<String?> _pilihDirektoriTujuan({
    required String judulDialog,
  }) async {
    final selectedDir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: judulDialog,
    );
    if (selectedDir != null && selectedDir.trim().isNotEmpty) {
      return selectedDir;
    }

    if (!mounted) return null;
    final gunakanDefault = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lokasi Tidak Dipilih'),
        content: const Text(
          'Folder tujuan belum dipilih. Simpan file ke direktori dokumen aplikasi?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Simpan Default'),
          ),
        ],
      ),
    );

    if (gunakanDefault != true) return null;
    final fallbackDir = await getApplicationDocumentsDirectory();
    return fallbackDir.path;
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

  String _escapeCsv(String input) {
    final needsQuote = input.contains(',') ||
        input.contains(';') ||
        input.contains('"') ||
        input.contains('\n') ||
        input.contains('\r');
    final escaped = input.replaceAll('"', '""');
    return needsQuote ? '"$escaped"' : escaped;
  }

  List<String> _parseCsvLine(String line) {
    final result = <String>[];
    final current = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if ((ch == ';' || ch == ',' || ch == '\t') && !inQuotes) {
        result.add(current.toString().trim());
        current.clear();
      } else {
        current.write(ch);
      }
    }
    result.add(current.toString().trim());
    return result;
  }

  Future<({String? itemId, int saldoAwal})> _resolveItemInfo({
    required String kategori,
    required String namaBarang,
    required List<QueryDocumentSnapshot> itemDocs,
  }) async {
    String? itemId;
    int saldoAwal = 0;

    for (final doc in itemDocs) {
      final d = _docMap(doc);
      final id = (d['item_id'] ?? '').toString().trim();
      if (id.isNotEmpty) {
        itemId = id;
        break;
      }
    }

    final db = FirebaseFirestore.instance;
    if (itemId != null) {
      final itemSnap = await db.collection('items').doc(itemId).get();
      if (itemSnap.exists) {
        final itemMap = itemSnap.data() ?? {};
        saldoAwal = _toInt(itemMap['saldo_awal']);
      }
    } else {
      final itemsQuery = await db
          .collection('items')
          .where('kategori', isEqualTo: kategori)
          .get();
      for (final doc in itemsQuery.docs) {
        final d = doc.data();
        final nama = (d['nama_barang'] ?? '').toString().trim();
        if (nama.toLowerCase() == namaBarang.toLowerCase()) {
          itemId = doc.id;
          saldoAwal = _toInt(d['saldo_awal']);
          break;
        }
      }
    }

    return (itemId: itemId, saldoAwal: saldoAwal);
  }

  Future<void> _showTambahBarangBaruDialog({
    required String kategori,
  }) async {
    if (!widget.isAdmin || !mounted) return;

    final namaCtrl = TextEditingController();
    final saldoCtrl = TextEditingController(text: '0');
    final satuanCtrl = TextEditingController(text: 'pcs');
    final rootMessenger = ScaffoldMessenger.of(context);
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: !isSaving,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: AppColors.surfaceWhite,
            title: const Text(
              'Tambah Barang Baru',
              style: TextStyle(color: AppColors.textPrimary),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Kategori: $kategori',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: namaCtrl,
                    enabled: !isSaving,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Nama Barang Baru',
                      hintText: 'Contoh: LAMPU LED 18W',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: saldoCtrl,
                    enabled: !isSaving,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Stok / Saldo Awal',
                      hintText: '0',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: satuanCtrl,
                    enabled: !isSaving,
                    decoration: const InputDecoration(
                      labelText: 'Satuan',
                      hintText: 'pcs',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.headerSteel,
                  foregroundColor: Colors.white,
                ),
                onPressed: isSaving
                    ? null
                    : () async {
                  final namaBaru = _rapikanNama(namaCtrl.text);
                  final saldoRaw =
                  StokLedgerService.parseAngka(saldoCtrl.text);
                  final saldoBaru = saldoRaw < 0 ? 0 : saldoRaw;
                  final satuanBaru = satuanCtrl.text.trim().isEmpty
                      ? 'pcs'
                      : satuanCtrl.text.trim();

                  if (namaBaru.isEmpty) {
                    rootMessenger.showSnackBar(
                      const SnackBar(
                        content: Text('Nama barang tidak boleh kosong.'),
                      ),
                    );
                    return;
                  }

                  setDialogState(() => isSaving = true);
                  try {
                    final db = FirebaseFirestore.instance;
                    final existingSnap = await db
                        .collection('items')
                        .where('kategori', isEqualTo: kategori)
                        .get();

                    for (final doc in existingSnap.docs) {
                      final d = doc.data();
                      final existingNama = _rapikanNama(
                        (d['nama_barang'] ?? '').toString(),
                      );
                      if (existingNama == namaBaru) {
                        throw Exception(
                          'Barang "$namaBaru" sudah ada di kategori $kategori.',
                        );
                      }
                    }

                    final itemRef = db.collection('items').doc();
                    await itemRef.set({
                      'kategori': kategori,
                      'nama_barang': namaBaru,
                      'satuan': satuanBaru,
                      'saldo_awal': saldoBaru,
                      'stok_akhir': saldoBaru,
                      'created_at': FieldValue.serverTimestamp(),
                      'updated_at': FieldValue.serverTimestamp(),
                    });

                    await db.collection('kartu_stok').add({
                      'item_id': itemRef.id,
                      'kategori': kategori,
                      'nama_barang': namaBaru,
                      'no_ckr': 'SALDO AWAL',
                      'no_surat_jalan': 'SALDO AWAL',
                      'tipe': 'masuk',
                      'qty': saldoBaru,
                      'masuk': saldoBaru,
                      'keluar': 0,
                      'saldo': saldoBaru,
                      'saldo_setelah': saldoBaru,
                      'keterangan': 'Saldo awal barang baru',
                      'sumber_import_csv': true,
                      'dibuat_oleh': widget.username,
                      'tanggal': Timestamp.now(),
                    });

                    await StokLedgerService.recalculateItemLedger(
                      itemRef.id,
                    );

                    if (mounted) {
                      setState(() {
                        _selectedItemName = namaBaru;
                        _queryBarang = namaBaru;
                      });
                      _cariBarangCtrl.value = TextEditingValue(
                        text: namaBaru,
                        selection: TextSelection.collapsed(
                          offset: namaBaru.length,
                        ),
                      );
                    }

                    if (ctx.mounted) {
                      Navigator.of(ctx).pop();
                    }
                    if (mounted) {
                      rootMessenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Barang "$namaBaru" berhasil ditambahkan.',
                          ),
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      setDialogState(() => isSaving = false);
                    }
                    if (mounted) {
                      rootMessenger.showSnackBar(
                        SnackBar(content: Text('$e')),
                      );
                    }
                  }
                },
                child: Text(isSaving ? 'Menyimpan...' : 'Simpan'),
              ),
            ],
          );
        },
      ),
    );

    Future.delayed(const Duration(milliseconds: 300), () {
      namaCtrl.dispose();
      saldoCtrl.dispose();
      satuanCtrl.dispose();
    });
  }

  Future<void> _showEditNamaBarangDialog({
    required String itemId,
    required String kategori,
    required String namaBarangLama,
  }) async {
    if (!widget.isAdmin || !mounted) return;

    final namaCtrl = TextEditingController(text: namaBarangLama);
    final rootMessenger = ScaffoldMessenger.of(context);
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: !isSaving,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: AppColors.surfaceWhite,
            title: const Text(
              'Edit Nama Barang',
              style: TextStyle(color: AppColors.textPrimary),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Kategori: $kategori',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: namaCtrl,
                    enabled: !isSaving,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Nama Barang Baru',
                      hintText: 'Masukkan nama barang baru',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.headerSteel,
                  foregroundColor: Colors.white,
                ),
                onPressed: isSaving
                    ? null
                    : () async {
                  final namaBaru = _rapikanNama(namaCtrl.text);
                  if (namaBaru.isEmpty) {
                    rootMessenger.showSnackBar(
                      const SnackBar(
                        content: Text('Nama barang tidak boleh kosong.'),
                      ),
                    );
                    return;
                  }

                  if (namaBaru == namaBarangLama) {
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    return;
                  }

                  setDialogState(() => isSaving = true);
                  try {
                    final db = FirebaseFirestore.instance;

                    await db.collection('items').doc(itemId).set({
                      'nama_barang': namaBaru,
                      'updated_at': FieldValue.serverTimestamp(),
                    }, SetOptions(merge: true));

                    final byIdSnap = await db
                        .collection('kartu_stok')
                        .where('item_id', isEqualTo: itemId)
                        .get();

                    final Set<String> seenDocIds = {};
                    WriteBatch batch = db.batch();
                    int ops = 0;

                    for (final doc in byIdSnap.docs) {
                      seenDocIds.add(doc.id);
                      batch.update(doc.reference, {
                        'nama_barang': namaBaru,
                        'updated_at': FieldValue.serverTimestamp(),
                      });
                      ops++;
                      if (ops >= 400) {
                        await batch.commit();
                        batch = db.batch();
                        ops = 0;
                      }
                    }

                    final byKatSnap = await db
                        .collection('kartu_stok')
                        .where('kategori', isEqualTo: kategori)
                        .get();

                    for (final doc in byKatSnap.docs) {
                      if (seenDocIds.contains(doc.id)) continue;
                      final d = _docMap(doc);
                      final lama =
                      (d['nama_barang'] ?? '').toString().trim();
                      if (lama.toLowerCase() ==
                          namaBarangLama.toLowerCase()) {
                        batch.update(doc.reference, {
                          'item_id': itemId,
                          'nama_barang': namaBaru,
                          'updated_at': FieldValue.serverTimestamp(),
                        });
                        ops++;
                        if (ops >= 400) {
                          await batch.commit();
                          batch = db.batch();
                          ops = 0;
                        }
                      }
                    }

                    if (ops > 0) {
                      await batch.commit();
                    }

                    await StokLedgerService.recalculateItemLedger(itemId);

                    if (mounted) {
                      setState(() {
                        _selectedItemName = namaBaru;
                        _queryBarang = namaBaru;
                      });
                      _cariBarangCtrl.value = TextEditingValue(
                        text: namaBaru,
                        selection: TextSelection.collapsed(
                          offset: namaBaru.length,
                        ),
                      );
                    }

                    if (ctx.mounted) {
                      Navigator.of(ctx).pop();
                    }
                    if (mounted) {
                      rootMessenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Nama barang diubah menjadi "$namaBaru".',
                          ),
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      setDialogState(() => isSaving = false);
                    }
                    if (mounted) {
                      rootMessenger.showSnackBar(
                        SnackBar(
                          content: Text('Gagal mengubah nama barang: $e'),
                        ),
                      );
                    }
                  }
                },
                child: Text(isSaving ? 'Menyimpan...' : 'Simpan'),
              ),
            ],
          );
        },
      ),
    );

    Future.delayed(const Duration(milliseconds: 300), namaCtrl.dispose);
  }

  Future<void> _showEditSaldoAwalDialog({
    required String itemId,
    required String kategori,
    required String namaBarang,
    required int saldoAwalLama,
  }) async {
    if (!widget.isAdmin || !mounted) return;

    final saldoCtrl = TextEditingController(text: '$saldoAwalLama');
    final rootMessenger = ScaffoldMessenger.of(context);
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: !isSaving,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: AppColors.surfaceWhite,
            title: const Text(
              'Edit Saldo Awal',
              style: TextStyle(color: AppColors.textPrimary),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    namaBarang,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Kategori: $kategori',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: saldoCtrl,
                    enabled: !isSaving,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Saldo Awal Baru',
                      hintText: '0',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.headerSteel,
                  foregroundColor: Colors.white,
                ),
                onPressed: isSaving
                    ? null
                    : () async {
                  final saldoBaru = StokLedgerService.parseAngka(
                    saldoCtrl.text,
                  );
                  final cleanSaldo = saldoBaru < 0 ? 0 : saldoBaru;

                  setDialogState(() => isSaving = true);
                  try {
                    final db = FirebaseFirestore.instance;

                    await db.collection('items').doc(itemId).set({
                      'kategori': kategori.trim(),
                      'nama_barang': namaBarang.trim(),
                      'saldo_awal': cleanSaldo,
                      'updated_at': FieldValue.serverTimestamp(),
                    }, SetOptions(merge: true));

                    final snap = await db
                        .collection('kartu_stok')
                        .where('item_id', isEqualTo: itemId)
                        .get();

                    final saldoAwalDocs = snap.docs.where((doc) {
                      final d = _docMap(doc);
                      final noCkr = (d['no_ckr'] ?? '')
                          .toString()
                          .trim()
                          .toUpperCase();
                      final ket = (d['keterangan'] ?? '')
                          .toString()
                          .trim()
                          .toLowerCase();
                      return noCkr == 'SALDO AWAL' ||
                          d['sumber_import_csv'] == true ||
                          ket == 'saldo awal' ||
                          ket == 'saldo awal import csv';
                    }).toList();

                    final payload = <String, dynamic>{
                      'item_id': itemId,
                      'kategori': kategori.trim(),
                      'nama_barang': namaBarang.trim(),
                      'no_ckr': 'SALDO AWAL',
                      'no_surat_jalan': 'SALDO AWAL',
                      'keterangan': 'Saldo awal import CSV',
                      'tipe': 'masuk',
                      'qty': cleanSaldo,
                      'masuk': cleanSaldo,
                      'keluar': 0,
                      'saldo': cleanSaldo,
                      'saldo_setelah': cleanSaldo,
                      'sumber_import_csv': true,
                      'updated_at': FieldValue.serverTimestamp(),
                    };

                    if (saldoAwalDocs.isNotEmpty) {
                      await saldoAwalDocs.first.reference.update(payload);
                      for (var i = 1; i < saldoAwalDocs.length; i++) {
                        await saldoAwalDocs[i].reference.delete();
                      }
                    } else {
                      await db.collection('kartu_stok').add({
                        ...payload,
                        'dibuat_oleh': widget.username,
                        'tanggal': Timestamp.now(),
                      });
                    }

                    await StokLedgerService.recalculateItemLedger(itemId);

                    if (ctx.mounted) {
                      Navigator.of(ctx).pop();
                    }
                    if (mounted) {
                      rootMessenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Saldo awal "$namaBarang" diubah menjadi ${_fmt(cleanSaldo)}.',
                          ),
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      setDialogState(() => isSaving = false);
                    }
                    if (mounted) {
                      rootMessenger.showSnackBar(
                        SnackBar(
                          content: Text('Gagal mengubah saldo awal: $e'),
                        ),
                      );
                    }
                  }
                },
                child: Text(isSaving ? 'Menyimpan...' : 'Simpan'),
              ),
            ],
          );
        },
      ),
    );

    Future.delayed(const Duration(milliseconds: 300), saldoCtrl.dispose);
  }

  Future<void> _showHapusBarangDialog({
    required String? itemId,
    required String kategori,
    required String namaBarang,
  }) async {
    if (!widget.isAdmin || !mounted) return;

    final rootMessenger = ScaffoldMessenger.of(context);
    bool isDeleting = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: !isDeleting,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: AppColors.surfaceWhite,
            title: const Text(
              'Hapus Barang',
              style: TextStyle(color: AppColors.textPrimary),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    namaBarang,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Kategori: $kategori',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Data barang serta seluruh riwayat mutasi pada kartu stok barang ini akan dihapus permanen. Lanjutkan?',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isDeleting ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                ),
                onPressed: isDeleting
                    ? null
                    : () async {
                  setDialogState(() => isDeleting = true);
                  try {
                    final db = FirebaseFirestore.instance;
                    final Set<String> targetItemIds = {
                      if (itemId != null && itemId.trim().isNotEmpty)
                        itemId.trim(),
                    };
                    final Set<String> deleteDocIds = {};
                    final List<DocumentReference> refsToDelete = [];

                    final itemsSnap = await db
                        .collection('items')
                        .where('kategori', isEqualTo: kategori)
                        .get();

                    for (final doc in itemsSnap.docs) {
                      final d = doc.data();
                      final nama =
                      (d['nama_barang'] ?? '').toString().trim();
                      if (doc.id == itemId ||
                          nama.toLowerCase() ==
                              namaBarang.toLowerCase()) {
                        targetItemIds.add(doc.id);
                        if (deleteDocIds.add(doc.reference.path)) {
                          refsToDelete.add(doc.reference);
                        }
                      }
                    }

                    for (final id in targetItemIds) {
                      final byIdSnap = await db
                          .collection('kartu_stok')
                          .where('item_id', isEqualTo: id)
                          .get();
                      for (final doc in byIdSnap.docs) {
                        if (deleteDocIds.add(doc.reference.path)) {
                          refsToDelete.add(doc.reference);
                        }
                      }
                    }

                    final byKatSnap = await db
                        .collection('kartu_stok')
                        .where('kategori', isEqualTo: kategori)
                        .get();

                    for (final doc in byKatSnap.docs) {
                      final d = _docMap(doc);
                      final nama =
                      (d['nama_barang'] ?? '').toString().trim();
                      final docItemId =
                      (d['item_id'] ?? '').toString().trim();
                      if (targetItemIds.contains(docItemId) ||
                          nama.toLowerCase() ==
                              namaBarang.toLowerCase()) {
                        if (deleteDocIds.add(doc.reference.path)) {
                          refsToDelete.add(doc.reference);
                        }
                      }
                    }

                    WriteBatch batch = db.batch();
                    int ops = 0;
                    for (final ref in refsToDelete) {
                      batch.delete(ref);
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

                    if (mounted) {
                      _resetPilihanBarang();
                    }
                    if (ctx.mounted) {
                      Navigator.of(ctx).pop();
                    }
                    if (mounted) {
                      rootMessenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Barang "$namaBarang" berhasil dihapus.',
                          ),
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      setDialogState(() => isDeleting = false);
                    }
                    if (mounted) {
                      rootMessenger.showSnackBar(
                        SnackBar(
                          content: Text('Gagal menghapus barang: $e'),
                        ),
                      );
                    }
                  }
                },
                child: Text(isDeleting ? 'Menghapus...' : 'Hapus'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _exportCsv() async {
    if (_isProcessingCsv) return;
    setState(() => _isProcessingCsv = true);

    try {
      final targetDir = await _pilihDirektoriTujuan(
        judulDialog: 'Pilih folder untuk menyimpan CSV',
      );
      if (targetDir == null) return;

      final hasCategory = _selectedCategory != _pilihKategoriLabel;
      final snap = hasCategory
          ? await FirebaseFirestore.instance
          .collection('items')
          .where('kategori', isEqualTo: _selectedCategory)
          .get()
          : await FirebaseFirestore.instance.collection('items').get();

      final buffer = StringBuffer();
      buffer.write('\uFEFF');
      buffer.writeln('kategori,nama_barang,satuan,saldo_awal,stok_akhir');

      for (final doc in snap.docs) {
        final d = doc.data();
        final kat = (d['kategori'] ?? '').toString();
        final nama = (d['nama_barang'] ?? '').toString();
        final satuan = (d['satuan'] ?? 'pcs').toString();
        final saldoAwal = _toInt(d['saldo_awal']);
        final stokAkhir = _toInt(d['stok_akhir']);

        buffer.writeln(
          '${_escapeCsv(kat)},${_escapeCsv(nama)},${_escapeCsv(satuan)},$saldoAwal,$stokAkhir',
        );
      }

      final safeCat = hasCategory
          ? _selectedCategory.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
          : 'SEMUA';
      final ts = DateTime.now().millisecondsSinceEpoch;
      final filePath = '$targetDir/Stok_${safeCat}_$ts.csv';

      final file = File(filePath);
      await file.writeAsString(buffer.toString(), flush: true);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('CSV berhasil disimpan di:\n$filePath'),
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal export CSV: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isProcessingCsv = false);
      }
    }
  }

  Future<void> _importCsv() async {
    if (_isProcessingCsv) return;
    setState(() => _isProcessingCsv = true);

    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
      );
      if (picked == null || picked.files.isEmpty) return;

      final path = picked.files.single.path;
      if (path == null) {
        throw Exception('Path file CSV tidak ditemukan.');
      }

      final rawContent = await File(path).readAsString();
      final cleanContent =
      rawContent.startsWith('\uFEFF') ? rawContent.substring(1) : rawContent;

      final lines = const LineSplitter()
          .convert(cleanContent)
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();

      if (lines.length <= 1) {
        throw Exception('File CSV kosong atau tidak memiliki baris data.');
      }

      final db = FirebaseFirestore.instance;
      final existingSnap = await db.collection('items').get();
      final Map<String, DocumentReference> existingMap = {};
      for (final doc in existingSnap.docs) {
        final d = doc.data();
        final kat = (d['kategori'] ?? '').toString().trim().toLowerCase();
        final nama = (d['nama_barang'] ?? '').toString().trim().toLowerCase();
        if (nama.isNotEmpty) {
          existingMap['$kat||$nama'] = doc.reference;
        }
      }

      final fallbackKategori = _selectedCategory != _pilihKategoriLabel
          ? _selectedCategory
          : kStokCategories.first;

      WriteBatch batch = db.batch();
      int opsInBatch = 0;
      int importedCount = 0;
      final List<dynamic> touchedItems = [];

      for (int i = 1; i < lines.length; i++) {
        final cols = _parseCsvLine(lines[i]);
        if (cols.length < 2) continue;

        final rawKat = cols[0].trim();
        final namaBarang = _rapikanNama(cols[1]);
        if (namaBarang.isEmpty) continue;

        final kategori =
        kStokCategories.contains(rawKat) ? rawKat : fallbackKategori;
        final satuan = cols.length >= 3 && cols[2].trim().isNotEmpty
            ? cols[2].trim()
            : 'pcs';

        final saldoKolom4 =
        cols.length >= 4 ? StokLedgerService.parseAngka(cols[3]) : 0;
        final saldoKolom5 =
        cols.length >= 5 ? StokLedgerService.parseAngka(cols[4]) : 0;
        final saldoAwal = saldoKolom4 != 0 ? saldoKolom4 : saldoKolom5;

        final key = '${kategori.toLowerCase()}||${namaBarang.toLowerCase()}';
        DocumentReference targetRef;

        if (existingMap[key] == null) {
          targetRef = db.collection('items').doc();
          batch.set(targetRef, {
            'kategori': kategori,
            'nama_barang': namaBarang,
            'satuan': satuan,
            'saldo_awal': saldoAwal,
            'stok_akhir': saldoAwal,
            'updated_at': FieldValue.serverTimestamp(),
          });
          existingMap[key] = targetRef;
        } else {
          targetRef = existingMap[key]!;
          batch.update(targetRef, {
            'satuan': satuan,
            'saldo_awal': saldoAwal,
            'stok_akhir': saldoAwal,
            'updated_at': FieldValue.serverTimestamp(),
          });
        }

        touchedItems.add({
          'item_id': targetRef.id,
          'kategori': kategori,
          'nama_barang': namaBarang,
          'saldo_awal': saldoAwal,
        });

        opsInBatch++;
        importedCount++;

        if (opsInBatch >= 400) {
          await batch.commit();
          batch = db.batch();
          opsInBatch = 0;
        }
      }

      if (opsInBatch > 0) {
        await batch.commit();
      }

      final nowStamp = Timestamp.now();
      for (final rawInfo in touchedItems) {
        final info = rawInfo as Map<String, dynamic>;
        final itemId = info['item_id'] as String;
        final kategori = info['kategori'] as String;
        final namaBarang = info['nama_barang'] as String;
        final saldoAwal = StokLedgerService.parseAngka(info['saldo_awal']);

        final existingLedgerSnap = await db
            .collection('kartu_stok')
            .where('item_id', isEqualTo: itemId)
            .where('sumber_import_csv', isEqualTo: true)
            .get();

        for (final oldDoc in existingLedgerSnap.docs) {
          await oldDoc.reference.delete();
        }

        await db.collection('kartu_stok').add({
          'item_id': itemId,
          'kategori': kategori,
          'nama_barang': namaBarang,
          'no_ckr': 'SALDO AWAL',
          'tipe': 'masuk',
          'qty': saldoAwal,
          'masuk': saldoAwal,
          'keluar': 0,
          'saldo': saldoAwal,
          'saldo_setelah': saldoAwal,
          'keterangan': 'Saldo awal import CSV',
          'sumber_import_csv': true,
          'dibuat_oleh': widget.username,
          'tanggal': nowStamp,
        });

        await StokLedgerService.recalculateItemLedger(itemId);
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Berhasil import $importedCount barang & memperbarui kartu stok.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal import CSV: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isProcessingCsv = false);
      }
    }
  }

  Future<void> _exportPerItemExcel() async {
    if (_isExporting) return;
    if (_activeSingleItemData == null || _activeSingleRows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pilih kategori dan nama barang terlebih dahulu untuk export per item.',
          ),
        ),
      );
      return;
    }

    setState(() => _isExporting = true);
    try {
      final targetDir = await _pilihDirektoriTujuan(
        judulDialog: 'Pilih folder untuk menyimpan Excel per item',
      );
      if (targetDir == null) return;

      final info = _activeSingleItemData!;
      final namaBarang =
      (info['nama_barang'] ?? _selectedItemName ?? '').toString();
      final kategori = (info['kategori'] ?? _selectedCategory).toString();
      final totalMasuk = _toInt(info['total_masuk']);
      final totalKeluar = _toInt(info['total_keluar']);
      final saldoAkhir = _toInt(info['saldo_akhir']);

      final excel = Excel.createExcel();
      const sheetName = 'Rincian Kartu Stok';
      excel.rename('Sheet1', sheetName);
      final sheet = excel[sheetName];

      sheet.cell(CellIndex.indexByString('A1')).value =
          TextCellValue('RINCIAN KARTU STOK BARANG');
      sheet.cell(CellIndex.indexByString('A2')).value =
          TextCellValue('Nama Barang : $namaBarang');
      sheet.cell(CellIndex.indexByString('A3')).value =
          TextCellValue('Kategori    : $kategori');
      sheet.cell(CellIndex.indexByString('A4')).value =
          TextCellValue('Periode     : ${_periodeText()}');

      const headerRow = 6;
      final headers = [
        'Tanggal',
        'No. Surat Jalan',
        'Masuk',
        'Keluar',
        'Saldo',
        'Keterangan',
      ];

      for (var c = 0; c < headers.length; c++) {
        sheet
            .cell(
          CellIndex.indexByColumnRow(columnIndex: c, rowIndex: headerRow),
        )
            .value = TextCellValue(headers[c]);
      }

      for (var i = 0; i < _activeSingleRows.length; i++) {
        final m = _activeSingleRows[i] as Map<String, dynamic>;
        final rowIdx = headerRow + 1 + i;

        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIdx))
            .value = TextCellValue((m['tanggal'] ?? '-').toString());
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIdx))
            .value = TextCellValue((m['no_surat'] ?? '-').toString());
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: rowIdx))
            .value = IntCellValue(_toInt(m['masuk']));
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: rowIdx))
            .value = IntCellValue(_toInt(m['keluar']));
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIdx))
            .value = IntCellValue(_toInt(m['saldo']));
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: rowIdx))
            .value = TextCellValue((m['keterangan'] ?? '-').toString());
      }

      final totalRowIdx = headerRow + 1 + _activeSingleRows.length;
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: totalRowIdx))
          .value = TextCellValue('TOTAL / SALDO AKHIR');
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: totalRowIdx))
          .value = IntCellValue(totalMasuk);
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: totalRowIdx))
          .value = IntCellValue(totalKeluar);
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: totalRowIdx))
          .value = IntCellValue(saldoAkhir);

      sheet.setColumnWidth(0, 18);
      sheet.setColumnWidth(1, 20);
      sheet.setColumnWidth(2, 12);
      sheet.setColumnWidth(3, 12);
      sheet.setColumnWidth(4, 15);
      sheet.setColumnWidth(5, 32);

      final bytes = excel.encode();
      if (bytes == null) {
        throw Exception('Gagal meng-encode file Excel.');
      }

      final safeItem = namaBarang.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final ts = DateTime.now().millisecondsSinceEpoch;
      final filePath = '$targetDir/Rincian_${safeItem}_$ts.xlsx';

      final file = File(filePath);
      await file.writeAsBytes(bytes, flush: true);

      if (!mounted) return;
      ExcelFileActionService.tampilkanNotifikasiSimpan(
        context,
        filePath: filePath,
        judulPesan: 'Laporan per item $namaBarang berhasil disimpan.',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal export per item: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isAdmin) {
      return const Center(
        child: Text('Akses halaman laporan hanya untuk Admin.'),
      );
    }

    final currentCategory =
    (_selectedCategory == _pilihKategoriLabel ||
        kStokCategories.contains(_selectedCategory))
        ? _selectedCategory
        : _pilihKategoriLabel;
    final bool hasCategory = currentCategory != _pilihKategoriLabel;

    return Container(
      color: AppColors.bgMinimal,
      child: Column(
        children: [
          if (_isProcessingCsv || _isExporting)
            const LinearProgressIndicator(minHeight: 3),
          Container(
            color: AppColors.surfaceWhite,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Kategori',
                isDense: true,
                contentPadding:
                EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: currentCategory,
                  isExpanded: true,
                  isDense: true,
                  dropdownColor: AppColors.surfaceWhite,
                  items: [
                    const DropdownMenuItem(
                      value: _pilihKategoriLabel,
                      child: Text(_pilihKategoriLabel),
                    ),
                    ...kStokCategories.map(
                          (cat) => DropdownMenuItem(
                        value: cat,
                        child: Text(cat),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null && v != currentCategory) {
                      setState(() => _selectedCategory = v);
                      _resetPilihanBarang();
                    }
                  },
                ),
              ),
            ),
          ),
          Container(
            color: AppColors.surfaceWhite,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pickDate(isDari: true),
                    icon: const Icon(
                      Icons.calendar_today,
                      size: 15,
                      color: AppColors.textMuted,
                    ),
                    label: Text(
                      _dariTanggal == null
                          ? 'Dari tanggal'
                          : _tglPenuh(_dariTanggal!),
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
                      size: 15,
                      color: AppColors.textMuted,
                    ),
                    label: Text(
                      _sampaiTanggal == null
                          ? 'Sampai tanggal'
                          : _tglPenuh(_sampaiTanggal!),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (_dariTanggal != null || _sampaiTanggal != null)
                  IconButton(
                    tooltip: 'Reset tanggal',
                    color: AppColors.textMuted,
                    onPressed: () => setState(() {
                      _dariTanggal = null;
                      _sampaiTanggal = null;
                    }),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: !hasCategory
                ? const Center(
              child: Text(
                'Silakan pilih kategori dan ketik nama barang untuk menampilkan daftar.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textMuted),
              ),
            )
                : StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('kartu_stok')
                  .where('kategori', isEqualTo: currentCategory)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Text(
                      'Gagal memuat laporan: ${snapshot.error}',
                    ),
                  );
                }

                final catDocs = snapshot.data?.docs ?? [];
                final itemNames = <String>{};
                for (final doc in catDocs) {
                  final d = _docMap(doc);
                  final nama =
                  (d['nama_barang'] ?? '').toString().trim();
                  if (nama.isNotEmpty) itemNames.add(nama);
                }
                final sortedNames = itemNames.toList()
                  ..sort(
                        (a, b) =>
                        a.toLowerCase().compareTo(b.toLowerCase()),
                  );

                final suggestions = _queryBarang.isNotEmpty
                    ? sortedNames
                    .where(
                      (n) => n
                      .toLowerCase()
                      .contains(_queryBarang.toLowerCase()),
                )
                    .take(8)
                    .toList()
                    : <String>[];

                final bool showSuggestions = _selectedItemName == null &&
                    suggestions.isNotEmpty &&
                    !(suggestions.length == 1 &&
                        suggestions.first.toLowerCase() ==
                            _queryBarang.toLowerCase());

                final String? activeItem = _selectedItemName ??
                    (sortedNames.any(
                          (n) =>
                      n.toLowerCase() ==
                          _queryBarang.toLowerCase(),
                    )
                        ? sortedNames.firstWhere(
                          (n) =>
                      n.toLowerCase() ==
                          _queryBarang.toLowerCase(),
                    )
                        : null);

                final bool showTable = activeItem != null;

                final itemDocs = showTable
                    ? (catDocs.where((doc) {
                  final d = _docMap(doc);
                  final nama =
                  (d['nama_barang'] ?? '').toString().trim();
                  return nama == activeItem;
                }).toList()
                  ..sort((a, b) {
                    final da = _docMap(a);
                    final db = _docMap(b);
                    final aAwal = _isSaldoAwal(da);
                    final bAwal = _isSaldoAwal(db);
                    if (aAwal != bAwal) return aAwal ? -1 : 1;
                    final ta =
                        _extractDate(da['tanggal']) ?? DateTime(1970);
                    final tb =
                        _extractDate(db['tanggal']) ?? DateTime(1970);
                    return ta.compareTo(tb);
                  }))
                    : <QueryDocumentSnapshot>[];

                int totalMasuk = 0;
                int totalKeluar = 0;
                int runningSaldo = 0;
                final List<dynamic> tableRows = [];

                for (final doc in itemDocs) {
                  final d = _docMap(doc);
                  final isAwal = _isSaldoAwal(d);
                  final dt = _extractDate(d['tanggal']);
                  final tipe = (d['tipe'] ?? '').toString().toLowerCase();
                  final qty = _toInt(d['qty']);

                  int masuk = _toInt(d['masuk']);
                  int keluar = _toInt(d['keluar']);
                  if (masuk == 0 && keluar == 0 && qty > 0) {
                    tipe == 'keluar' ? keluar = qty : masuk = qty;
                  }

                  runningSaldo = runningSaldo + masuk - keluar;
                  totalMasuk += masuk;
                  totalKeluar += keluar;

                  if (_inRange(dt)) {
                    final ketRaw =
                    (d['keterangan'] ?? '').toString().trim();
                    tableRows.add({
                      'is_awal': isAwal,
                      'tanggal': _tglPendek(dt),
                      'no_surat': isAwal
                          ? 'SALDO AWAL'
                          : (d['no_ckr'] ?? d['no_surat_jalan'] ?? '-')
                          .toString(),
                      'masuk': masuk,
                      'keluar': keluar,
                      'saldo': runningSaldo,
                      'keterangan': ketRaw.isEmpty
                          ? (isAwal ? 'Saldo awal import CSV' : '-')
                          : ketRaw,
                    });
                  }
                }

                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  if (showTable) {
                    _activeSingleItemData = {
                      'nama_barang': activeItem,
                      'kategori': currentCategory,
                      'total_masuk': totalMasuk,
                      'total_keluar': totalKeluar,
                      'saldo_akhir': runningSaldo,
                    };
                    _activeSingleRows = List<dynamic>.from(tableRows);
                  } else {
                    _activeSingleItemData = null;
                    _activeSingleRows = [];
                  }
                });

                return Column(
                  children: [
                    Container(
                      color: AppColors.surfaceWhite,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _cariBarangCtrl,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textPrimary,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Cari Nama Barang',
                                hintText: 'Ketik nama barang lalu pilih...',
                                prefixIcon: const Icon(
                                  Icons.search,
                                  size: 20,
                                  color: AppColors.textMuted,
                                ),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                suffixIcon: _queryBarang.isNotEmpty
                                    ? IconButton(
                                  tooltip: 'Hapus pencarian',
                                  icon: const Icon(
                                    Icons.clear,
                                    size: 18,
                                    color: AppColors.textMuted,
                                  ),
                                  onPressed: _resetPilihanBarang,
                                )
                                    : null,
                              ),
                            ),
                          ),
                          if (widget.isAdmin) ...[
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.headerSteel,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                              ),
                              onPressed: () => _showTambahBarangBaruDialog(
                                kategori: currentCategory,
                              ),
                              icon: const Icon(Icons.add, size: 18),
                              label: const Text(
                                'Barang Baru',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (showSuggestions)
                      Container(
                        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        constraints: const BoxConstraints(maxHeight: 160),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceWhite,
                          border: Border.all(color: AppColors.borderSoft),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: suggestions.length,
                          separatorBuilder: (context, idx) =>
                          const Divider(height: 1),
                          itemBuilder: (context, idx) {
                            final nama = suggestions[idx];
                            return ListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              title: Text(
                                nama,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              onTap: () {
                                setState(() => _selectedItemName = nama);
                                _cariBarangCtrl.text = nama;
                                _cariBarangCtrl.selection =
                                    TextSelection.fromPosition(
                                      TextPosition(offset: nama.length),
                                    );
                              },
                            );
                          },
                        ),
                      ),
                    if (showTable && widget.isAdmin)
                      Container(
                        color: AppColors.surfaceWhite,
                        padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Barang: $activeItem',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            TextButton.icon(
                              icon: const Icon(
                                Icons.drive_file_rename_outline,
                                size: 16,
                              ),
                              label: const Text(
                                'Edit Nama',
                                style: TextStyle(fontSize: 12),
                              ),
                              onPressed: () async {
                                final messenger =
                                ScaffoldMessenger.of(context);
                                final info = await _resolveItemInfo(
                                  kategori: currentCategory,
                                  namaBarang: activeItem,
                                  itemDocs: itemDocs,
                                );
                                if (!mounted) return;
                                if (info.itemId == null) {
                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Data barang di koleksi items tidak ditemukan.',
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                await _showEditNamaBarangDialog(
                                  itemId: info.itemId!,
                                  kategori: currentCategory,
                                  namaBarangLama: activeItem,
                                );
                              },
                            ),
                            TextButton.icon(
                              icon: const Icon(
                                Icons.edit_outlined,
                                size: 16,
                              ),
                              label: const Text(
                                'Saldo Awal',
                                style: TextStyle(fontSize: 12),
                              ),
                              onPressed: () async {
                                final messenger =
                                ScaffoldMessenger.of(context);
                                final info = await _resolveItemInfo(
                                  kategori: currentCategory,
                                  namaBarang: activeItem,
                                  itemDocs: itemDocs,
                                );
                                if (!mounted) return;
                                if (info.itemId == null) {
                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Data barang di koleksi items tidak ditemukan.',
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                await _showEditSaldoAwalDialog(
                                  itemId: info.itemId!,
                                  kategori: currentCategory,
                                  namaBarang: activeItem,
                                  saldoAwalLama: info.saldoAwal,
                                );
                              },
                            ),
                            IconButton(
                              tooltip: 'Hapus Barang',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: Colors.red.shade700,
                              ),
                              onPressed: () async {
                                final info = await _resolveItemInfo(
                                  kategori: currentCategory,
                                  namaBarang: activeItem,
                                  itemDocs: itemDocs,
                                );
                                if (!mounted) return;
                                await _showHapusBarangDialog(
                                  itemId: info.itemId,
                                  kategori: currentCategory,
                                  namaBarang: activeItem,
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    if (!showTable)
                      const Expanded(
                        child: Center(
                          child: Text(
                            'Ketik dan pilih nama barang untuk melihat rincian kartu stok.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textMuted),
                          ),
                        ),
                      )
                    else ...[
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
                        child: tableRows.isEmpty
                            ? const Center(
                          child: Text(
                            'Belum ada rincian pada rentang ini.',
                            style: TextStyle(
                              color: AppColors.textMuted,
                            ),
                          ),
                        )
                            : ListView.separated(
                          itemCount: tableRows.length,
                          separatorBuilder: (context, i) =>
                          const Divider(height: 1),
                          itemBuilder: (context, i) {
                            final r =
                            tableRows[i] as Map<String, dynamic>;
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
                                      overflow:
                                      TextOverflow.ellipsis,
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
                                      overflow:
                                      TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      Container(
                        color: AppColors.surfaceWhite,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          mainAxisAlignment:
                          MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Masuk: +${_fmt(totalMasuk)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              'Keluar: -${_fmt(totalKeluar)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              'Saldo Akhir: ${_fmt(runningSaldo)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}