import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'login_page.dart';
import 'kartu_stok_page.dart';
import 'pemindahan_barang_page.dart';
import 'laporan_page.dart';

class MainShellPage extends StatefulWidget {
  final String username;
  final String role;

  const MainShellPage({
    super.key,
    required this.username,
    required this.role,
  });

  @override
  State<MainShellPage> createState() => _MainShellPageState();
}

class _MainShellPageState extends State<MainShellPage> {
  final GlobalKey<LaporanPageState> _laporanKey = GlobalKey<LaporanPageState>();
  int _currentIndex = 0;
  DateTime? _lastBackPressedAt;

  bool get _isAdmin => widget.role.trim().toLowerCase() == 'admin';

  void _logout() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const LoginPage()),
    );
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
    final pages = <Widget>[
      KartuStokPage(
        username: widget.username,
        isAdmin: _isAdmin,
        onLogout: _logout,
      ),
      if (_isAdmin)
        PemindahanBarangPage(
          username: widget.username,
          isAdmin: _isAdmin,
        ),
      if (_isAdmin)
        LaporanPage(
          key: _laporanKey,
          username: widget.username,
          isAdmin: _isAdmin,
          onLogout: _logout,
        ),
    ];

    final titles = <String>[
      'Kartu Stok',
      if (_isAdmin) 'Pemindahan Barang',
      if (_isAdmin) 'Laporan',
    ];

    final destinations = <NavigationDestination>[
      const NavigationDestination(
        icon: Icon(Icons.list_alt_outlined),
        selectedIcon: Icon(Icons.list_alt),
        label: 'Kartu Stok',
      ),
      if (_isAdmin)
        const NavigationDestination(
          icon: Icon(Icons.swap_horiz_outlined),
          selectedIcon: Icon(Icons.swap_horiz),
          label: 'Pemindahan',
        ),
      if (_isAdmin)
        const NavigationDestination(
          icon: Icon(Icons.assessment_outlined),
          selectedIcon: Icon(Icons.assessment),
          label: 'Laporan',
        ),
    ];

    final safeIndex = _currentIndex < pages.length ? _currentIndex : 0;
    final isKartuStokTab = safeIndex == 0;
    final isLaporanTab = _isAdmin && titles[safeIndex] == 'Laporan';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => _handlePopInvoked(didPop),
      child: Scaffold(
        appBar: isKartuStokTab
            ? null
            : AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titles[safeIndex]),
              Text(
                '${widget.username} • ${widget.role}',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            if (isLaporanTab)
              PopupMenuButton<String>(
                tooltip: 'Menu Laporan',
                icon: const Icon(Icons.menu),
                onSelected: (value) {
                  if (value == 'import') {
                    _laporanKey.currentState?.triggerImportCsv();
                  } else if (value == 'export') {
                    _laporanKey.currentState?.triggerExportCsv();
                  } else if (value == 'export_per_item') {
                    _laporanKey.currentState?.triggerExportPerItemExcel();
                  } else if (value == 'logout') {
                    _logout();
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem<String>(
                    value: 'import',
                    child: Row(
                      children: [
                        Icon(Icons.download_outlined, size: 20),
                        SizedBox(width: 10),
                        Text('Import'),
                      ],
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'export',
                    child: Row(
                      children: [
                        Icon(Icons.upload_file_outlined, size: 20),
                        SizedBox(width: 10),
                        Text('Export'),
                      ],
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'export_per_item',
                    child: Row(
                      children: [
                        Icon(Icons.table_chart_outlined, size: 20),
                        SizedBox(width: 10),
                        Text('Export Per Item'),
                      ],
                    ),
                  ),
                  PopupMenuDivider(),
                  PopupMenuItem<String>(
                    value: 'logout',
                    child: Row(
                      children: [
                        Icon(Icons.logout, size: 20),
                        SizedBox(width: 10),
                        Text('Logout'),
                      ],
                    ),
                  ),
                ],
              )
            else
              IconButton(
                tooltip: 'Keluar',
                icon: const Icon(Icons.logout),
                onPressed: _logout,
              ),
          ],
        ),
        body: pages[safeIndex],
        bottomNavigationBar: destinations.length > 1
            ? NavigationBar(
          selectedIndex: safeIndex,
          onDestinationSelected: (index) {
            setState(() => _currentIndex = index);
          },
          destinations: destinations,
        )
            : null,
      ),
    );
  }
}