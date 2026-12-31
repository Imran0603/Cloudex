import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:cloudex/services/cloudex_ai_app_agent.dart';
import 'package:cloudex/services/local_document_text_extractor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('offline math calculator & unit converter are exact', () {
    expect(
      CloudexAiAppAgent.tryEvaluateOfflineMath('berapa 1450 * 37?'),
      contains('53650'),
    );
    expect(
      CloudexAiAppAgent.tryEvaluateOfflineMath('kira 15% daripada 240'),
      contains('36'),
    );
    expect(
      CloudexAiAppAgent.tryEvaluateOfflineUnitOrTime('tukar 10 km ke miles'),
      contains('6.21'),
    );
    expect(
      CloudexAiAppAgent.tryEvaluateOfflineUnitOrTime('tukar 100 c ke f'),
      contains('212'),
    );
  });

  test('extracts text from real .docx archive offline', () {
    const docXml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>Laporan Projek CloudeX</w:t></w:r></w:p>
    <w:p><w:r><w:t>Status: Siap 100% offline.</w:t></w:r></w:p>
  </w:body>
</w:document>
''';
    final archive = Archive()
      ..addFile(ArchiveFile(
        'word/document.xml',
        utf8.encode(docXml).length,
        utf8.encode(docXml),
      ));
    final docxBytes = Uint8List.fromList(ZipEncoder().encode(archive));
    final extracted =
        LocalDocumentTextExtractor.extractText(docxBytes, 'laporan.docx');
    expect(extracted, contains('Laporan Projek CloudeX'));
    expect(extracted, contains('Status: Siap 100% offline.'));
  });

  test('extracts text from FlateDecode text .pdf offline', () {
    const pdfStream =
        'BT /F1 12 Tf 72 720 Td (Halo CloudeX PDF) Tj T* [(Baca ) -150 (teks offline)] TJ ET';
    final compressed = zlib.encode(latin1.encode(pdfStream));
    final builder = BytesBuilder()
      ..add(latin1.encode('%PDF-1.4\n1 0 obj\n<< /Filter /FlateDecode /Length ${compressed.length} >>\nstream\n'))
      ..add(compressed)
      ..add(latin1.encode('\nendstream\nendobj\n%%EOF'));
    final extracted = LocalDocumentTextExtractor.extractText(
      builder.toBytes(),
      'nota.pdf',
    );
    expect(extracted, contains('Halo CloudeX PDF'));
    expect(extracted, contains('Baca'));
    expect(extracted, contains('teks offline'));
  });
}
