import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/stok_categories.dart';
import '../services/stok_ledger_service.dart';
import '../theme/app_theme.dart';
import 'rincian_kartu_stok_page.dart';

class KartuStokPage extends StatefulWidget {
  final String username;
  final bool isAdmin;
  final VoidCallback onLogout;

  const KartuStokPage({
    super.key,
    required this.username,
    required this.isAdmin,
    required this.onLogout,
  });

  @override
  State<KartuStokPage> createState() => _KartuStokPageState();
}

class _KartuStokPageState extends State<KartuStokPage> {
  static const String _pilihKategoriLabel = 'PILIH KATEGORI';

  String _selectedCategory = _pilihKategoriLabel;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  List<QueryDocumentSnapshot> _categoryDocs = [];
  bool _isLoadingCategory = false;
  DateTime? _lastBackPressedAt;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      final nextQuery = _searchCtrl.text.trim();
      if (nextQuery != _searchQuery) {
        setState(() => _searchQuery = nextQuery);
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  int _toInt(dynamic val) => StokLedgerService.parseAngka(val);

  String _fmt(dynamic val) => StokLedgerService.formatRibuan(val);

  Future<void> _fetchItemsByCategory(String kategori) async {
    if (kategori == _pilihKategoriLabel) {
      setState(() {
        _categoryDocs = [];
        _isLoadingCategory = false;
      });
      return;
    }

    setState(() {
      _isLoadingCategory = true;
      _categoryDocs = [];
    });

    try {
      final snap = await FirebaseFirestore.instance
          .collection('items')
          .where('kategori', isEqualTo: kategori)
          .get();

      if (!mounted) return;
      setState(() {
        _categoryDocs = snap.docs;
        _isLoadingCategory = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _categoryDocs = [];
        _isLoadingCategory = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memuat barang kategori $kategori: $e')),
      );
    }
  }

  void _handlePopInvoked(bool didPop) {
    if (didPop) return;

    final now = DateTime.now();
    if (_lastBackPressedAt == null ||
        now.difference(_lastBackPressedAt!) > const Duration(seconds: 2)) {
      _lastBackPressedAt = now;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('tekan sekali lagi untuk keluar'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final bool hasSelectedCategory = _selectedCategory != _pilihKategoriLabel;
    final bool hasSearchQuery = _searchQuery.isNotEmpty;
    final bool shouldShowList = hasSelectedCategory && hasSearchQuery;

    final matchedDocs = shouldShowList
        ? _categoryDocs.where((doc) {
      final d = doc.data() as Map<String, dynamic>? ?? {};
      final nama = (d['nama_barang'] ?? '').toString();
      return nama.toLowerCase().contains(_searchQuery.toLowerCase());
    }).toList()
        : <QueryDocumentSnapshot>[];

    matchedDocs.sort((a, b) {
      final na = ((a.data() as Map<String, dynamic>? ?? {})['nama_barang'] ?? '')
          .toString()
          .toLowerCase();
      final nb = ((b.data() as Map<String, dynamic>? ?? {})['nama_barang'] ?? '')
          .toString()
          .toLowerCase();
      return na.compareTo(nb);
    });

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => _handlePopInvoked(didPop),
      child: Scaffold(
        backgroundColor: AppColors.bgMinimal,
        appBar: AppBar(
          backgroundColor: AppColors.headerSteel,
          foregroundColor: Colors.white,
          title: const Text(
            'KARTU STOK',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          actions: [
            if (widget.isAdmin)
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Colors.white),
                tooltip: 'Menu',
                onSelected: (value) {
                  if (value == 'logout') {
                    widget.onLogout();
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem<String>(
                    value: 'logout',
                    child: Row(
                      children: [
                        Icon(
                          Icons.logout,
                          size: 20,
                          color: AppColors.textPrimary,
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Logout',
                          style: TextStyle(color: AppColors.textPrimary),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            else
              IconButton(
                tooltip: 'Logout',
                icon: const Icon(Icons.logout, color: Colors.white),
                onPressed: widget.onLogout,
              ),
          ],
        ),
        body: Column(
          children: [
            Container(
              color: AppColors.headerSteel,
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _selectedCategory,
                    isExpanded: true,
                    dropdownColor: AppColors.surfaceWhite,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: AppColors.surfaceWhite,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    items: [
                      const DropdownMenuItem<String>(
                        value: _pilihKategoriLabel,
                        child: Text(
                          _pilihKategoriLabel,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      ...kStokCategories.map(
                            (cat) => DropdownMenuItem<String>(
                          value: cat,
                          child: Text(
                            cat,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null && val != _selectedCategory) {
                        setState(() {
                          _selectedCategory = val;
                          _searchCtrl.clear();
                          _searchQuery = '';
                        });
                        _fetchItemsByCategory(val);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchCtrl,
                    enabled: hasSelectedCategory,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: hasSelectedCategory
                          ? 'Cari nama barang (misal: X216VG-G)...'
                          : 'Pilih kategori terlebih dahulu...',
                      hintStyle: const TextStyle(color: AppColors.textMuted),
                      filled: true,
                      fillColor: hasSelectedCategory
                          ? AppColors.surfaceWhite
                          : AppColors.bgMinimal,
                      isDense: true,
                      prefixIcon: const Icon(
                        Icons.search,
                        size: 20,
                        color: AppColors.textMuted,
                      ),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                        icon: const Icon(
                          Icons.clear,
                          size: 18,
                          color: AppColors.textMuted,
                        ),
                        onPressed: () => _searchCtrl.clear(),
                      )
                          : null,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_isLoadingCategory)
              const LinearProgressIndicator(
                minHeight: 3,
                color: AppColors.headerSteel,
              ),
            Expanded(
              child: !shouldShowList
                  ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    !hasSelectedCategory
                        ? 'Silakan pilih kategori terlebih dahulu, lalu cari nama barang.'
                        : 'Ketik nama barang pada kolom pencarian untuk menampilkan data.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                    ),
                  ),
                ),
              )
                  : matchedDocs.isEmpty
                  ? Center(
                child: Text(
                  'Tidak ada barang "$_searchQuery" pada kategori $_selectedCategory.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textMuted),
                ),
              )
                  : ListView.separated(
                itemCount: matchedDocs.length,
                separatorBuilder: (_, _) => const Divider(
                  height: 1,
                  color: AppColors.borderSoft,
                ),
                itemBuilder: (context, index) {
                  final doc = matchedDocs[index];
                  final d = doc.data() as Map<String, dynamic>? ?? {};
                  final namaBarang =
                  (d['nama_barang'] ?? '-').toString();
                  final kategori =
                  (d['kategori'] ?? _selectedCategory).toString();
                  final satuan = (d['satuan'] ?? 'pcs').toString();
                  final stokAkhir = _toInt(d['stok_akhir']);

                  return Container(
                    color: AppColors.surfaceWhite,
                    child: ListTile(
                      title: Text(
                        namaBarang,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '$kategori • Satuan: $satuan',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Stok: ${_fmt(stokAkhir)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppColors.textPrimary,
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
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => RincianKartuStokPage(
                              itemId: doc.id,
                              namaBarang: namaBarang,
                              kategori: kategori,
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
        ),
      ),
    );
  }
}