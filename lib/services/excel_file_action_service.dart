import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

class ExcelFileActionService {
  static Future<void> bukaFile(BuildContext context, String filePath) async {
    final result = await OpenFilex.open(filePath);
    if (result.type != ResultType.done && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Tidak dapat membuka file langsung: ${result.message}'),
        ),
      );
    }
  }

  static Future<void> bagikanFile(String filePath, {String? subject}) async {
    await Share.shareXFiles(
      [XFile(filePath)],
      subject: subject ?? 'Laporan Excel Kartu Stok',
    );
  }

  static void tampilkanNotifikasiSimpan(
      BuildContext context, {
        required String filePath,
        required String judulPesan,
      }) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$judulPesan\n$filePath'),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: 'BUKA',
          onPressed: () => bukaFile(context, filePath),
        ),
      ),
    );
  }
}