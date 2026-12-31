import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:cloudex/services/ai_document_export_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AiDocumentExportService', () {
    test('buildPdfBytes produces a valid PDF 1.4 document with EOF marker', () {
      final bytes = AiDocumentExportService.buildPdfBytes(
        title: 'Laporan Ujian',
        markdownContent: '# Ringkasan\n\n- Item satu\n- Item dua\n\n| Nama | Markah |\n| --- | --- |\n| Ali | 95 |',
      );
      final text = latin1.decode(bytes);
      expect(text.startsWith('%PDF-1.4'), isTrue);
      expect(text.contains('%%EOF'), isTrue);
      expect(text.contains('Laporan Ujian'), isTrue);
    });

    test('buildDocxBytes produces a valid OOXML zip archive with word/document.xml', () {
      final bytes = AiDocumentExportService.buildDocxBytes(
        title: 'Cadangan Projek',
        markdownContent: '## Objektif\nMembina sistem pintar.\n\n| Fasa | Tempoh |\n| --- | --- |\n| Fasa 1 | 2 minggu |',
      );
      final archive = ZipDecoder().decodeBytes(bytes);
      final names = archive.files.map((f) => f.name).toSet();
      expect(names.contains('[Content_Types].xml'), isTrue);
      expect(names.contains('word/document.xml'), isTrue);
      final docFile = archive.files.firstWhere((f) => f.name == 'word/document.xml');
      final xml = utf8.decode(docFile.content as List<int>);
      expect(xml.contains('Cadangan Projek'), isTrue);
      expect(xml.contains('<w:tbl>'), isTrue);
    });

    test('buildXlsxBytes produces a valid OOXML spreadsheet', () {
      final bytes = AiDocumentExportService.buildXlsxBytes(
        sheetName: 'Jualan',
        rows: const [
          ['Bulan', 'Jumlah'],
          ['Jan', '120'],
          ['Feb', '185'],
        ],
      );
      final archive = ZipDecoder().decodeBytes(bytes);
      final names = archive.files.map((f) => f.name).toSet();
      expect(names.contains('xl/workbook.xml'), isTrue);
      expect(names.contains('xl/worksheets/sheet1.xml'), isTrue);
    });

    test('tableRowsToCsv escapes commas and quotes properly', () {
      final csv = AiDocumentExportService.tableRowsToCsv(const [
        ['Nama', 'Catatan'],
        ['Imran', 'Hebat, "mantap"'],
      ]);
      expect(csv.trim(), 'Nama,Catatan\nImran,"Hebat, ""mantap"""');
    });
  });
}
