import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/stok_ledger_service.dart';
import '../theme/app_theme.dart';

class RincianPemindahanPage extends StatefulWidget {
  final String kategori;
  final String noSuratJalan;
  final String username;
  final bool isAdmin;

  const RincianPemindahanPage({
    super.key,
    required this.kategori,
    required this.noSuratJalan,
    required this.username,
    required this.isAdmin,
  });

  @override
  State<RincianPemindahanPage> createState() => _RincianPemindahanPageState();
}

class _RincianPemindahanPageState extends State<RincianPemindahanPage> {
  late String _currentNoSurat;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _currentNoSurat = widget.noSuratJalan;
  }

  String _norm(String s) =>
      s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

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

  String _tglPenuh(DateTime? dt) {
    if (dt == null) return '-';
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    return '$dd-$mm-${dt.year}';
  }

  Future<List<dynamic>> _loadMasterItems(String kategori) async {
    final snap = await FirebaseFirestore.instance
        .collection('items')
        .where('kategori', isEqualTo: kategori)
        .get()
        .timeout(const Duration(seconds: 12));

    final list = snap.docs
        .map((doc) {
      final d = doc.data();
      return <dynamic>[
        doc.id,
        (d['nama_barang'] ?? '').toString().trim(),
        (d['satuan'] ?? 'pcs').toString().trim(),
      ];
    })
        .where((row) => row[1].toString().isNotEmpty)
        .toList()
      ..sort(
            (a, b) => a[1]
            .toString()
            .toLowerCase()
            .compareTo(b[1].toString().toLowerCase()),
      );

    return list;
  }

  String _itemId(dynamic row) =>
      (row is List && row.isNotEmpty) ? (row[0] ?? '').toString() : '';

  String _itemNama(dynamic row) =>
      (row is List && row.length > 1) ? (row[1] ?? '').toString() : '';

  String _itemSatuan(dynamic row) =>
      (row is List && row.length > 2 && (row[2] ?? '').toString().isNotEmpty)
          ? (row[2] ?? '').toString()
          : 'pcs';

  bool _isRskToCkrDoc(Map<String, dynamic> d, String noSurat) {
    if (StokLedgerService.isRskToCkr(d)) return true;
    return noSurat.trim().toUpperCase().startsWith('RSK-CKR');
  }

  Future<void> _syncTargetRskDoc({
    required FirebaseFirestore db,
    required String namaBarang,
    required String noSuratJalan,
    required int qty,
    required String keterangan,
    required Timestamp tanggal,
    String? asalItemId,
    String? oldNamaBarang,
    String? oldNoSuratJalan,
  }) async {
    final targetKat = StokLedgerService.targetKategoriFromRusak(widget.kategori);
    if (targetKat == null) return;

    final targetItemId = await StokLedgerService.findMatchingItemId(
      targetKategori: targetKat,
      namaBarang: namaBarang,
    );
    if (targetItemId == null || targetItemId.isEmpty) return;

    final cleanNo = noSuratJalan.trim();
    final lookupNo = (oldNoSuratJalan ?? cleanNo).trim();

    QuerySnapshot existing = await db
        .collection('kartu_stok')
        .where('item_id', isEqualTo: targetItemId)
        .where('no_surat_jalan', isEqualTo: lookupNo)
        .get();

    if (existing.docs.isEmpty &&
        oldNamaBarang != null &&
        oldNamaBarang.trim().isNotEmpty) {
      final byOldName = await db
          .collection('kartu_stok')
          .where('item_id', isEqualTo: targetItemId)
          .where('no_surat_jalan', isEqualTo: cleanNo)
          .get();
      for (final d in byOldName.docs) {
        final data = _docMap(d);
        if (_norm((data['nama_barang'] ?? '').toString()) ==
            _norm(oldNamaBarang)) {
          existing = byOldName;
          break;
        }
      }
    }

    final payload = <String, dynamic>{
      'item_id': targetItemId,
      'kategori': targetKat,
      'nama_barang': namaBarang.trim(),
      'no_ckr': cleanNo,
      'no_surat_jalan': cleanNo,
      'tipe': 'masuk',
      'arah_mutasi': 'RSK - CKR',
      'mutasi_rusak': true,
      'qty': qty,
      'masuk': qty,
      'keluar': 0,
      'keterangan': keterangan.trim(),
      'dibuat_oleh': widget.username,
      'tanggal': tanggal,
      'updated_at': FieldValue.serverTimestamp(),
    };

    if (existing.docs.isNotEmpty) {
      await existing.docs.first.reference.update(payload);
    } else {
      await db.collection('kartu_stok').add(payload);
    }

    await StokLedgerService.recalculateItemLedger(targetItemId);
    if (asalItemId != null &&
        asalItemId.isNotEmpty &&
        asalItemId != targetItemId) {
      await StokLedgerService.recalculateItemLedger(asalItemId);
    }
  }

  Future<void> _deleteTargetRskDoc({
    required FirebaseFirestore db,
    required String namaBarang,
    required String noSuratJalan,
    String? asalItemId,
  }) async {
    final targetKat = StokLedgerService.targetKategoriFromRusak(widget.kategori);
    if (targetKat == null) return;

    final targetItemId = await StokLedgerService.findMatchingItemId(
      targetKategori: targetKat,
      namaBarang: namaBarang,
    );
    if (targetItemId == null || targetItemId.isEmpty) return;

    final snap = await db
        .collection('kartu_stok')
        .where('item_id', isEqualTo: targetItemId)
        .where('no_surat_jalan', isEqualTo: noSuratJalan.trim())
        .get();

    for (final doc in snap.docs) {
      final d = _docMap(doc);
      if (_norm((d['nama_barang'] ?? '').toString()) == _norm(namaBarang)) {
        await doc.reference.delete();
      }
    }

    await StokLedgerService.recalculateItemLedger(targetItemId);
    if (asalItemId != null &&
        asalItemId.isNotEmpty &&
        asalItemId != targetItemId) {
      await StokLedgerService.recalculateItemLedger(asalItemId);
    }
  }

  Future<void> _updateNoSuratAllDocs({
    required FirebaseFirestore db,
    required String oldNoSurat,
    required String newNoSurat,
  }) async {
    final cleanOld = oldNoSurat.trim();
    final cleanNew = newNoSurat.trim();
    if (cleanNew.isEmpty || cleanOld == cleanNew) return;

    final bySurat = await db
        .collection('kartu_stok')
        .where('no_surat_jalan', isEqualTo: cleanOld)
        .get();
    final byCkr = await db
        .collection('kartu_stok')
        .where('no_ckr', isEqualTo: cleanOld)
        .get();

    final Map<String, DocumentReference> uniqueRefs = {};
    for (final d in bySurat.docs) {
      uniqueRefs[d.reference.path] = d.reference;
    }
    for (final d in byCkr.docs) {
      uniqueRefs[d.reference.path] = d.reference;
    }

    WriteBatch batch = db.batch();
    int ops = 0;
    for (final ref in uniqueRefs.values) {
      batch.update(ref, {
        'no_surat_jalan': cleanNew,
        'no_ckr': cleanNew,
        'updated_at': FieldValue.serverTimestamp(),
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
  }

  Widget _buildSuggestionBox({
    required List<dynamic> suggestions,
    required void Function(dynamic item) onSelect,
  }) {
    if (suggestions.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        border: Border.all(color: AppColors.borderSoft),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < suggestions.length; i++) ...[
            if (i > 0)
              const Divider(height: 1, color: AppColors.borderSoft),
            InkWell(
              onTap: () => onSelect(suggestions[i]),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _itemNama(suggestions[i]),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _itemSatuan(suggestions[i]),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showHapusSuratJalanDialog({required int jumlahItem}) async {
    if (_isBusy || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    bool deleting = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: !deleting,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          return AlertDialog(
            backgroundColor: AppColors.surfaceWhite,
            title: const Text(
              'Hapus Surat Jalan',
              style: TextStyle(color: AppColors.textPrimary),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _currentNoSurat,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Kategori: ${widget.kategori} • ${StokLedgerService.formatRibuan(jumlahItem)} item',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Seluruh rincian barang pada nomor surat jalan ini akan dihapus permanen dan stok kartu stok akan dihitung ulang. Lanjutkan?',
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
                onPressed:
                deleting ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                ),
                onPressed: deleting
                    ? null
                    : () async {
                  if (dialogCtx.mounted) {
                    setDialogState(() => deleting = true);
                  }
                  if (mounted) {
                    setState(() => _isBusy = true);
                  }
                  try {
                    final db = FirebaseFirestore.instance;
                    final targetNo = _currentNoSurat.trim();

                    final bySurat = await db
                        .collection('kartu_stok')
                        .where('no_surat_jalan', isEqualTo: targetNo)
                        .get();
                    final byCkr = await db
                        .collection('kartu_stok')
                        .where('no_ckr', isEqualTo: targetNo)
                        .get();

                    final Map<String, DocumentSnapshot> uniqueDocs = {};
                    for (final d in bySurat.docs) {
                      uniqueDocs[d.reference.path] = d;
                    }
                    for (final d in byCkr.docs) {
                      uniqueDocs[d.reference.path] = d;
                    }

                    final Set<String> touchedItemIds = {};
                    WriteBatch batch = db.batch();
                    int ops = 0;

                    for (final snapDoc in uniqueDocs.values) {
                      final data = _docMap(snapDoc);
                      final itemId =
                      (data['item_id'] ?? '').toString().trim();
                      if (itemId.isNotEmpty) {
                        touchedItemIds.add(itemId);
                      }
                      batch.delete(snapDoc.reference);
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

                    final targetKat =
                    StokLedgerService.targetKategoriFromRusak(
                      widget.kategori,
                    );
                    if (targetKat != null) {
                      for (final snapDoc in uniqueDocs.values) {
                        final data = _docMap(snapDoc);
                        if (_isRskToCkrDoc(data, targetNo)) {
                          final namaBrg =
                          (data['nama_barang'] ?? '').toString();
                          if (namaBrg.isNotEmpty) {
                            final tItemId =
                            await StokLedgerService.findMatchingItemId(
                              targetKategori: targetKat,
                              namaBarang: namaBrg,
                            );
                            if (tItemId != null && tItemId.isNotEmpty) {
                              final tSnap = await db
                                  .collection('kartu_stok')
                                  .where('item_id', isEqualTo: tItemId)
                                  .where(
                                'no_surat_jalan',
                                isEqualTo: targetNo,
                              )
                                  .get();
                              for (final td in tSnap.docs) {
                                await td.reference.delete();
                              }
                              touchedItemIds.add(tItemId);
                            }
                          }
                        }
                      }
                    }

                    for (final itemId in touchedItemIds) {
                      await StokLedgerService.recalculateItemLedger(
                        itemId,
                      );
                    }

                    if (dialogCtx.mounted) {
                      Navigator.of(dialogCtx).pop();
                    }
                    if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Surat jalan "$targetNo" beserta isinya berhasil dihapus.',
                          ),
                        ),
                      );
                      navigator.pop(true);
                    }
                  } catch (e) {
                    if (dialogCtx.mounted) {
                      setDialogState(() => deleting = false);
                    }
                    if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(
                          content:
                          Text('Gagal menghapus surat jalan: $e'),
                        ),
                      );
                    }
                  } finally {
                    if (mounted) {
                      setState(() => _isBusy = false);
                    }
                  }
                },
                child: Text(deleting ? 'Menghapus...' : 'Hapus Semua'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showTambahItemKeSuratDialog({
    required DateTime? tanggalSurat,
    required String keteranganSurat,
    required String tipeDefault,
    required int nextUrutan,
  }) async {
    if (_isBusy || !mounted) return;

    List<dynamic> masterItems = [];
    bool loadingItems = true;
    String? loadError;

    String? selectedId;
    String? selectedNama;
    String selectedSatuan = 'pcs';
    final cariCtrl = TextEditingController();
    final qtyCtrl = TextEditingController();
    final ketCtrl = TextEditingController(
      text: keteranganSurat == '-' ? '' : keteranganSurat,
    );
    final messenger = ScaffoldMessenger.of(context);
    bool saving = false;
    bool startedLoad = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: !saving,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            if (!startedLoad) {
              startedLoad = true;
              _loadMasterItems(widget.kategori).then((items) {
                if (!dialogCtx.mounted) return;
                setDialogState(() {
                  masterItems = items;
                  loadingItems = false;
                  loadError = null;
                });
              }).catchError((e) {
                if (!dialogCtx.mounted) return;
                setDialogState(() {
                  loadingItems = false;
                  loadError = 'Gagal memuat daftar barang: $e';
                });
              });
            }

            final q = _norm(cariCtrl.text);
            final suggestions = (!loadingItems &&
                selectedId == null &&
                q.isNotEmpty)
                ? masterItems
                .where((row) => _norm(_itemNama(row)).contains(q))
                .take(6)
                .toList()
                : [];

            return AlertDialog(
              backgroundColor: AppColors.surfaceWhite,
              title: const Text(
                'Tambah Barang ke Surat Jalan',
                style: TextStyle(color: AppColors.textPrimary),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'No. Surat Jalan: $_currentNoSurat',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (loadingItems)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Memuat daftar barang...',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (loadError != null)
                      Text(
                        loadError!,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.red.shade700,
                        ),
                      )
                    else ...[
                        TextField(
                          controller: cariCtrl,
                          enabled: !saving,
                          textCapitalization: TextCapitalization.characters,
                          style: const TextStyle(fontSize: 13),
                          decoration: InputDecoration(
                            labelText: 'Cari Nama Barang',
                            hintText: 'Ketik nama barang...',
                            prefixIcon: const Icon(
                              Icons.search,
                              size: 18,
                              color: AppColors.textMuted,
                            ),
                            isDense: true,
                            suffixIcon: cariCtrl.text.isNotEmpty
                                ? IconButton(
                              icon: const Icon(Icons.clear, size: 16),
                              onPressed: saving
                                  ? null
                                  : () {
                                cariCtrl.clear();
                                if (dialogCtx.mounted) {
                                  setDialogState(() {
                                    selectedId = null;
                                    selectedNama = null;
                                    selectedSatuan = 'pcs';
                                  });
                                }
                              },
                            )
                                : null,
                          ),
                          onChanged: (_) {
                            if (!dialogCtx.mounted) return;
                            setDialogState(() {
                              if (selectedNama != null &&
                                  _norm(selectedNama!) != _norm(cariCtrl.text)) {
                                selectedId = null;
                                selectedNama = null;
                                selectedSatuan = 'pcs';
                              }
                            });
                          },
                        ),
                        _buildSuggestionBox(
                          suggestions: suggestions,
                          onSelect: (item) {
                            final nama = _itemNama(item);
                            cariCtrl.value = TextEditingValue(
                              text: nama,
                              selection: TextSelection.collapsed(
                                offset: nama.length,
                              ),
                            );
                            if (dialogCtx.mounted) {
                              setDialogState(() {
                                selectedId = _itemId(item);
                                selectedNama = nama;
                                selectedSatuan = _itemSatuan(item);
                              });
                            }
                          },
                        ),
                      ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: qtyCtrl,
                      enabled: !saving && !loadingItems,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Jumlah (Qty)',
                        hintText: '0',
                        suffixText: selectedSatuan,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: ketCtrl,
                      enabled: !saving && !loadingItems,
                      decoration: const InputDecoration(
                        labelText: 'Keterangan (Opsional)',
                        hintText: 'Tambahan item / catatan',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed:
                  saving ? null : () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.headerSteel,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: (saving || loadingItems)
                      ? null
                      : () async {
                    String? finalId = selectedId;
                    String? finalNama = selectedNama;

                    if (finalId == null || finalNama == null) {
                      final typed = _norm(cariCtrl.text);
                      for (final row in masterItems) {
                        if (_norm(_itemNama(row)) == typed) {
                          finalId = _itemId(row);
                          finalNama = _itemNama(row);
                          break;
                        }
                      }
                    }

                    if (finalId == null ||
                        finalNama == null ||
                        finalNama.isEmpty) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Ketik dan pilih nama barang dari daftar saran.',
                          ),
                        ),
                      );
                      return;
                    }

                    final qty =
                    StokLedgerService.parseAngka(qtyCtrl.text);
                    if (qty <= 0) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text('Masukkan jumlah lebih dari 0.'),
                        ),
                      );
                      return;
                    }

                    if (dialogCtx.mounted) {
                      setDialogState(() => saving = true);
                    }
                    if (mounted) {
                      setState(() => _isBusy = true);
                    }
                    try {
                      final db = FirebaseFirestore.instance;
                      final isKeluar =
                          tipeDefault.trim().toLowerCase() == 'keluar';
                      final stamp = Timestamp.fromDate(
                        tanggalSurat ?? DateTime.now(),
                      );
                      final ketFinal = ketCtrl.text.trim();

                      await db.collection('kartu_stok').add({
                        'item_id': finalId,
                        'kategori': widget.kategori,
                        'nama_barang': finalNama,
                        'no_ckr': _currentNoSurat,
                        'no_surat_jalan': _currentNoSurat,
                        'tipe': isKeluar ? 'keluar' : 'masuk',
                        'qty': qty,
                        'masuk': isKeluar ? 0 : qty,
                        'keluar': isKeluar ? qty : 0,
                        'keterangan': ketFinal,
                        'urutan': nextUrutan,
                        'dibuat_oleh': widget.username,
                        'tanggal': stamp,
                      });

                      await StokLedgerService.recalculateItemLedger(
                        finalId,
                      );

                      if (_isRskToCkrDoc(
                        {
                          'keterangan': ketFinal,
                          'arah_mutasi':
                          _currentNoSurat.toUpperCase().startsWith(
                            'RSK-CKR',
                          )
                              ? 'RSK - CKR'
                              : '',
                        },
                        _currentNoSurat,
                      )) {
                        await _syncTargetRskDoc(
                          db: db,
                          namaBarang: finalNama,
                          noSuratJalan: _currentNoSurat,
                          qty: qty,
                          keterangan: ketFinal,
                          tanggal: stamp,
                          asalItemId: finalId,
                        );
                      }

                      if (dialogCtx.mounted) {
                        Navigator.of(dialogCtx).pop();
                      }
                      if (mounted) {
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              '"$finalNama" ditambahkan ke $_currentNoSurat.',
                            ),
                          ),
                        );
                      }
                    } catch (e) {
                      if (dialogCtx.mounted) {
                        setDialogState(() => saving = false);
                      }
                      if (mounted) {
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text('Gagal menambah item: $e'),
                          ),
                        );
                      }
                    } finally {
                      if (mounted) {
                        setState(() => _isBusy = false);
                      }
                    }
                  },
                  child: Text(saving ? 'Menyimpan...' : 'Simpan'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showEditOrDeleteItemDialog({
    required DocumentSnapshot doc,
    required Map<String, dynamic> docData,
  }) async {
    if (_isBusy || !mounted) return;

    final oldItemId = (docData['item_id'] ?? '').toString().trim();
    final oldNama = (docData['nama_barang'] ?? '').toString().trim();
    final oldQty = StokLedgerService.parseAngka(docData['qty']);
    final oldKet = (docData['keterangan'] ?? '').toString().trim();
    final tipe = (docData['tipe'] ?? 'keluar').toString().trim().toLowerCase();
    final bool isKeluar = tipe == 'keluar';

    List<dynamic> masterItems = [];
    bool loadingItems = true;
    String selectedNama = oldNama;
    String selectedItemId = oldItemId;
    bool isSearchingNewName = false;

    final noSuratCtrl = TextEditingController(text: _currentNoSurat);
    final cariBarangCtrl = TextEditingController(text: selectedNama);
    final qtyCtrl = TextEditingController(text: '$oldQty');
    final ketCtrl = TextEditingController(text: oldKet);
    final messenger = ScaffoldMessenger.of(context);
    bool processing = false;
    bool startedLoad = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: !processing,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            if (!startedLoad) {
              startedLoad = true;
              _loadMasterItems(widget.kategori).then((items) {
                if (!dialogCtx.mounted) return;
                String resolvedId = selectedItemId;
                String resolvedNama = selectedNama;
                for (final row in items) {
                  if (_norm(_itemNama(row)) == _norm(oldNama)) {
                    resolvedId = _itemId(row);
                    resolvedNama = _itemNama(row);
                    break;
                  }
                }
                setDialogState(() {
                  masterItems = items;
                  selectedItemId = resolvedId;
                  selectedNama = resolvedNama;
                  loadingItems = false;
                });
              }).catchError((_) {
                if (!dialogCtx.mounted) return;
                setDialogState(() {
                  loadingItems = false;
                });
              });
            }

            final q = _norm(cariBarangCtrl.text);
            final suggestions = (!loadingItems &&
                isSearchingNewName &&
                q.isNotEmpty)
                ? masterItems
                .where((row) => _norm(_itemNama(row)).contains(q))
                .take(6)
                .toList()
                : [];

            return AlertDialog(
              backgroundColor: AppColors.surfaceWhite,
              title: const Text(
                'Ubah / Hapus Item',
                style: TextStyle(color: AppColors.textPrimary),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: noSuratCtrl,
                      enabled: !processing,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'No. Surat Jalan',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: cariBarangCtrl,
                      enabled: !processing,
                      textCapitalization: TextCapitalization.characters,
                      style: const TextStyle(fontSize: 13),
                      decoration: InputDecoration(
                        labelText: 'Cari Nama Barang',
                        hintText: 'Ketik nama barang...',
                        prefixIcon: const Icon(
                          Icons.search,
                          size: 18,
                          color: AppColors.textMuted,
                        ),
                        isDense: true,
                        suffixIcon: cariBarangCtrl.text.isNotEmpty
                            ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: processing
                              ? null
                              : () {
                            cariBarangCtrl.clear();
                            if (dialogCtx.mounted) {
                              setDialogState(() {
                                isSearchingNewName = true;
                                selectedItemId = '';
                                selectedNama = '';
                              });
                            }
                          },
                        )
                            : null,
                      ),
                      onChanged: (_) {
                        if (!dialogCtx.mounted) return;
                        setDialogState(() {
                          isSearchingNewName = true;
                          if (_norm(cariBarangCtrl.text) !=
                              _norm(selectedNama)) {
                            selectedItemId = '';
                          }
                        });
                      },
                    ),
                    _buildSuggestionBox(
                      suggestions: suggestions,
                      onSelect: (item) {
                        final nama = _itemNama(item);
                        cariBarangCtrl.value = TextEditingValue(
                          text: nama,
                          selection: TextSelection.collapsed(
                            offset: nama.length,
                          ),
                        );
                        if (dialogCtx.mounted) {
                          setDialogState(() {
                            isSearchingNewName = false;
                            selectedItemId = _itemId(item);
                            selectedNama = nama;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: qtyCtrl,
                      enabled: !processing,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Jumlah (Qty)',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: ketCtrl,
                      enabled: !processing,
                      decoration: const InputDecoration(
                        labelText: 'Keterangan (Opsional)',
                        hintText: 'Tambahkan catatan / retur',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.red.shade700,
                        ),
                        onPressed: processing
                            ? null
                            : () async {
                          if (dialogCtx.mounted) {
                            setDialogState(() => processing = true);
                          }
                          if (mounted) {
                            setState(() => _isBusy = true);
                          }
                          try {
                            final db = FirebaseFirestore.instance;
                            await doc.reference.delete();
                            if (oldItemId.isNotEmpty) {
                              await StokLedgerService
                                  .recalculateItemLedger(oldItemId);
                            }
                            if (_isRskToCkrDoc(
                              docData,
                              _currentNoSurat,
                            )) {
                              await _deleteTargetRskDoc(
                                db: db,
                                namaBarang: oldNama,
                                noSuratJalan: _currentNoSurat,
                                asalItemId: oldItemId,
                              );
                            }
                            if (dialogCtx.mounted) {
                              Navigator.of(dialogCtx).pop();
                            }
                            if (mounted) {
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '"$oldNama" dihapus dari surat jalan.',
                                  ),
                                ),
                              );
                            }
                          } catch (e) {
                            if (dialogCtx.mounted) {
                              setDialogState(() => processing = false);
                            }
                            if (mounted) {
                              messenger.showSnackBar(
                                SnackBar(
                                  content:
                                  Text('Gagal menghapus item: $e'),
                                ),
                              );
                            }
                          } finally {
                            if (mounted) {
                              setState(() => _isBusy = false);
                            }
                          }
                        },
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Hapus'),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed:
                  processing ? null : () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.headerSteel,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: processing
                      ? null
                      : () async {
                    final noSuratBaru = noSuratCtrl.text.trim();
                    final qtyBaru =
                    StokLedgerService.parseAngka(qtyCtrl.text);
                    final ketBaru = ketCtrl.text.trim();

                    String finalId = selectedItemId;
                    String finalNama = selectedNama.isNotEmpty
                        ? selectedNama
                        : cariBarangCtrl.text.trim();

                    if (finalId.isEmpty && finalNama.isNotEmpty) {
                      final typed = _norm(finalNama);
                      for (final row in masterItems) {
                        if (_norm(_itemNama(row)) == typed) {
                          finalId = _itemId(row);
                          finalNama = _itemNama(row);
                          break;
                        }
                      }
                    }

                    if (noSuratBaru.isEmpty) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text(
                            'No. Surat Jalan tidak boleh kosong.',
                          ),
                        ),
                      );
                      return;
                    }
                    if (finalNama.isEmpty) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Nama barang tidak boleh kosong.',
                          ),
                        ),
                      );
                      return;
                    }
                    if (qtyBaru <= 0) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content:
                          Text('Jumlah (Qty) harus lebih dari 0.'),
                        ),
                      );
                      return;
                    }

                    if (dialogCtx.mounted) {
                      setDialogState(() => processing = true);
                    }
                    if (mounted) {
                      setState(() => _isBusy = true);
                    }
                    try {
                      final db = FirebaseFirestore.instance;
                      final oldSurat = _currentNoSurat;
                      final effectiveItemId =
                      finalId.isNotEmpty ? finalId : oldItemId;

                      await doc.reference.update({
                        'item_id': effectiveItemId,
                        'kategori': widget.kategori,
                        'nama_barang': finalNama,
                        'no_surat_jalan': noSuratBaru,
                        'no_ckr': noSuratBaru,
                        'qty': qtyBaru,
                        'masuk': isKeluar ? 0 : qtyBaru,
                        'keluar': isKeluar ? qtyBaru : 0,
                        'keterangan': ketBaru,
                        'updated_at': FieldValue.serverTimestamp(),
                      });

                      if (oldSurat != noSuratBaru) {
                        await _updateNoSuratAllDocs(
                          db: db,
                          oldNoSurat: oldSurat,
                          newNoSurat: noSuratBaru,
                        );
                      }

                      final touched = <String>{
                        if (oldItemId.isNotEmpty) oldItemId,
                        if (finalId.isNotEmpty) finalId,
                      };
                      for (final id in touched) {
                        await StokLedgerService.recalculateItemLedger(
                          id,
                        );
                      }

                      final mergedForCheck = <String, dynamic>{
                        ...docData,
                        'keterangan': ketBaru,
                      };
                      if (_isRskToCkrDoc(mergedForCheck, noSuratBaru)) {
                        final docDate =
                            _extractDate(docData['tanggal']) ??
                                DateTime.now();
                        if (_norm(oldNama) != _norm(finalNama)) {
                          await _deleteTargetRskDoc(
                            db: db,
                            namaBarang: oldNama,
                            noSuratJalan: oldSurat,
                            asalItemId: oldItemId,
                          );
                        }
                        await _syncTargetRskDoc(
                          db: db,
                          namaBarang: finalNama,
                          noSuratJalan: noSuratBaru,
                          qty: qtyBaru,
                          keterangan: ketBaru,
                          tanggal: Timestamp.fromDate(docDate),
                          asalItemId: effectiveItemId,
                          oldNamaBarang: oldNama,
                          oldNoSuratJalan: oldSurat,
                        );
                      }

                      if (mounted && oldSurat != noSuratBaru) {
                        setState(() => _currentNoSurat = noSuratBaru);
                      }
                      if (dialogCtx.mounted) {
                        Navigator.of(dialogCtx).pop();
                      }
                      if (mounted) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Perubahan item berhasil disimpan.',
                            ),
                          ),
                        );
                      }
                    } catch (e) {
                      if (dialogCtx.mounted) {
                        setDialogState(() => processing = false);
                      }
                      if (mounted) {
                        messenger.showSnackBar(
                          SnackBar(
                            content:
                            Text('Gagal menyimpan perubahan: $e'),
                          ),
                        );
                      }
                    } finally {
                      if (mounted) {
                        setState(() => _isBusy = false);
                      }
                    }
                  },
                  child: Text(processing ? 'Menyimpan...' : 'Simpan'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('kartu_stok')
          .where('no_surat_jalan', isEqualTo: _currentNoSurat)
          .snapshots(),
      builder: (context, snapshot) {
        final docs = (snapshot.data?.docs ?? []).where((doc) {
          final d = _docMap(doc);
          final kat = (d['kategori'] ?? '').toString().trim();
          return kat == widget.kategori;
        }).toList()
          ..sort((a, b) {
            final da = _docMap(a);
            final dbData = _docMap(b);
            final urutA = StokLedgerService.parseAngka(da['urutan']);
            final urutB = StokLedgerService.parseAngka(dbData['urutan']);
            final cmpUrut = urutA.compareTo(urutB);
            if (cmpUrut != 0) return cmpUrut;

            final ta = _extractDate(da['tanggal']) ?? DateTime(1970);
            final tb = _extractDate(dbData['tanggal']) ?? DateTime(1970);
            final cmpTgl = ta.compareTo(tb);
            if (cmpTgl != 0) return cmpTgl;
            return a.id.compareTo(b.id);
          });

        DateTime? tglPertama;
        String keteranganTeks = '-';
        String tipeDefault = 'keluar';
        int maxUrutan = -1;

        for (final doc in docs) {
          final d = _docMap(doc);
          tglPertama ??= _extractDate(d['tanggal']);
          final t = (d['tipe'] ?? '').toString().trim().toLowerCase();
          if (t == 'masuk' || t == 'keluar') {
            tipeDefault = t;
          }
          final ket = (d['keterangan'] ?? '').toString().trim();
          if (ket.isNotEmpty && keteranganTeks == '-') {
            keteranganTeks = ket;
          }
          final urut = StokLedgerService.parseAngka(d['urutan']);
          if (urut > maxUrutan) maxUrutan = urut;
        }

        return Scaffold(
          backgroundColor: AppColors.bgMinimal,
          appBar: AppBar(
            backgroundColor: AppColors.headerSteel,
            foregroundColor: Colors.white,
            title: const Text(
              'Rincian Pemindahan Barang',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            actions: [
              IconButton(
                tooltip: 'Hapus Surat Jalan',
                onPressed: _isBusy || docs.isEmpty
                    ? null
                    : () => _showHapusSuratJalanDialog(
                  jumlahItem: docs.length,
                ),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          body: snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData
              ? const Center(child: CircularProgressIndicator())
              : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isBusy)
                const LinearProgressIndicator(
                  minHeight: 3,
                  color: AppColors.headerSteel,
                ),
              Container(
                width: double.infinity,
                color: AppColors.surfaceWhite,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _currentNoSurat,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Kategori: ${widget.kategori}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Tanggal: ${_tglPenuh(tglPertama)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Keterangan: $keteranganTeks',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.borderSoft),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Daftar Barang dalam Surat Jalan',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.headerSteel,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _isBusy
                          ? null
                          : () => _showTambahItemKeSuratDialog(
                        tanggalSurat: tglPertama,
                        keteranganSurat: keteranganTeks,
                        tipeDefault: tipeDefault,
                        nextUrutan: maxUrutan + 1,
                      ),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text(
                        'Tambah Barang',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: docs.isEmpty
                    ? const Center(
                  child: Text(
                    'Tidak ada rincian barang.',
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                )
                    : ListView.separated(
                  itemCount: docs.length,
                  separatorBuilder: (context, idx) =>
                  const Divider(
                    height: 1,
                    color: AppColors.borderSoft,
                  ),
                  itemBuilder: (context, idx) {
                    final doc = docs[idx];
                    final d = _docMap(doc);
                    final nama =
                    (d['nama_barang'] ?? '').toString();
                    final tipe =
                    (d['tipe'] ?? 'keluar').toString();
                    final qty =
                    StokLedgerService.parseAngka(d['qty']);
                    final ketItem =
                    (d['keterangan'] ?? '').toString().trim();

                    return Container(
                      color: AppColors.surfaceWhite,
                      child: ListTile(
                        title: Text(
                          nama,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          ketItem.isEmpty
                              ? '${widget.kategori} • Jenis: $tipe'
                              : '${widget.kategori} • Jenis: $tipe • $ketItem',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${StokLedgerService.formatRibuan(qty)} pcs',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              tooltip: 'Ubah / Hapus Item',
                              icon: const Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: AppColors.textMuted,
                              ),
                              onPressed: _isBusy
                                  ? null
                                  : () =>
                                  _showEditOrDeleteItemDialog(
                                    doc: doc,
                                    docData: d,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}