import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/stok_categories.dart';
import '../services/stok_ledger_service.dart';
import '../theme/app_theme.dart';

class InputPemindahanPage extends StatefulWidget {
  final String username;

  const InputPemindahanPage({
    super.key,
    required this.username,
  });

  @override
  State<InputPemindahanPage> createState() => _InputPemindahanPageState();
}

class _InputPemindahanPageState extends State<InputPemindahanPage> {
  static const Map<String, String> _stokKeRusak = {
    'SAKLAR': 'GUDANG RUSAK SAKLAR',
    'LAMPU': 'GUDANG RUSAK LAMPU',
    'KIPAS': 'GUDANG RUSAK KIPAS',
  };

  static const Map<String, String> _rusakKeStok = {
    'GUDANG RUSAK SAKLAR': 'SAKLAR',
    'GUDANG RUSAK LAMPU': 'LAMPU',
    'GUDANG RUSAK KIPAS': 'KIPAS',
  };

  final _formKey = GlobalKey<FormState>();

  DateTime _tanggal = DateTime.now();
  String _selectedCategory = kStokCategories.first;
  String _arahMutasi = 'CKR - LDN';
  final TextEditingController _noSuratBelakangCtrl = TextEditingController();

  final TextEditingController _cariBarangCtrl = TextEditingController();
  final TextEditingController _qtyCtrl = TextEditingController();
  final TextEditingController _keteranganCtrl = TextEditingController();

  String? _selectedItemId;
  String? _selectedItemName;
  String _selectedItemSatuan = 'pcs';
  int _selectedItemStok = 0;
  String _queryBarang = '';
  bool _showKeterangan = false;
  bool _isSaving = false;

  final _keranjangItems = <dynamic>[];

  bool get _isKeluar =>
      _arahMutasi == 'CKR - LDN' ||
          _arahMutasi == 'CKR - RSK' ||
          _arahMutasi == 'RSK - CKR';

  String get _prefixSuratJalan {
    switch (_arahMutasi) {
      case 'LDN - CKR':
        return 'LDN-';
      case 'PAB - CKR':
        return 'PAB-';
      case 'RSK - CKR':
        return 'RSK-';
      case 'CKR - RSK':
      case 'CKR - LDN':
      default:
        return 'CKR-';
    }
  }

  String _fmt(dynamic val) => StokLedgerService.formatRibuan(val);

  String _norm(String s) =>
      s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  Map<String, dynamic> _docMap(DocumentSnapshot doc) {
    final raw = doc.data();
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  String? _kategoriPasanganRusak(String kategoriStok) {
    return _stokKeRusak[kategoriStok.trim().toUpperCase()];
  }

  String? _kategoriPasanganStok(String kategoriRusak) {
    return _rusakKeStok[kategoriRusak.trim().toUpperCase()];
  }

  Future<DocumentReference> _getOrCreatePartnerItem({
    required FirebaseFirestore db,
    required String targetKategori,
    required String namaBarang,
    required String satuan,
    required int initialSaldoIfNew,
  }) async {
    final cleanKat = targetKategori.trim();
    final cleanNama = namaBarang.trim().replaceAll(RegExp(r'\s+'), ' ');
    final cleanSatuan = satuan.trim().isEmpty ? 'pcs' : satuan.trim();
    final cleanInitial = initialSaldoIfNew < 0 ? 0 : initialSaldoIfNew;

    final snap = await db
        .collection('items')
        .where('kategori', isEqualTo: cleanKat)
        .get();

    for (final doc in snap.docs) {
      final d = _docMap(doc);
      final existingName = (d['nama_barang'] ?? '').toString().trim();
      if (_norm(existingName) == _norm(cleanNama)) {
        return doc.reference;
      }
    }

    final newDoc = db.collection('items').doc();
    await newDoc.set({
      'kategori': cleanKat,
      'nama_barang': cleanNama,
      'satuan': cleanSatuan,
      'saldo_awal': cleanInitial,
      'stok_akhir': cleanInitial,
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    });
    return newDoc;
  }

  Future<bool> _isNoSuratJalanExists(
      FirebaseFirestore db,
      String noSuratLengkap,
      ) async {
    final target = noSuratLengkap.trim().toUpperCase();
    if (target.isEmpty) return false;

    final bySurat = await db
        .collection('kartu_stok')
        .where('no_surat_jalan', isEqualTo: noSuratLengkap.trim())
        .limit(1)
        .get();
    if (bySurat.docs.isNotEmpty) return true;

    final byCkr = await db
        .collection('kartu_stok')
        .where('no_ckr', isEqualTo: noSuratLengkap.trim())
        .limit(1)
        .get();
    if (byCkr.docs.isNotEmpty) return true;

    final fallback = await db
        .collection('kartu_stok')
        .where('no_surat_jalan', isEqualTo: target)
        .limit(1)
        .get();
    return fallback.docs.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    _cariBarangCtrl.addListener(() {
      final text = _cariBarangCtrl.text.trim();
      if (!mounted) return;
      setState(() {
        _queryBarang = text;
        if (_selectedItemName != null &&
            _norm(_selectedItemName!) != _norm(text)) {
          _selectedItemId = null;
          _selectedItemName = null;
          _selectedItemSatuan = 'pcs';
          _selectedItemStok = 0;
        }
      });
    });
  }

  @override
  void dispose() {
    _noSuratBelakangCtrl.dispose();
    _cariBarangCtrl.dispose();
    _qtyCtrl.dispose();
    _keteranganCtrl.dispose();
    super.dispose();
  }

  String _tglPenuh(DateTime dt) {
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    return '$dd-$mm-${dt.year}';
  }

  Future<void> _pilihTanggal() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _tanggal,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      final now = DateTime.now();
      setState(() {
        _tanggal = DateTime(
          picked.year,
          picked.month,
          picked.day,
          now.hour,
          now.minute,
          now.second,
        );
      });
    }
  }

  void _resetInputBarang() {
    _cariBarangCtrl.clear();
    _qtyCtrl.clear();
    if (!mounted) return;
    setState(() {
      _selectedItemId = null;
      _selectedItemName = null;
      _selectedItemSatuan = 'pcs';
      _selectedItemStok = 0;
      _queryBarang = '';
    });
  }

  void _tambahKeDaftar() {
    if (_selectedItemId == null || _selectedItemName == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih nama barang dari daftar terlebih dahulu.'),
        ),
      );
      return;
    }

    final qty = StokLedgerService.parseAngka(_qtyCtrl.text);
    if (qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan jumlah barang lebih dari 0.')),
      );
      return;
    }

    if (_isKeluar && qty > _selectedItemStok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Stok $_selectedItemName tidak cukup (tersedia: ${_fmt(_selectedItemStok)}).',
          ),
        ),
      );
      return;
    }

    final existingIdx = _keranjangItems.indexWhere(
          (e) => e['item_id'] == _selectedItemId,
    );

    setState(() {
      if (existingIdx >= 0) {
        final existing = _keranjangItems[existingIdx] as Map<String, dynamic>;
        existing['qty'] = StokLedgerService.parseAngka(existing['qty']) + qty;
      } else {
        _keranjangItems.add(<String, dynamic>{
          'item_id': _selectedItemId,
          'nama_barang': _selectedItemName,
          'kategori': _selectedCategory,
          'satuan': _selectedItemSatuan,
          'qty': qty,
          'stok_tersedia': _selectedItemStok,
        });
      }
    });

    _resetInputBarang();
  }

  Future<void> _simpanPemindahan() async {
    if (_isSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (_keranjangItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tambahkan minimal 1 barang ke daftar.')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final db = FirebaseFirestore.instance;
      final noBelakang = _noSuratBelakangCtrl.text.trim();
      final noSuratLengkap = '$_prefixSuratJalan$noBelakang';

      final sudahAda = await _isNoSuratJalanExists(db, noSuratLengkap);
      if (sudahAda) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No. Surat Jalan "$noSuratLengkap" sudah ada. Gunakan nomor lain.',
            ),
          ),
        );
        return;
      }

      final isKeluar = _isKeluar;
      final ketCustom = _keteranganCtrl.text.trim();
      final keteranganFinal =
      ketCustom.isNotEmpty ? '$_arahMutasi ($ketCustom)' : _arahMutasi;
      final now = DateTime.now();
      final tanggalSimpan = DateTime(
        _tanggal.year,
        _tanggal.month,
        _tanggal.day,
        now.hour,
        now.minute,
        now.second,
      );
      final tglStamp = Timestamp.fromDate(tanggalSimpan);
      final bool isMutasiRusak =
          _arahMutasi == 'CKR - RSK' || _arahMutasi == 'RSK - CKR';

      final touchedIds = <String>{};

      for (var i = 0; i < _keranjangItems.length; i++) {
        final item = _keranjangItems[i] as Map<String, dynamic>;
        final itemId = item['item_id'].toString();
        final namaBarang = item['nama_barang'].toString().trim();
        final kategori = item['kategori'].toString().trim();
        final satuan = (item['satuan'] ?? 'pcs').toString().trim();
        final qty = StokLedgerService.parseAngka(item['qty']);

        await db.collection('kartu_stok').add({
          'item_id': itemId,
          'kategori': kategori,
          'nama_barang': namaBarang,
          'no_ckr': noSuratLengkap,
          'no_surat_jalan': noSuratLengkap,
          'arah_mutasi': _arahMutasi,
          'mutasi_rusak': isMutasiRusak,
          'tipe': isKeluar ? 'keluar' : 'masuk',
          'qty': qty,
          'masuk': isKeluar ? 0 : qty,
          'keluar': isKeluar ? qty : 0,
          'keterangan': keteranganFinal,
          'urutan': i,
          'dibuat_oleh': widget.username,
          'tanggal': tglStamp,
        });
        touchedIds.add(itemId);

        if (_arahMutasi == 'CKR - RSK') {
          final targetRusakKat = _kategoriPasanganRusak(kategori);
          if (targetRusakKat != null) {
            final targetRef = await _getOrCreatePartnerItem(
              db: db,
              targetKategori: targetRusakKat,
              namaBarang: namaBarang,
              satuan: satuan,
              initialSaldoIfNew: 0,
            );
            await db.collection('kartu_stok').add({
              'item_id': targetRef.id,
              'kategori': targetRusakKat,
              'nama_barang': namaBarang,
              'no_ckr': noSuratLengkap,
              'no_surat_jalan': noSuratLengkap,
              'arah_mutasi': _arahMutasi,
              'mutasi_rusak': true,
              'tipe': 'masuk',
              'qty': qty,
              'masuk': qty,
              'keluar': 0,
              'keterangan': keteranganFinal,
              'urutan': i,
              'dibuat_oleh': widget.username,
              'tanggal': tglStamp,
            });
            touchedIds.add(targetRef.id);
          }
        } else if (_arahMutasi == 'RSK - CKR') {
          final targetStokKat = _kategoriPasanganStok(kategori);
          if (targetStokKat != null) {
            final targetRef = await _getOrCreatePartnerItem(
              db: db,
              targetKategori: targetStokKat,
              namaBarang: namaBarang,
              satuan: satuan,
              initialSaldoIfNew: 0,
            );
            await db.collection('kartu_stok').add({
              'item_id': targetRef.id,
              'kategori': targetStokKat,
              'nama_barang': namaBarang,
              'no_ckr': noSuratLengkap,
              'no_surat_jalan': noSuratLengkap,
              'arah_mutasi': _arahMutasi,
              'mutasi_rusak': true,
              'tipe': 'masuk',
              'qty': qty,
              'masuk': qty,
              'keluar': 0,
              'keterangan': keteranganFinal,
              'urutan': i,
              'dibuat_oleh': widget.username,
              'tanggal': tglStamp,
            });
            touchedIds.add(targetRef.id);
          }
        }
      }

      for (final id in touchedIds) {
        await StokLedgerService.recalculateItemLedger(id);
      }

      if (!mounted) return;
      setState(() {
        _keranjangItems.clear();
        _noSuratBelakangCtrl.clear();
        _keteranganCtrl.clear();
        _showKeterangan = false;
      });
      _resetInputBarang();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Pemindahan $noSuratLengkap berhasil disimpan.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan pemindahan: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentCategory = kStokCategories.contains(_selectedCategory)
        ? _selectedCategory
        : kStokCategories.first;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: AppColors.bgMinimal,
      appBar: AppBar(
        backgroundColor: AppColors.headerSteel,
        foregroundColor: Colors.white,
        title: const Text(
          'Input Pemindahan Barang',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            children: [
              if (_isSaving)
                const LinearProgressIndicator(
                  minHeight: 3,
                  color: AppColors.headerSteel,
                ),
              Container(
                color: AppColors.surfaceWhite,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: _isSaving ? null : _pilihTanggal,
                            borderRadius: BorderRadius.circular(8),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Tanggal',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                                suffixIcon: Icon(
                                  Icons.calendar_today,
                                  size: 15,
                                  color: AppColors.textMuted,
                                ),
                              ),
                              child: Text(
                                _tglPenuh(_tanggal),
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(_arahMutasi),
                            initialValue: _arahMutasi,
                            isExpanded: true,
                            isDense: true,
                            dropdownColor: AppColors.surfaceWhite,
                            decoration: const InputDecoration(
                              labelText: 'Jenis Mutasi',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'CKR - LDN',
                                child: Text(
                                  'CKR - LDN (Keluar)',
                                  style: TextStyle(fontSize: 12),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'LDN - CKR',
                                child: Text(
                                  'LDN - CKR (Masuk)',
                                  style: TextStyle(fontSize: 12),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'PAB - CKR',
                                child: Text(
                                  'PAB - CKR (Pabrik)',
                                  style: TextStyle(fontSize: 12),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'RSK - CKR',
                                child: Text(
                                  'RSK - CKR (Dari Rusak)',
                                  style: TextStyle(fontSize: 12),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'CKR - RSK',
                                child: Text(
                                  'CKR - RSK (Ke Rusak)',
                                  style: TextStyle(fontSize: 12),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                            onChanged: _isSaving
                                ? null
                                : (v) {
                              if (v != null && v != _arahMutasi) {
                                setState(() {
                                  _arahMutasi = v;
                                  _keranjangItems.clear();
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(currentCategory),
                            initialValue: currentCategory,
                            isExpanded: true,
                            isDense: true,
                            dropdownColor: AppColors.surfaceWhite,
                            decoration: const InputDecoration(
                              labelText: 'Kategori',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                            ),
                            items: kStokCategories
                                .map(
                                  (cat) => DropdownMenuItem(
                                value: cat,
                                child: Text(
                                  cat,
                                  style: const TextStyle(fontSize: 12),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                                .toList(),
                            onChanged: _isSaving
                                ? null
                                : (v) {
                              if (v != null && v != currentCategory) {
                                setState(() {
                                  _selectedCategory = v;
                                  if (_rusakKeStok.containsKey(v) &&
                                      _arahMutasi != 'RSK - CKR' &&
                                      _arahMutasi != 'CKR - RSK') {
                                    _arahMutasi = 'RSK - CKR';
                                    _keranjangItems.clear();
                                  }
                                });
                                _resetInputBarang();
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: TextFormField(
                            key: ValueKey('no_surat_$_prefixSuratJalan'),
                            controller: _noSuratBelakangCtrl,
                            enabled: !_isSaving,
                            keyboardType: TextInputType.text,
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              labelText: 'No. Surat Jalan',
                              prefixText: _prefixSuratJalan,
                              hintText: '260001',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Wajib diisi';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.borderSoft),
              Container(
                color: AppColors.surfaceWhite,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('items')
                      .where('kategori', isEqualTo: currentCategory)
                      .snapshots(),
                  builder: (context, snapshot) {
                    final docs = snapshot.data?.docs ?? [];
                    final allItems = docs
                        .map((doc) {
                      final d = _docMap(doc);
                      return {
                        'id': doc.id,
                        'nama': (d['nama_barang'] ?? '').toString().trim(),
                        'satuan': (d['satuan'] ?? 'pcs').toString().trim(),
                        'stok': StokLedgerService.parseAngka(
                          d['stok_akhir'] ?? d['saldo_awal'],
                        ),
                      };
                    })
                        .where((m) => (m['nama'] as String).isNotEmpty)
                        .toList()
                      ..sort(
                            (a, b) => (a['nama'] as String)
                            .toLowerCase()
                            .compareTo((b['nama'] as String).toLowerCase()),
                      );

                    final normalizedQuery = _norm(_queryBarang);
                    final suggestions = normalizedQuery.isNotEmpty
                        ? allItems
                        .where(
                          (m) => _norm(m['nama'] as String)
                          .contains(normalizedQuery),
                    )
                        .toList()
                        : [];

                    final showSuggestions =
                        _selectedItemId == null && suggestions.isNotEmpty;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              flex: 4,
                              child: TextField(
                                controller: _cariBarangCtrl,
                                enabled: !_isSaving,
                                style: const TextStyle(fontSize: 13),
                                decoration: InputDecoration(
                                  labelText: 'Cari Nama Barang',
                                  hintText: 'Ketik nama...',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 7,
                                  ),
                                  suffixIcon: _queryBarang.isNotEmpty
                                      ? IconButton(
                                    icon: const Icon(
                                      Icons.clear,
                                      size: 16,
                                    ),
                                    onPressed: _isSaving
                                        ? null
                                        : _resetInputBarang,
                                  )
                                      : null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: _qtyCtrl,
                                enabled: !_isSaving,
                                keyboardType: TextInputType.number,
                                style: const TextStyle(fontSize: 13),
                                decoration: const InputDecoration(
                                  labelText: 'Jumlah',
                                  hintText: '0',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 7,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            SizedBox(
                              height: 38,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.headerSteel,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                ),
                                onPressed: _isSaving ? null : _tambahKeDaftar,
                                child: const Icon(Icons.add, size: 20),
                              ),
                            ),
                          ],
                        ),
                        if (showSuggestions)
                          Container(
                            margin: const EdgeInsets.only(top: 6),
                            constraints: const BoxConstraints(maxHeight: 120),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceWhite,
                              border: Border.all(color: AppColors.borderSoft),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: suggestions.length,
                              separatorBuilder: (context, idx) => const Divider(
                                height: 1,
                                color: AppColors.borderSoft,
                              ),
                              itemBuilder: (context, idx) {
                                final item = suggestions[idx];
                                final nama = item['nama'] as String;
                                final stok = item['stok'] as int;
                                return ListTile(
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  title: Text(
                                    nama,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  trailing: Text(
                                    'Stok: ${_fmt(stok)}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                  onTap: () {
                                    setState(() {
                                      _selectedItemId = item['id'] as String;
                                      _selectedItemName = nama;
                                      _selectedItemSatuan =
                                          (item['satuan'] ?? 'pcs').toString();
                                      _selectedItemStok = stok;
                                    });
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
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              if (_selectedItemId != null)
                                Text(
                                  'Stok tersedia: ${_fmt(_selectedItemStok)}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textMuted,
                                  ),
                                )
                              else
                                Text(
                                  'Total master: ${_fmt(allItems.length)} item',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              InkWell(
                                onTap: _isSaving
                                    ? null
                                    : () => setState(
                                      () =>
                                  _showKeterangan = !_showKeterangan,
                                ),
                                child: Text(
                                  _showKeterangan
                                      ? '- Sembunyikan catatan'
                                      : '+ Tambah catatan (opsional)',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.headerSteel,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_showKeterangan)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: TextField(
                              controller: _keteranganCtrl,
                              enabled: !_isSaving,
                              style: const TextStyle(fontSize: 12),
                              decoration: const InputDecoration(
                                labelText: 'Catatan Tambahan',
                                hintText: 'Contoh: Kirim proyek / retur',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              const Divider(height: 1, color: AppColors.borderSoft),
              Container(
                color: AppColors.headerSteel,
                padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Daftar Barang Dipindahkan',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${_fmt(_keranjangItems.length)} item',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (_keranjangItems.isEmpty)
                Container(
                  width: double.infinity,
                  color: AppColors.surfaceWhite,
                  padding: const EdgeInsets.all(20),
                  child: const Center(
                    child: Text(
                      'Belum ada barang ditambahkan ke daftar.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _keranjangItems.length,
                  separatorBuilder: (context, idx) => const Divider(
                    height: 1,
                    color: AppColors.borderSoft,
                  ),
                  itemBuilder: (context, idx) {
                    final item = _keranjangItems[idx] as Map<String, dynamic>;
                    final nama = item['nama_barang'].toString();
                    final kat = item['kategori'].toString();
                    final satuan = (item['satuan'] ?? 'pcs').toString();
                    final qty = StokLedgerService.parseAngka(item['qty']);

                    return Container(
                      color: AppColors.surfaceWhite,
                      child: ListTile(
                        dense: true,
                        title: Text(
                          nama,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          '$kat • $_arahMutasi',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${_fmt(qty)} $satuan',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              tooltip: 'Hapus dari daftar',
                              icon: const Icon(
                                Icons.close,
                                size: 18,
                                color: Colors.red,
                              ),
                              onPressed: _isSaving
                                  ? null
                                  : () => setState(
                                    () => _keranjangItems.removeAt(idx),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surfaceWhite,
          border: Border(
            top: BorderSide(color: AppColors.borderSoft),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.headerSteel,
                  foregroundColor: Colors.white,
                ),
                onPressed: _isSaving ? null : _simpanPemindahan,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: Text(
                  _isSaving ? 'Menyimpan...' : 'Simpan Pemindahan',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}