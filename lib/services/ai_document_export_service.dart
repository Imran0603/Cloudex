import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Represents an embedded visual (chart, flowchart, or template snapshot)
/// that can be inserted directly into exported PDF or Word (.docx) documents.
class AiExportEmbeddedImage {
  final String caption;
  final Uint8List pngBytes;
  final int widthPx;
  final int heightPx;

  const AiExportEmbeddedImage({
    required this.caption,
    required this.pngBytes,
    required this.widthPx,
    required this.heightPx,
  });
}

/// Result of exporting a file from CloudeX AI Chat.
class AiExportedFile {
  final String fileName;
  final String filePath;
  final String mimeType;
  final int sizeBytes;

  const AiExportedFile({
    required this.fileName,
    required this.filePath,
    required this.mimeType,
    required this.sizeBytes,
  });
}

/// Universal offline + online file generation & export engine for CloudeX AI.
///
/// Works identically for API-key AI, Cloud AI, and Local On-Device AI.
/// Supports:
/// - `.pdf` (pure-Dart valid PDF 1.4 with headings, tables, and embedded PNG/JPEG charts & flowcharts)
/// - `.docx` (valid OOXML Word document with styled headings, tables, and embedded PNG visuals)
/// - `.xlsx` (valid OOXML Excel workbook from Markdown tables or JSON arrays)
/// - `.csv`, `.json`, `.md`, `.txt`, `.html`, `.xml`, `.yaml`, `.svg`, and any code file
class AiDocumentExportService {
  AiDocumentExportService._();
  static final AiDocumentExportService instance = AiDocumentExportService._();

  /// Sanitizes a filename stem so it is safe across Android, iOS, and desktop.
  static String sanitizeFileName(String raw, {String fallback = 'cloudex_ai'}) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return fallback;
    return cleaned.length > 64 ? cleaned.substring(0, 64) : cleaned;
  }

  /// Writes raw bytes into a persistent Downloads/exports folder and returns metadata.
  Future<AiExportedFile> saveBytes({
    required String fileName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) async {
    final safeName = sanitizeFileName(fileName);
    Directory targetDir;
    try {
      if (Platform.isAndroid) {
        final dl = Directory('/storage/emulated/0/Download/CloudeX_AI');
        if (!await dl.exists()) {
          await dl.create(recursive: true);
        }
        targetDir = dl;
      } else {
        final docs = await getApplicationDocumentsDirectory();
        targetDir = Directory('${docs.path}/CloudeX_AI');
        if (!await targetDir.exists()) {
          await targetDir.create(recursive: true);
        }
      }
    } catch (_) {
      final docs = await getApplicationDocumentsDirectory();
      targetDir = Directory('${docs.path}/CloudeX_AI');
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }
    }

    final file = File('${targetDir.path}/$safeName');
    await file.writeAsBytes(bytes, flush: true);
    return AiExportedFile(
      fileName: safeName,
      filePath: file.path,
      mimeType: mimeType,
      sizeBytes: bytes.length,
    );
  }

  /// Saves text content as any extension (`.json`, `.md`, `.txt`, `.csv`, `.html`, `.dart`, `.py`, etc.).
  Future<AiExportedFile> exportTextFile({
    required String fileName,
    required String content,
    String? mimeType,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    return saveBytes(
      fileName: fileName,
      bytes: bytes,
      mimeType: mimeType ?? guessMimeType(fileName),
    );
  }

  /// Opens the native Android/iOS share & save sheet for an exported file.
  Future<void> shareExportedFile(AiExportedFile exported) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(exported.filePath, mimeType: exported.mimeType)],
        text: exported.fileName,
      ),
    );
  }

  static String guessMimeType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.docx')) {
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    }
    if (lower.endsWith('.xlsx')) {
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    }
    if (lower.endsWith('.csv')) return 'text/csv';
    if (lower.endsWith('.json')) return 'application/json';
    if (lower.endsWith('.html') || lower.endsWith('.htm')) return 'text/html';
    if (lower.endsWith('.md')) return 'text/markdown';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.svg')) return 'image/svg+xml';
    if (lower.endsWith('.xml')) return 'application/xml';
    return 'text/plain';
  }

  /// Exports Markdown text + optional tables + optional embedded PNG visuals into a real `.docx` Word file.
  Future<AiExportedFile> exportToWordDocx({
    required String title,
    required String markdownContent,
    List<AiExportEmbeddedImage> images = const [],
  }) async {
    final bytes = buildDocxBytes(
      title: title,
      markdownContent: markdownContent,
      images: images,
    );
    final stem = sanitizeFileName(title, fallback: 'cloudex_document');
    final name = stem.toLowerCase().endsWith('.docx') ? stem : '$stem.docx';
    return saveBytes(
      fileName: name,
      bytes: bytes,
      mimeType:
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    );
  }

  /// Exports Markdown text + optional tables + optional embedded PNG visuals into a valid `.pdf` file.
  Future<AiExportedFile> exportToPdf({
    required String title,
    required String markdownContent,
    List<AiExportEmbeddedImage> images = const [],
  }) async {
    final bytes = buildPdfBytes(
      title: title,
      markdownContent: markdownContent,
      images: images,
    );
    final stem = sanitizeFileName(title, fallback: 'cloudex_document');
    final name = stem.toLowerCase().endsWith('.pdf') ? stem : '$stem.pdf';
    return saveBytes(
      fileName: name,
      bytes: bytes,
      mimeType: 'application/pdf',
    );
  }

  /// Exports tabular rows into a valid `.xlsx` Excel workbook.
  Future<AiExportedFile> exportTableToXlsx({
    required String title,
    required List<List<String>> rows,
  }) async {
    final bytes = buildXlsxBytes(sheetName: title, rows: rows);
    final stem = sanitizeFileName(title, fallback: 'cloudex_table');
    final name = stem.toLowerCase().endsWith('.xlsx') ? stem : '$stem.xlsx';
    return saveBytes(
      fileName: name,
      bytes: bytes,
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  }

  /// Converts table rows to RFC 4180 CSV string.
  static String tableRowsToCsv(List<List<String>> rows) {
    final buf = StringBuffer();
    for (final row in rows) {
      buf.writeln(row.map((cell) {
        final escaped = cell.replaceAll('"', '""');
        if (escaped.contains(',') ||
            escaped.contains('"') ||
            escaped.contains('\n')) {
          return '"$escaped"';
        }
        return escaped;
      }).join(','));
    }
    return buf.toString();
  }

  // ---------------------------------------------------------------------------
  // Pure-Dart OOXML .docx Generator (with Headings, Tables, and Embedded PNGs)
  // ---------------------------------------------------------------------------

  static Uint8List buildDocxBytes({
    required String title,
    required String markdownContent,
    List<AiExportEmbeddedImage> images = const [],
  }) {
    final archive = Archive();

    void addUtf8(String path, String content) {
      final data = utf8.encode(content);
      archive.addFile(ArchiveFile(path, data.length, data));
    }

    addUtf8(
      '[Content_Types].xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="png" ContentType="image/png"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>''',
    );

    addUtf8(
      '_rels/.rels',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''',
    );

    final relsBuf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln(
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">')
      ..writeln(
          '  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>');

    for (int i = 0; i < images.length; i++) {
      final rId = 'rIdImg${i + 1}';
      final mediaName = 'image${i + 1}.png';
      relsBuf.writeln(
          '  <Relationship Id="$rId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/$mediaName"/>');
      archive.addFile(ArchiveFile(
        'word/media/$mediaName',
        images[i].pngBytes.length,
        images[i].pngBytes,
      ));
    }
    relsBuf.writeln('</Relationships>');
    addUtf8('word/_rels/document.xml.rels', relsBuf.toString());

    addUtf8(
      'word/styles.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
    <w:name w:val="Normal"/>
    <w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:sz w:val="22"/></w:rPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading1">
    <w:name w:val="heading 1"/>
    <w:pPr><w:spacing w:before="240" w:after="120"/></w:pPr>
    <w:rPr><w:b/><w:color w:val="111827"/><w:sz w:val="34"/></w:rPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading2">
    <w:name w:val="heading 2"/>
    <w:pPr><w:spacing w:before="180" w:after="80"/></w:pPr>
    <w:rPr><w:b/><w:color w:val="1F2937"/><w:sz w:val="28"/></w:rPr>
  </w:style>
</w:styles>''',
    );

    final bodyBuf = StringBuffer();
    if (title.trim().isNotEmpty) {
      bodyBuf.writeln(_docxParagraph(title.trim(), styleId: 'Heading1'));
    }

    // Strip custom fenced JSON visual blocks (they are embedded as real PNGs below)
    final cleanedMd = _stripVisualJsonBlocks(markdownContent);
    final lines = cleanedMd.replaceAll('\r\n', '\n').split('\n');
    int idx = 0;
    while (idx < lines.length) {
      final line = lines[idx].trimRight();
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        idx++;
        continue;
      }

      // Markdown table block -> real Word table (<w:tbl>)
      if (trimmed.startsWith('|') &&
          trimmed.endsWith('|') &&
          idx + 1 < lines.length &&
          RegExp(r'^\|[\s:|-]+\|$').hasMatch(lines[idx + 1].trim())) {
        final tableRows = <List<String>>[];
        tableRows.add(_splitPipeRow(trimmed));
        idx += 2; // skip header + separator
        while (idx < lines.length) {
          final rLine = lines[idx].trim();
          if (!rLine.startsWith('|') || !rLine.endsWith('|')) break;
          tableRows.add(_splitPipeRow(rLine));
          idx++;
        }
        bodyBuf.writeln(_docxTable(tableRows));
        continue;
      }

      // Headings
      final hMatch = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(trimmed);
      if (hMatch != null) {
        final level = hMatch.group(1)!.length;
        bodyBuf.writeln(_docxParagraph(
          _stripInlineMd(hMatch.group(2)!),
          styleId: level == 1 ? 'Heading1' : 'Heading2',
        ));
        idx++;
        continue;
      }

      // Bullet / numbered list
      if (RegExp(r'^[-*•]\s+').hasMatch(trimmed)) {
        final item = trimmed.replaceFirst(RegExp(r'^[-*•]\s+'), '');
        bodyBuf.writeln(_docxParagraph('• ${_stripInlineMd(item)}'));
        idx++;
        continue;
      }

      bodyBuf.writeln(_docxParagraph(_stripInlineMd(trimmed)));
      idx++;
    }

    // Embed PNG visuals (charts / flowcharts / templates)
    for (int i = 0; i < images.length; i++) {
      final img = images[i];
      final rId = 'rIdImg${i + 1}';
      // Fit within 5.8 inches width (1 inch = 914400 EMU)
      const maxCx = 5303520;
      final ratio =
          img.widthPx > 0 ? (img.heightPx / img.widthPx).clamp(0.25, 2.0) : 0.6;
      final cx = maxCx;
      final cy = (cx * ratio).round();
      if (img.caption.trim().isNotEmpty) {
        bodyBuf.writeln(
            _docxParagraph(img.caption.trim(), styleId: 'Heading2'));
      }
      bodyBuf.writeln(_docxImageParagraph(
        rId: rId,
        docPrId: i + 10,
        name: 'Visual ${i + 1}',
        cx: cx,
        cy: cy,
      ));
    }

    final docXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
            xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
            xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"
            xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"
            xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">
  <w:body>
$bodyBuf
    <w:sectPr>
      <w:pgSz w:w="11906" w:h="16838"/>
      <w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134"/>
    </w:sectPr>
  </w:body>
</w:document>''';

    addUtf8('word/document.xml', docXml);
    final zipped = ZipEncoder().encode(archive);
    return Uint8List.fromList(zipped);
  }

  static String _docxParagraph(String text, {String? styleId}) {
    final pPr = styleId != null
        ? '<w:pPr><w:pStyle w:val="$styleId"/></w:pPr>'
        : '<w:pPr><w:spacing w:after="100"/></w:pPr>';
    return '<w:p>$pPr<w:r><w:t xml:space="preserve">${_xmlEscape(text)}</w:t></w:r></w:p>';
  }

  static String _docxTable(List<List<String>> rows) {
    if (rows.isEmpty) return '';
    final colCount =
        rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
    final buf = StringBuffer()
      ..writeln('<w:tbl>')
      ..writeln('''<w:tblPr>
        <w:tblW w:w="9600" w:type="dxa"/>
        <w:tblBorders>
          <w:top w:val="single" w:sz="4" w:space="0" w:color="D1D5DB"/>
          <w:left w:val="single" w:sz="4" w:space="0" w:color="D1D5DB"/>
          <w:bottom w:val="single" w:sz="4" w:space="0" w:color="D1D5DB"/>
          <w:right w:val="single" w:sz="4" w:space="0" w:color="D1D5DB"/>
          <w:insideH w:val="single" w:sz="4" w:space="0" w:color="E5E7EB"/>
          <w:insideV w:val="single" w:sz="4" w:space="0" w:color="E5E7EB"/>
        </w:tblBorders>
      </w:tblPr>''');
    for (int r = 0; r < rows.length; r++) {
      buf.writeln('<w:tr>');
      for (int c = 0; c < colCount; c++) {
        final cell = c < rows[r].length ? _stripInlineMd(rows[r][c]) : '';
        final shd = r == 0
            ? '<w:tcPr><w:shd w:val="clear" w:color="auto" w:fill="F3F4F6"/></w:tcPr>'
            : '';
        final bold = r == 0 ? '<w:rPr><w:b/></w:rPr>' : '';
        buf.writeln(
            '<w:tc>$shd<w:p><w:r>$bold<w:t xml:space="preserve">${_xmlEscape(cell)}</w:t></w:r></w:p></w:tc>');
      }
      buf.writeln('</w:tr>');
    }
    buf.writeln('</w:tbl><w:p/>');
    return buf.toString();
  }

  static String _docxImageParagraph({
    required String rId,
    required int docPrId,
    required String name,
    required int cx,
    required int cy,
  }) {
    return '''<w:p>
  <w:r>
    <w:drawing>
      <wp:inline distT="0" distB="0" distL="0" distR="0">
        <wp:extent cx="$cx" cy="$cy"/>
        <wp:docPr id="$docPrId" name="${_xmlEscape(name)}"/>
        <a:graphic>
          <a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">
            <pic:pic>
              <pic:nvPicPr>
                <pic:cNvPr id="$docPrId" name="${_xmlEscape(name)}"/>
                <pic:cNvPicPr/>
              </pic:nvPicPr>
              <pic:blipFill>
                <a:blip r:embed="$rId"/>
                <a:stretch><a:fillRect/></a:stretch>
              </pic:blipFill>
              <pic:spPr>
                <a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>
                <a:prstGeom prst="rect"><a:avLst/></a:prstGeom>
              </pic:spPr>
            </pic:pic>
          </a:graphicData>
        </a:graphic>
      </wp:inline>
    </w:drawing>
  </w:r>
</w:p>''';
  }

  // ---------------------------------------------------------------------------
  // Pure-Dart OOXML .xlsx Generator
  // ---------------------------------------------------------------------------

  static Uint8List buildXlsxBytes({
    required String sheetName,
    required List<List<String>> rows,
  }) {
    final archive = Archive();
    void addUtf8(String path, String content) {
      final data = utf8.encode(content);
      archive.addFile(ArchiveFile(path, data.length, data));
    }

    final safeSheet = sanitizeFileName(sheetName, fallback: 'Sheet1')
        .replaceAll(RegExp(r'[\[\]:*?/\\]'), '');
    final tabName = safeSheet.length > 28 ? safeSheet.substring(0, 28) : safeSheet;

    addUtf8(
      '[Content_Types].xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
</Types>''',
    );

    addUtf8(
      '_rels/.rels',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''',
    );

    addUtf8(
      'xl/workbook.xml',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="${_xmlEscape(tabName.isEmpty ? 'Sheet1' : tabName)}" sheetId="1" r:id="rId1"/>
  </sheets>
</workbook>''',
    );

    addUtf8(
      'xl/_rels/workbook.xml.rels',
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
</Relationships>''',
    );

    final sheetBuf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln(
          '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
      ..writeln('<sheetData>');

    for (int r = 0; r < rows.length; r++) {
      sheetBuf.writeln('<row r="${r + 1}">');
      for (int c = 0; c < rows[r].length; c++) {
        final colRef = _excelColName(c);
        final val = _stripInlineMd(rows[r][c]);
        final numVal = double.tryParse(val.trim());
        if (numVal != null && r > 0) {
          sheetBuf.writeln('<c r="$colRef${r + 1}"><v>$numVal</v></c>');
        } else {
          sheetBuf.writeln(
              '<c r="$colRef${r + 1}" t="inlineStr"><is><t>${_xmlEscape(val)}</t></is></c>');
        }
      }
      sheetBuf.writeln('</row>');
    }
    sheetBuf.writeln('</sheetData></worksheet>');
    addUtf8('xl/worksheets/sheet1.xml', sheetBuf.toString());

    final zipped = ZipEncoder().encode(archive);
    return Uint8List.fromList(zipped);
  }

  static String _excelColName(int index) {
    int n = index + 1;
    final sb = StringBuffer();
    while (n > 0) {
      final rem = (n - 1) % 26;
      sb.writeCharCode(65 + rem);
      n = (n - 1) ~/ 26;
    }
    return sb.toString().split('').reversed.join();
  }

  // ---------------------------------------------------------------------------
  // Pure-Dart PDF 1.4 Generator (Multi-page, Tables + Embedded PNG XObjects)
  // ---------------------------------------------------------------------------

  static Uint8List buildPdfBytes({
    required String title,
    required String markdownContent,
    List<AiExportEmbeddedImage> images = const [],
  }) {
    // A4 page: 595 x 842 pt
    const double pageW = 595;
    const double pageH = 842;
    const double margin = 46;
    const double usableW = pageW - margin * 2;

    final cleanedMd = _stripVisualJsonBlocks(markdownContent);
    final rawLines = <String>[];
    if (title.trim().isNotEmpty) {
      rawLines.add('# ${title.trim()}');
      rawLines.add('');
    }
    rawLines.addAll(cleanedMd.replaceAll('\r\n', '\n').split('\n'));

    // Build page command streams
    final pageStreams = <StringBuffer>[StringBuffer()];
    final pageImages = <List<int>>[<int>[]];
    double y = pageH - margin;

    void newPage() {
      pageStreams.add(StringBuffer());
      pageImages.add(<int>[]);
      y = pageH - margin;
    }

    void writeLine(String text,
        {double fontSize = 10.5, bool bold = false, double indent = 0}) {
      final lineH = fontSize * 1.42;
      if (y - lineH < margin) newPage();
      final fontKey = bold ? '/F2' : '/F1';
      final safe = _pdfEscape(_asciiFold(text));
      pageStreams.last.writeln(
        'BT $fontKey ${fontSize.toStringAsFixed(1)} Tf '
        '${(margin + indent).toStringAsFixed(1)} ${y.toStringAsFixed(1)} Td '
        '($safe) Tj ET',
      );
      y -= lineH;
    }

    for (int i = 0; i < rawLines.length; i++) {
      final trimmed = rawLines[i].trim();
      if (trimmed.isEmpty) {
        y -= 6;
        continue;
      }

      // Markdown table -> draw bordered grid cells
      if (trimmed.startsWith('|') &&
          trimmed.endsWith('|') &&
          i + 1 < rawLines.length &&
          RegExp(r'^\|[\s:|-]+\|$').hasMatch(rawLines[i + 1].trim())) {
        final rows = <List<String>>[_splitPipeRow(trimmed)];
        i += 2;
        while (i < rawLines.length) {
          final r = rawLines[i].trim();
          if (!r.startsWith('|') || !r.endsWith('|')) {
            i--;
            break;
          }
          rows.add(_splitPipeRow(r));
          i++;
        }
        final cols = rows.fold<int>(1, (m, r) => r.length > m ? r.length : m);
        final colW = usableW / cols;
        const rowH = 20.0;
        for (int rIdx = 0; rIdx < rows.length; rIdx++) {
          if (y - rowH < margin) newPage();
          final topY = y;
          final botY = y - rowH;
          if (rIdx == 0) {
            pageStreams.last.writeln(
              '0.95 0.96 0.97 rg ${margin.toStringAsFixed(1)} ${botY.toStringAsFixed(1)} '
              '${usableW.toStringAsFixed(1)} ${rowH.toStringAsFixed(1)} re f 0 0 0 rg',
            );
          }
          pageStreams.last.writeln(
            '0.80 0.82 0.85 RG 0.5 w ${margin.toStringAsFixed(1)} ${botY.toStringAsFixed(1)} '
            '${usableW.toStringAsFixed(1)} ${rowH.toStringAsFixed(1)} re S',
          );
          for (int cIdx = 0; cIdx < cols; cIdx++) {
            final cellX = margin + cIdx * colW;
            if (cIdx > 0) {
              pageStreams.last.writeln(
                '${cellX.toStringAsFixed(1)} ${botY.toStringAsFixed(1)} m '
                '${cellX.toStringAsFixed(1)} ${topY.toStringAsFixed(1)} l S',
              );
            }
            final rawCell = cIdx < rows[rIdx].length
                ? _stripInlineMd(rows[rIdx][cIdx])
                : '';
            final maxChars = (colW / 5.4).floor().clamp(6, 40);
            final clipped = rawCell.length > maxChars
                ? '${rawCell.substring(0, maxChars - 1)}...'
                : rawCell;
            final fontKey = rIdx == 0 ? '/F2' : '/F1';
            pageStreams.last.writeln(
              'BT $fontKey 9.0 Tf ${(cellX + 4).toStringAsFixed(1)} '
              '${(botY + 6).toStringAsFixed(1)} Td (${_pdfEscape(_asciiFold(clipped))}) Tj ET',
            );
          }
          y -= rowH;
        }
        y -= 8;
        continue;
      }

      // Headings
      final hMatch = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(trimmed);
      if (hMatch != null) {
        final lvl = hMatch.group(1)!.length;
        final sz = lvl == 1 ? 16.0 : (lvl == 2 ? 13.0 : 11.5);
        y -= 4;
        for (final wrapped in _wrapText(_stripInlineMd(hMatch.group(2)!), 68)) {
          writeLine(wrapped, fontSize: sz, bold: true);
        }
        y -= 3;
        continue;
      }

      // Normal / bullet lines
      final isBullet = RegExp(r'^[-*•]\s+').hasMatch(trimmed);
      final cleanText = isBullet
          ? '- ${_stripInlineMd(trimmed.replaceFirst(RegExp(r'^[-*•]\s+'), ''))}'
          : _stripInlineMd(trimmed);
      for (final wrapped in _wrapText(cleanText, isBullet ? 78 : 84)) {
        writeLine(wrapped, indent: isBullet ? 10 : 0);
      }
    }

    // Decode PNGs into raw RGB + FlateDecode XObjects for PDF embedding
    final decodedImages = <_PdfRgbImage>[];
    for (int i = 0; i < images.length; i++) {
      final decoded = _decodePngToRgb(images[i].pngBytes);
      if (decoded == null) continue;
      final imgIdx = decodedImages.length;
      decodedImages.add(decoded);

      final aspect = decoded.width > 0
          ? (decoded.height / decoded.width).clamp(0.25, 1.8)
          : 0.6;
      final drawW = usableW;
      final drawH = (drawW * aspect).clamp(90.0, 380.0);

      if (y - drawH - 28 < margin) newPage();
      if (images[i].caption.trim().isNotEmpty) {
        writeLine(images[i].caption.trim(), fontSize: 11.5, bold: true);
      }
      final imgBottomY = y - drawH;
      pageStreams.last.writeln(
        'q ${drawW.toStringAsFixed(1)} 0 0 ${drawH.toStringAsFixed(1)} '
        '${margin.toStringAsFixed(1)} ${imgBottomY.toStringAsFixed(1)} cm '
        '/Im${imgIdx + 1} Do Q',
      );
      pageImages.last.add(imgIdx);
      y = imgBottomY - 14;
    }

    // Assemble PDF objects
    final objects = <Uint8List>[];
    int addObj(Uint8List body) {
      objects.add(body);
      return objects.length; // 1-based PDF object number
    }

    // Reserve IDs: 1 = Catalog, 2 = Pages, 3 = Helvetica, 4 = Helvetica-Bold
    addObj(Uint8List(0)); // placeholder 1
    addObj(Uint8List(0)); // placeholder 2
    addObj(Uint8List.fromList(utf8.encode(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>')));
    addObj(Uint8List.fromList(utf8.encode(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>')));

    // Add Image XObjects
    final imgObjIds = <int>[];
    for (final img in decodedImages) {
      final compressed = ZLibEncoder().encode(img.rgbBytes);
      final header = utf8.encode(
        '<< /Type /XObject /Subtype /Image /Width ${img.width} /Height ${img.height} '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode '
        '/Length ${compressed.length} >>\nstream\n',
      );
      final footer = utf8.encode('\nendstream');
      final full = BytesBuilder()
        ..add(header)
        ..add(compressed)
        ..add(footer);
      imgObjIds.add(addObj(full.toBytes()));
    }

    // Add Pages + Content Streams
    final pageObjIds = <int>[];
    for (int p = 0; p < pageStreams.length; p++) {
      final streamBytes = utf8.encode(pageStreams[p].toString());
      final contentHeader =
          utf8.encode('<< /Length ${streamBytes.length} >>\nstream\n');
      final contentFooter = utf8.encode('\nendstream');
      final contentFull = BytesBuilder()
        ..add(contentHeader)
        ..add(streamBytes)
        ..add(contentFooter);
      final contentId = addObj(contentFull.toBytes());

      final xObjEntries = pageImages[p]
          .map((idx) => '/Im${idx + 1} ${imgObjIds[idx]} 0 R')
          .join(' ');
      final xObjDict =
          xObjEntries.isNotEmpty ? '/XObject << $xObjEntries >>' : '';
      final pageDict = '<< /Type /Page /Parent 2 0 R '
          '/MediaBox [0 0 ${pageW.toInt()} ${pageH.toInt()}] '
          '/Resources << /Font << /F1 3 0 R /F2 4 0 R >> $xObjDict >> '
          '/Contents $contentId 0 R >>';
      pageObjIds.add(addObj(Uint8List.fromList(utf8.encode(pageDict))));
    }

    // Fill Catalog (1) and Pages (2)
    objects[0] = Uint8List.fromList(
        utf8.encode('<< /Type /Catalog /Pages 2 0 R >>'));
    final kids = pageObjIds.map((id) => '$id 0 R').join(' ');
    objects[1] = Uint8List.fromList(utf8.encode(
        '<< /Type /Pages /Kids [$kids] /Count ${pageObjIds.length} >>'));

    // Serialize PDF with xref table
    final out = BytesBuilder();
    out.add(utf8.encode('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n'));
    final offsets = <int>[0];
    for (int i = 0; i < objects.length; i++) {
      offsets.add(out.length);
      out.add(utf8.encode('${i + 1} 0 obj\n'));
      out.add(objects[i]);
      out.add(utf8.encode('\nendobj\n'));
    }
    final xrefOffset = out.length;
    out.add(utf8.encode('xref\n0 ${objects.length + 1}\n'));
    out.add(utf8.encode('0000000000 65535 f \n'));
    for (int i = 1; i <= objects.length; i++) {
      out.add(utf8.encode('${offsets[i].toString().padLeft(10, '0')} 00000 n \n'));
    }
    out.add(utf8.encode(
      'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
      'startxref\n$xrefOffset\n%%EOF\n',
    ));
    return out.toBytes();
  }

  /// Minimal pure-Dart PNG decoder (8-bit RGB / RGBA, non-interlaced — matches Flutter RepaintBoundary PNG output).
  static _PdfRgbImage? _decodePngToRgb(Uint8List png) {
    try {
      if (png.length < 33) return null;
      // Check PNG signature
      const sig = [137, 80, 78, 71, 13, 10, 26, 10];
      for (int i = 0; i < 8; i++) {
        if (png[i] != sig[i]) return null;
      }
      int pos = 8;
      int width = 0;
      int height = 0;
      int bitDepth = 8;
      int colorType = 6;
      final idat = BytesBuilder();

      int readU32(int o) =>
          (png[o] << 24) | (png[o + 1] << 16) | (png[o + 2] << 8) | png[o + 3];

      while (pos + 12 <= png.length) {
        final len = readU32(pos);
        final type = String.fromCharCodes(png.sublist(pos + 4, pos + 8));
        final dataStart = pos + 8;
        final dataEnd = dataStart + len;
        if (dataEnd > png.length) break;
        if (type == 'IHDR' && len >= 13) {
          width = readU32(dataStart);
          height = readU32(dataStart + 4);
          bitDepth = png[dataStart + 8];
          colorType = png[dataStart + 9];
        } else if (type == 'IDAT') {
          idat.add(png.sublist(dataStart, dataEnd));
        } else if (type == 'IEND') {
          break;
        }
        pos = dataEnd + 4; // skip CRC
      }

      if (width <= 0 || height <= 0 || bitDepth != 8) return null;
      final bpp = colorType == 6 ? 4 : (colorType == 2 ? 3 : 0);
      if (bpp == 0) return null;

      final raw = ZLibDecoder().decodeBytes(idat.toBytes());
      final stride = width * bpp;
      final recon = Uint8List(height * stride);

      int paeth(int a, int b, int c) {
        final p = a + b - c;
        final pa = (p - a).abs();
        final pb = (p - b).abs();
        final pc = (p - c).abs();
        if (pa <= pb && pa <= pc) return a;
        if (pb <= pc) return b;
        return c;
      }

      for (int y = 0; y < height; y++) {
        final rowStart = y * (stride + 1);
        if (rowStart >= raw.length) break;
        final filter = raw[rowStart];
        final outRow = y * stride;
        for (int x = 0; x < stride; x++) {
          final byte = raw[rowStart + 1 + x];
          final left = x >= bpp ? recon[outRow + x - bpp] : 0;
          final up = y > 0 ? recon[outRow - stride + x] : 0;
          final upLeft =
              (y > 0 && x >= bpp) ? recon[outRow - stride + x - bpp] : 0;
          int val;
          switch (filter) {
            case 0:
              val = byte;
              break;
            case 1:
              val = (byte + left) & 0xFF;
              break;
            case 2:
              val = (byte + up) & 0xFF;
              break;
            case 3:
              val = (byte + ((left + up) >> 1)) & 0xFF;
              break;
            case 4:
              val = (byte + paeth(left, up, upLeft)) & 0xFF;
              break;
            default:
              val = byte;
          }
          recon[outRow + x] = val;
        }
      }

      // Composite RGBA onto white background (or copy RGB directly)
      final rgb = Uint8List(width * height * 3);
      int dst = 0;
      for (int y = 0; y < height; y++) {
        final row = y * stride;
        for (int x = 0; x < width; x++) {
          final p = row + x * bpp;
          if (bpp == 3) {
            rgb[dst++] = recon[p];
            rgb[dst++] = recon[p + 1];
            rgb[dst++] = recon[p + 2];
          } else {
            final a = recon[p + 3];
            final inv = 255 - a;
            rgb[dst++] = ((recon[p] * a + 255 * inv) ~/ 255).clamp(0, 255);
            rgb[dst++] = ((recon[p + 1] * a + 255 * inv) ~/ 255).clamp(0, 255);
            rgb[dst++] = ((recon[p + 2] * a + 255 * inv) ~/ 255).clamp(0, 255);
          }
        }
      }
      return _PdfRgbImage(width: width, height: height, rgbBytes: rgb);
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Text helpers
  // ---------------------------------------------------------------------------

  static String _stripVisualJsonBlocks(String md) {
    return md.replaceAll(
      RegExp(
        r'```(?:chart|graph|flowchart|mermaid|poll|template|apk_project)\s*\n[\s\S]*?```',
        caseSensitive: false,
      ),
      '',
    );
  }

  static List<String> _splitPipeRow(String line) {
    var trimmed = line.trim();
    if (trimmed.startsWith('|')) trimmed = trimmed.substring(1);
    if (trimmed.endsWith('|')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed.split('|').map((c) => c.trim()).toList();
  }

  static String _stripInlineMd(String s) {
    return s
        .replaceAll(RegExp(r'\*\*\*(.+?)\*\*\*'), r'$1')
        .replaceAll(RegExp(r'\*\*(.+?)\*\*'), r'$1')
        .replaceAll(RegExp(r'__(.+?)__'), r'$1')
        .replaceAll(RegExp(r'~~(.+?)~~'), r'$1')
        .replaceAll(RegExp(r'`([^`]+)`'), r'$1')
        .replaceAllMapped(
          RegExp(r'\[([^\]]+)\]\((https?://[^\s)]+)\)'),
          (m) => '${m.group(1)} (${m.group(2)})',
        );
  }

  static List<String> _wrapText(String text, int maxChars) {
    if (text.length <= maxChars) return [text];
    final words = text.split(RegExp(r'\s+'));
    final lines = <String>[];
    final current = StringBuffer();
    for (final w in words) {
      if (current.isEmpty) {
        current.write(w);
      } else if (current.length + 1 + w.length <= maxChars) {
        current.write(' $w');
      } else {
        lines.add(current.toString());
        current
          ..clear()
          ..write(w);
      }
    }
    if (current.isNotEmpty) lines.add(current.toString());
    return lines;
  }

  static String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _pdfEscape(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll('(', '\\(')
      .replaceAll(')', '\\)');

  static String _asciiFold(String s) {
    final buf = StringBuffer();
    for (final rune in s.runes) {
      if (rune >= 32 && rune <= 126) {
        buf.writeCharCode(rune);
      } else if (rune == 0x2022 || rune == 0x25CF) {
        buf.write('-');
      } else if (rune == 0x2013 || rune == 0x2014) {
        buf.write('-');
      } else if (rune == 0x2018 || rune == 0x2019) {
        buf.write("'");
      } else if (rune == 0x201C || rune == 0x201D) {
        buf.write('"');
      } else if (rune == 0x2192) {
        buf.write('->');
      } else {
        buf.write(' ');
      }
    }
    return buf.toString();
  }
}

class _PdfRgbImage {
  final int width;
  final int height;
  final Uint8List rgbBytes;
  const _PdfRgbImage({
    required this.width,
    required this.height,
    required this.rgbBytes,
  });
}
