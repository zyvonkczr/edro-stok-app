import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../models/stok_categories.dart';

class ImportResult {
  final int importedCount;
  final int updatedCount;
  final int skippedCount;
  final List<String> errors;

  const ImportResult({
    required this.importedCount,
    required this.updatedCount,
    required this.skippedCount,
    required this.errors,
  });
}

class ItemCsvService {
  static String _escapeCsv(String value) {
    final needsQuotes =
        value.contains(',') || value.contains('"') || value.contains('\n');
    final escaped = value.replaceAll('"', '""');
    return needsQuotes ? '"$escaped"' : escaped;
  }

  static List<String> _parseCsvLine(String line) {
    final result = <String>[];
    final buffer = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (char == ',' && !inQuotes) {
        result.add(buffer.toString().trim());
        buffer.clear();
      } else {
        buffer.write(char);
      }
    }
    result.add(buffer.toString().trim());
    return result;
  }

  static Future<String> exportItemsToCsv({String kategoriFilter = 'SEMUA'}) async {
    final snap = await FirebaseFirestore.instance
        .collection('items')
        .orderBy('nama_barang')
        .get();

    final rows = <String>[
      'kategori,nama_barang,satuan,stok_akhir',
    ];

    for (final doc in snap.docs) {
      final d = doc.data();
      final kategori = (d['kategori'] ?? '').toString().trim();
      if (kategoriFilter != 'SEMUA' && kategori != kategoriFilter) {
        continue;
      }

      final nama = (d['nama_barang'] ?? '').toString().trim();
      final satuan = (d['satuan'] ?? 'pcs').toString().trim();
      final stok = d['stok_akhir'] ?? 0;

      rows.add(
        '${_escapeCsv(kategori)},${_escapeCsv(nama)},${_escapeCsv(satuan)},$stok',
      );
    }

    final dir = await getApplicationDocumentsDirectory();
    final safeFilter = kategoriFilter.replaceAll(' ', '_').toLowerCase();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final file = File('${dir.path}/items_${safeFilter}_$timestamp.csv');

    await file.writeAsString(rows.join('\n'), flush: true);
    return file.path;
  }

  static Future<ImportResult?> importItemsFromCsv() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );

    if (picked == null || picked.files.isEmpty) return null;
    final path = picked.files.single.path;
    if (path == null) return null;

    final content = await File(path).readAsString();
    final rawLines = content
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (rawLines.isEmpty) {
      return const ImportResult(
        importedCount: 0,
        updatedCount: 0,
        skippedCount: 0,
        errors: ['File CSV kosong.'],
      );
    }

    int startIndex = 0;
    final firstCols = _parseCsvLine(rawLines.first)
        .map((c) => c.toLowerCase())
        .toList();
    if (firstCols.contains('kategori') && firstCols.contains('nama_barang')) {
      startIndex = 1;
    }

    int imported = 0;
    int updated = 0;
    int skipped = 0;
    final errors = <String>[];
    final db = FirebaseFirestore.instance;

    for (int i = startIndex; i < rawLines.length; i++) {
      final lineNumber = i + 1;
      final cols = _parseCsvLine(rawLines[i]);

      if (cols.length < 2) {
        skipped++;
        errors.add('Baris $lineNumber: kolom kurang.');
        continue;
      }

      final kategori = cols[0].toUpperCase();
      final namaBarang = cols[1].trim();
      final satuan = cols.length >= 3 && cols[2].isNotEmpty ? cols[2] : 'pcs';
      final stok = cols.length >= 4 ? (int.tryParse(cols[3]) ?? 0) : 0;

      if (!kStokCategories.contains(kategori)) {
        skipped++;
        errors.add('Baris $lineNumber: kategori "$kategori" tidak valid.');
        continue;
      }

      if (namaBarang.isEmpty) {
        skipped++;
        errors.add('Baris $lineNumber: nama barang kosong.');
        continue;
      }

      final existingSnap = await db
          .collection('items')
          .where('kategori', isEqualTo: kategori)
          .where('nama_barang', isEqualTo: namaBarang)
          .limit(1)
          .get();

      if (existingSnap.docs.isEmpty) {
        await db.collection('items').add({
          'kategori': kategori,
          'nama_barang': namaBarang,
          'satuan': satuan,
          'stok_akhir': stok,
          'updated_at': FieldValue.serverTimestamp(),
        });
        imported++;
      } else {
        await existingSnap.docs.first.reference.update({
          'satuan': satuan,
          'stok_akhir': stok,
          'updated_at': FieldValue.serverTimestamp(),
        });
        updated++;
      }
    }

    return ImportResult(
      importedCount: imported,
      updatedCount: updated,
      skippedCount: skipped,
      errors: errors,
    );
  }
}