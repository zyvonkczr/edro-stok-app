import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/stok_categories.dart';
import '../services/stok_ledger_service.dart';
import '../theme/app_theme.dart';
import 'input_pemindahan_page.dart';
import 'rincian_pemindahan_page.dart';

class PemindahanBarangPage extends StatefulWidget {
  final String username;
  final bool isAdmin;

  const PemindahanBarangPage({
    super.key,
    required this.username,
    required this.isAdmin,
  });

  @override
  State<PemindahanBarangPage> createState() => _PemindahanBarangPageState();
}

class _PemindahanBarangPageState extends State<PemindahanBarangPage> {
  static const Set<String> _kategoriRusak = {
    'GUDANG RUSAK SAKLAR',
    'GUDANG RUSAK LAMPU',
    'GUDANG RUSAK KIPAS',
  };

  String _selectedCategory = kStokCategories.first;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      if (!mounted) return;
      setState(() => _query = _searchCtrl.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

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

  int _extractNomorSurat(String noSurat) {
    final matches = RegExp(r'\d+').allMatches(noSurat).toList();
    if (matches.isEmpty) return 0;
    return int.tryParse(matches.last.group(0) ?? '0') ?? 0;
  }

  String _tglPendek(DateTime? dt) {
    if (dt == null) return '-';
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final yy = (dt.year % 100).toString().padLeft(2, '0');
    return '$dd-$mm-$yy';
  }

  bool _isSaldoAwal(Map<String, dynamic> d) {
    if (d['sumber_import_csv'] == true) return true;
    final noDoc = (d['no_ckr'] ?? d['no_surat_jalan'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    return noDoc == 'SALDO AWAL';
  }

  bool _isMutasiRusakDoc(Map<String, dynamic> d) {
    if (d['mutasi_rusak'] == true) return true;
    final arah = (d['arah_mutasi'] ?? d['keterangan'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    if (arah.contains('CKR - RSK') || arah.contains('RSK - CKR')) {
      return true;
    }
    final noSurat = (d['no_surat_jalan'] ?? d['no_ckr'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    return noSurat.startsWith('RSK-');
  }

  int _compareSuratDesc(Map<String, dynamic> a, Map<String, dynamic> b) {
    final numA = _extractNomorSurat(a['no_surat'].toString());
    final numB = _extractNomorSurat(b['no_surat'].toString());
    final cmpNum = numB.compareTo(numA);
    if (cmpNum != 0) return cmpNum;

    final ta = a['tanggal'] as DateTime? ?? DateTime(1970);
    final tb = b['tanggal'] as DateTime? ?? DateTime(1970);
    final cmpTgl = tb.compareTo(ta);
    if (cmpTgl != 0) return cmpTgl;

    return b['no_surat'].toString().compareTo(a['no_surat'].toString());
  }

  List<dynamic> _buildSuratList(
      List<dynamic> docs,
      bool isRusakCategory,
      ) {
    final Map<String, Map<String, dynamic>> grouped = {};

    for (final rawDoc in docs) {
      if (rawDoc is! DocumentSnapshot) continue;
      final d = _docMap(rawDoc);
      if (_isSaldoAwal(d)) continue;

      if (!isRusakCategory && _isMutasiRusakDoc(d)) {
        continue;
      }

      final noSurat = (d['no_surat_jalan'] ?? d['no_ckr'] ?? '')
          .toString()
          .trim();
      if (noSurat.isEmpty) continue;

      final dt = _extractDate(d['tanggal']);
      final existing = grouped[noSurat];
      if (existing == null) {
        grouped[noSurat] = {
          'no_surat': noSurat,
          'tanggal': dt,
          'count': 1,
        };
      } else {
        existing['count'] = (existing['count'] as int) + 1;
        final prevDt = existing['tanggal'] as DateTime?;
        if (dt != null && (prevDt == null || dt.isAfter(prevDt))) {
          existing['tanggal'] = dt;
        }
      }
    }

    final result = grouped.values.where((m) {
      if (_query.isEmpty) return true;
      return m['no_surat'].toString().toLowerCase().contains(_query);
    }).toList()
      ..sort(_compareSuratDesc);

    return List<dynamic>.from(result);
  }

  @override
  Widget build(BuildContext context) {
    final currentCategory = kStokCategories.contains(_selectedCategory)
        ? _selectedCategory
        : kStokCategories.first;
    final bool isRusakCategory =
    _kategoriRusak.contains(currentCategory.trim().toUpperCase());

    return Scaffold(
      backgroundColor: AppColors.bgMinimal,
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('kartu_stok')
            .where('kategori', isEqualTo: currentCategory)
            .snapshots(),
        builder: (context, snapshot) {
          final isInitialLoading =
              snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData;
          final list = _buildSuratList(
            List<dynamic>.from(snapshot.data?.docs ?? const []),
            isRusakCategory,
          );

          return Column(
            children: [
              Container(
                color: AppColors.surfaceWhite,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                child: Column(
                  children: [
                    InputDecorator(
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
                          items: kStokCategories
                              .map(
                                (cat) => DropdownMenuItem(
                              value: cat,
                              child: Text(cat),
                            ),
                          )
                              .toList(),
                          onChanged: (v) {
                            if (v != null && v != currentCategory) {
                              setState(() => _selectedCategory = v);
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: 'No. Surat Jalan',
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
                              suffixIcon: _query.isNotEmpty
                                  ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () => _searchCtrl.clear(),
                              )
                                  : null,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'Input Pemindahan',
                          child: SizedBox(
                            height: 40,
                            width: 42,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: EdgeInsets.zero,
                                foregroundColor: AppColors.headerSteel,
                                side: const BorderSide(
                                  color: AppColors.headerSteel,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => InputPemindahanPage(
                                      username: widget.username,
                                    ),
                                  ),
                                );
                              },
                              child: const Icon(Icons.add, size: 20),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                color: AppColors.headerSteel,
                padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'No. Surat Jalan Terbaru ($currentCategory)',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${StokLedgerService.formatRibuan(list.length)} No.',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: isInitialLoading
                    ? const Center(child: CircularProgressIndicator())
                    : list.isEmpty
                    ? const Center(
                  child: Text(
                    'Belum ada data pemindahan.',
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                )
                    : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: list.length,
                  separatorBuilder: (context, idx) =>
                  const Divider(
                    height: 1,
                    color: AppColors.borderSoft,
                  ),
                  itemBuilder: (context, idx) {
                    final item = list[idx] as Map<String, dynamic>;
                    final noSurat = item['no_surat'].toString();
                    final dt = item['tanggal'] as DateTime?;
                    final count =
                    StokLedgerService.parseAngka(item['count']);

                    return Container(
                      color: AppColors.surfaceWhite,
                      child: ListTile(
                        title: Text(
                          noSurat,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          _tglPendek(dt),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${StokLedgerService.formatRibuan(count)} item',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.chevron_right,
                              color: AppColors.textMuted,
                            ),
                          ],
                        ),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => RincianPemindahanPage(
                                kategori: currentCategory,
                                noSuratJalan: noSurat,
                                username: widget.username,
                                isAdmin: widget.isAdmin,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}