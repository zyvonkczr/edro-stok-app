import 'dart:io';
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';

class KartuStokExportRow {
  final String tanggal;
  final String noCkr;
  final int masuk;
  final int keluar;
  final int saldo;
  final String keterangan;

  const KartuStokExportRow({
    required this.tanggal,
    required this.noCkr,
    required this.masuk,
    required this.keluar,
    required this.saldo,
    required this.keterangan,
  });
}

class KartuStokExcelService {
  static Future<String> exportRincianToExcel({
    required String namaBarang,
    required String kategori,
    required String periodeText,
    required List<KartuStokExportRow> rows,
  }) async {
    final excel = Excel.createExcel();
    final sheetName = 'Kartu Stok';
    excel.rename('Sheet1', sheetName);
    final sheet = excel[sheetName];

    // Header informasi dokumen siap cetak
    sheet.cell(CellIndex.indexByString('A1')).value =
        TextCellValue('RINCIAN KARTU STOK');
    sheet.cell(CellIndex.indexByString('A2')).value =
        TextCellValue('Nama Barang : $namaBarang');
    sheet.cell(CellIndex.indexByString('A3')).value =
        TextCellValue('Kategori    : $kategori');
    sheet.cell(CellIndex.indexByString('A4')).value =
        TextCellValue('Periode     : $periodeText');

    const headerRow = 6; // baris ke-6 (1-based) -> index 5
    final headers = [
      'Tanggal',
      'No CKR',
      'Masuk',
      'Keluar',
      'Saldo',
      'Keterangan',
    ];

    for (var col = 0; col < headers.length; col++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: headerRow - 1))
          .value = TextCellValue(headers[col]);
    }

    int totalMasuk = 0;
    int totalKeluar = 0;
    int saldoAkhir = rows.isNotEmpty ? rows.last.saldo : 0;

    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final rowIdx = headerRow + i; // 0-based

      totalMasuk += r.masuk;
      totalKeluar += r.keluar;
      saldoAkhir = r.saldo;

      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIdx))
          .value = TextCellValue(r.tanggal);
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIdx))
          .value = TextCellValue(r.noCkr);
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: rowIdx))
          .value = IntCellValue(r.masuk);
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: rowIdx))
          .value = IntCellValue(r.keluar);
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIdx))
          .value = IntCellValue(r.saldo);
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: rowIdx))
          .value = TextCellValue(r.keterangan);
    }

    // Baris total di bawah tabel
    final totalRowIdx = headerRow + rows.length;
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: totalRowIdx))
        .value = TextCellValue('TOTAL');
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: totalRowIdx))
        .value = IntCellValue(totalMasuk);
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: totalRowIdx))
        .value = IntCellValue(totalKeluar);
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: totalRowIdx))
        .value = IntCellValue(saldoAkhir);

    // Atur lebar kolom agar tidak terpotong saat di-print
    sheet.setColumnWidth(0, 14);
    sheet.setColumnWidth(1, 18);
    sheet.setColumnWidth(2, 12);
    sheet.setColumnWidth(3, 12);
    sheet.setColumnWidth(4, 14);
    sheet.setColumnWidth(5, 32);

    final bytes = excel.encode();
    if (bytes == null) {
      throw Exception('Gagal meng-encode file Excel.');
    }

    final dir = await getApplicationDocumentsDirectory();
    final safeName = namaBarang
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final filePath = '${dir.path}/KartuStok_${safeName}_$timestamp.xlsx';

    final file = File(filePath);
    await file.writeAsBytes(bytes, flush: true);
    return filePath;
  }
}