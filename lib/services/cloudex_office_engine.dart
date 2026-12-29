import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

enum OfficeFileKind {
  word,
  spreadsheet,
  presentation,
  pdf,
  text,
  unsupported,
}

class OfficeTextRun {
  String text;
  bool bold;
  bool italic;
  bool underline;

  OfficeTextRun({
    required this.text,
    this.bold = false,
    this.italic = false,
    this.underline = false,
  });
}

sealed class OfficeBlock {}

class OfficeParagraphBlock extends OfficeBlock {
  /// 0 = normal body, 1..3 = Heading 1..3
  int headingLevel;
  bool isListItem;
  String alignment; // 'left' | 'center' | 'right'
  List<OfficeTextRun> runs;

  OfficeParagraphBlock({
    this.headingLevel = 0,
    this.isListItem = false,
    this.alignment = 'left',
    required this.runs,
  });

  String get plainText => runs.map((r) => r.text).join();
}

class OfficeTableBlock extends OfficeBlock {
  List<List<String>> rows;
  OfficeTableBlock({required this.rows});
}

class OfficeImageBlock extends OfficeBlock {
  final Uint8List bytes;
  final String name;
  OfficeImageBlock({required this.bytes, required this.name});
}

class OfficeDocument {
  final String title;
  final List<OfficeBlock> blocks;
  OfficeDocument({required this.title, required this.blocks});

  int get wordCount {
    int count = 0;
    for (final b in blocks) {
      if (b is OfficeParagraphBlock) {
        final t = b.plainText.trim();
        if (t.isNotEmpty) count += t.split(RegExp(r'\s+')).length;
      } else if (b is OfficeTableBlock) {
        for (final row in b.rows) {
          for (final cell in row) {
            final t = cell.trim();
            if (t.isNotEmpty) count += t.split(RegExp(r'\s+')).length;
          }
        }
      }
    }
    return count;
  }
}

class OfficeSheet {
  String name;
  /// Raw values: plain text, numbers, or formulas starting with '='.
  List<List<String>> rows;

  OfficeSheet({required this.name, required this.rows});

  int get rowCount => rows.length;
  int get colCount {
    int m = 0;
    for (final r in rows) {
      if (r.length > m) m = r.length;
    }
    return m;
  }

  String cellAt(int row, int col) {
    if (row < 0 || row >= rows.length) return '';
    if (col < 0 || col >= rows[row].length) return '';
    return rows[row][col];
  }

  void setCell(int row, int col, String value) {
    while (rows.length <= row) {
      rows.add(<String>[]);
    }
    while (rows[row].length <= col) {
      rows[row].add('');
    }
    rows[row][col] = value;
  }

  /// Evaluates a cell's display string (resolves `=SUM(...)`, `=AVERAGE(...)`,
  /// `=MIN(...)`, `=MAX(...)`, `=COUNT(...)`, cell references, and arithmetic).
  String evaluateCell(int row, int col, {Set<String>? visited}) {
    final raw = cellAt(row, col).trim();
    if (!raw.startsWith('=')) return raw;
    final key = '$row:$col';
    final seen = visited ?? <String>{};
    if (!seen.add(key)) return '#REF!';
    try {
      final result = _evalFormula(raw.substring(1).trim(), seen);
      if (result == result.roundToDouble() && result.abs() < 1e12) {
        return result.toInt().toString();
      }
      return double.parse(result.toStringAsFixed(4))
          .toString()
          .replaceAll(RegExp(r'\.?0+$'), '');
    } catch (_) {
      return '#ERR';
    } finally {
      seen.remove(key);
    }
  }

  double _evalFormula(String expr, Set<String> seen) {
    final upper = expr.trim();
    // Handle aggregate functions: SUM(A1:A5), AVERAGE(A1:B3), MIN(...), MAX(...), COUNT(...)
    final replacedFuncs = upper.replaceAllMapped(
      RegExp(
        r'\b(SUM|AVERAGE|AVG|MIN|MAX|COUNT)\s*\(([^()]+)\)',
        caseSensitive: false,
      ),
      (m) {
        final fn = m.group(1)!.toUpperCase();
        final argsRaw = m.group(2)!;
        final values = <double>[];
        for (final part in argsRaw.split(',')) {
          final p = part.trim();
          if (p.contains(':')) {
            final bounds = p.split(':');
            if (bounds.length == 2) {
              final start = parseCellRef(bounds[0].trim());
              final end = parseCellRef(bounds[1].trim());
              if (start != null && end != null) {
                final r0 = start.$1 < end.$1 ? start.$1 : end.$1;
                final r1 = start.$1 > end.$1 ? start.$1 : end.$1;
                final c0 = start.$2 < end.$2 ? start.$2 : end.$2;
                final c1 = start.$2 > end.$2 ? start.$2 : end.$2;
                for (int r = r0; r <= r1; r++) {
                  for (int c = c0; c <= c1; c++) {
                    final v = double.tryParse(evaluateCell(r, c, visited: seen));
                    if (v != null) values.add(v);
                  }
                }
              }
            }
          } else {
            final ref = parseCellRef(p);
            if (ref != null) {
              final v =
                  double.tryParse(evaluateCell(ref.$1, ref.$2, visited: seen));
              if (v != null) values.add(v);
            } else {
              final numVal = double.tryParse(p);
              if (numVal != null) values.add(numVal);
            }
          }
        }
        if (fn == 'COUNT') return values.length.toString();
        if (values.isEmpty) return '0';
        switch (fn) {
          case 'SUM':
            return values.fold<double>(0.0, (a, b) => a + b).toString();
          case 'AVERAGE':
          case 'AVG':
            return (values.fold<double>(0.0, (a, b) => a + b) / values.length)
                .toString();
          case 'MIN':
            return values.reduce((a, b) => a < b ? a : b).toString();
          case 'MAX':
            return values.reduce((a, b) => a > b ? a : b).toString();
          default:
            return '0';
        }
      },
    );

    // Replace standalone cell references like B2, AA10
    final withRefs = replacedFuncs.replaceAllMapped(
      RegExp(r'\b([A-Za-z]{1,3})(\d{1,5})\b'),
      (m) {
        final ref = parseCellRef(m.group(0)!);
        if (ref == null) return '0';
        final val =
            double.tryParse(evaluateCell(ref.$1, ref.$2, visited: seen)) ?? 0.0;
        return val.toString();
      },
    );

    return _ArithmeticParser(withRefs).parse();
  }

  static (int, int)? parseCellRef(String ref) {
    final m = RegExp(r'^([A-Za-z]{1,3})(\d{1,5})$').firstMatch(ref.trim());
    if (m == null) return null;
    final colLetters = m.group(1)!.toUpperCase();
    int col = 0;
    for (int i = 0; i < colLetters.length; i++) {
      col = col * 26 + (colLetters.codeUnitAt(i) - 64);
    }
    final row = int.parse(m.group(2)!) - 1;
    return (row, col - 1);
  }

  static String columnLabel(int colIndex) {
    int n = colIndex + 1;
    final buf = StringBuffer();
    while (n > 0) {
      final rem = (n - 1) % 26;
      buf.writeCharCode(65 + rem);
      n = (n - 1) ~/ 26;
    }
    return buf.toString().split('').reversed.join();
  }
}

class OfficeWorkbook {
  final List<OfficeSheet> sheets;
  OfficeWorkbook({required this.sheets});
}

class OfficeSlide {
  String title;
  List<String> bodyLines;
  List<List<List<String>>> tables;
  List<Uint8List> images;

  OfficeSlide({
    required this.title,
    required this.bodyLines,
    this.tables = const [],
    this.images = const [],
  });
}

class OfficePresentation {
  final List<OfficeSlide> slides;
  OfficePresentation({required this.slides});
}

/// 100% offline cross-platform parser & writer for Microsoft Office & LibreOffice formats.
class CloudeXOfficeEngine {
  static const Set<String> wordExts = {'docx', 'odt'};
  static const Set<String> spreadsheetExts = {'xlsx', 'ods', 'csv', 'tsv'};
  static const Set<String> presentationExts = {'pptx', 'odp'};
  static const Set<String> pdfExts = {'pdf'};
  static const Set<String> textExts = {
    'txt', 'md', 'markdown', 'json', 'xml', 'yaml', 'yml', 'log', 'ini',
    'conf', 'cfg', 'env', 'rtf', 'dart', 'py', 'js', 'ts', 'jsx', 'tsx',
    'html', 'htm', 'css', 'scss', 'sql', 'sh', 'bat', 'ps1', 'java', 'kt',
    'swift', 'c', 'cpp', 'h', 'go', 'rs', 'php', 'rb',
  };

  static OfficeFileKind classifyExtension(String ext) {
    final e = ext.toLowerCase().replaceAll('.', '').trim();
    if (wordExts.contains(e)) return OfficeFileKind.word;
    if (spreadsheetExts.contains(e)) return OfficeFileKind.spreadsheet;
    if (presentationExts.contains(e)) return OfficeFileKind.presentation;
    if (pdfExts.contains(e)) return OfficeFileKind.pdf;
    if (textExts.contains(e)) return OfficeFileKind.text;
    return OfficeFileKind.unsupported;
  }

  static bool isSupportedExtension(String ext) =>
      classifyExtension(ext) != OfficeFileKind.unsupported;

  // ---------------------------------------------------------------------------
  // WORD: .docx & .odt
  // ---------------------------------------------------------------------------

  static Future<OfficeDocument> parseWordFile(File file) async {
    final bytes = await file.readAsBytes();
    final ext = file.path.split('.').last.toLowerCase();
    final title = file.uri.pathSegments.last;
    if (ext == 'odt') {
      return _parseOdt(bytes, title);
    }
    return _parseDocx(bytes, title);
  }

  static OfficeDocument _parseDocx(Uint8List bytes, String title) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final docEntry = archive.findFile('word/document.xml');
    if (docEntry == null) {
      throw const FormatException('Invalid DOCX: missing word/document.xml');
    }

    // Map relationship IDs (rId*) -> media target paths
    final relsMap = <String, String>{};
    final relsEntry = archive.findFile('word/_rels/document.xml.rels');
    if (relsEntry != null) {
      try {
        final relDoc = XmlDocument.parse(utf8.decode(relsEntry.content));
        for (final rel in relDoc.findAllElements('Relationship')) {
          final id = rel.getAttribute('Id');
          final target = rel.getAttribute('Target');
          if (id != null && target != null) {
            relsMap[id] = target.startsWith('/') ? target.substring(1) : 'word/$target';
          }
        }
      } catch (_) {}
    }

    final xmlDoc = XmlDocument.parse(utf8.decode(docEntry.content));
    final body = xmlDoc.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'body')
        .firstOrNull;
    if (body == null) {
      return OfficeDocument(title: title, blocks: []);
    }

    final blocks = <OfficeBlock>[];
    for (final child in body.children.whereType<XmlElement>()) {
      if (child.name.local == 'p') {
        // Check for embedded images inside this paragraph
        for (final blip in child.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'blip')) {
          final embedId = blip.attributes
              .where((a) => a.name.local == 'embed')
              .map((a) => a.value)
              .firstOrNull;
          if (embedId != null && relsMap.containsKey(embedId)) {
            final mediaPath = relsMap[embedId]!;
            final mediaFile = archive.findFile(mediaPath);
            if (mediaFile != null) {
              blocks.add(OfficeImageBlock(
                bytes: Uint8List.fromList(mediaFile.content),
                name: mediaPath.split('/').last,
              ));
            }
          }
        }

        int headingLevel = 0;
        bool isListItem = false;
        String alignment = 'left';

        final pPr = child.childElements
            .where((e) => e.name.local == 'pPr')
            .firstOrNull;
        if (pPr != null) {
          final pStyle = pPr.childElements
              .where((e) => e.name.local == 'pStyle')
              .firstOrNull
              ?.attributes
              .where((a) => a.name.local == 'val')
              .map((a) => a.value)
              .firstOrNull;
          if (pStyle != null) {
            final lower = pStyle.toLowerCase();
            if (lower.contains('heading1') || lower == 'title') {
              headingLevel = 1;
            } else if (lower.contains('heading2') || lower == 'subtitle') {
              headingLevel = 2;
            } else if (lower.contains('heading3')) {
              headingLevel = 3;
            } else if (lower.contains('list')) {
              isListItem = true;
            }
          }
          if (pPr.childElements.any((e) => e.name.local == 'numPr')) {
            isListItem = true;
          }
          final jc = pPr.childElements
              .where((e) => e.name.local == 'jc')
              .firstOrNull
              ?.attributes
              .where((a) => a.name.local == 'val')
              .map((a) => a.value)
              .firstOrNull;
          if (jc == 'center' || jc == 'right') alignment = jc!;
        }

        final runs = <OfficeTextRun>[];
        for (final r in child.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'r')) {
          final rPr = r.childElements
              .where((e) => e.name.local == 'rPr')
              .firstOrNull;
          bool bold = false;
          bool italic = false;
          bool underline = false;
          if (rPr != null) {
            bold = rPr.childElements.any((e) =>
                e.name.local == 'b' &&
                e.getAttribute('w:val') != '0' &&
                e.getAttribute('w:val') != 'false');
            italic = rPr.childElements.any((e) =>
                e.name.local == 'i' &&
                e.getAttribute('w:val') != '0' &&
                e.getAttribute('w:val') != 'false');
            underline = rPr.childElements.any((e) =>
                e.name.local == 'u' && e.getAttribute('w:val') != 'none');
          }
          final buf = StringBuffer();
          for (final rc in r.childElements) {
            if (rc.name.local == 't') {
              buf.write(rc.innerText);
            } else if (rc.name.local == 'tab') {
              buf.write('    ');
            } else if (rc.name.local == 'br') {
              buf.write('\n');
            }
          }
          final text = buf.toString();
          if (text.isNotEmpty) {
            runs.add(OfficeTextRun(
              text: text,
              bold: bold,
              italic: italic,
              underline: underline,
            ));
          }
        }

        if (runs.isNotEmpty) {
          blocks.add(OfficeParagraphBlock(
            headingLevel: headingLevel,
            isListItem: isListItem,
            alignment: alignment,
            runs: runs,
          ));
        }
      } else if (child.name.local == 'tbl') {
        final rows = <List<String>>[];
        for (final tr in child.childElements.where((e) => e.name.local == 'tr')) {
          final cells = <String>[];
          for (final tc in tr.childElements.where((e) => e.name.local == 'tc')) {
            final cellText = tc.descendants
                .whereType<XmlElement>()
                .where((e) => e.name.local == 't')
                .map((e) => e.innerText)
                .join()
                .trim();
            cells.add(cellText);
          }
          if (cells.isNotEmpty) rows.add(cells);
        }
        if (rows.isNotEmpty) {
          blocks.add(OfficeTableBlock(rows: rows));
        }
      }
    }

    return OfficeDocument(title: title, blocks: blocks);
  }

  static OfficeDocument _parseOdt(Uint8List bytes, String title) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final contentEntry = archive.findFile('content.xml');
    if (contentEntry == null) {
      throw const FormatException('Invalid ODT: missing content.xml');
    }
    final xmlDoc = XmlDocument.parse(utf8.decode(contentEntry.content));
    final textRoot = xmlDoc.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'text')
        .firstOrNull;
    final blocks = <OfficeBlock>[];
    if (textRoot != null) {
      for (final el in textRoot.childElements) {
        if (el.name.local == 'h' || el.name.local == 'p') {
          final txt = el.innerText.trim();
          if (txt.isEmpty) continue;
          final level = el.name.local == 'h'
              ? (int.tryParse(el.getAttribute('text:outline-level') ?? '1') ?? 1)
                  .clamp(1, 3)
              : 0;
          blocks.add(OfficeParagraphBlock(
            headingLevel: level,
            runs: [OfficeTextRun(text: txt, bold: level > 0)],
          ));
        } else if (el.name.local == 'list') {
          for (final item in el.descendants
              .whereType<XmlElement>()
              .where((e) => e.name.local == 'list-item')) {
            final txt = item.innerText.trim();
            if (txt.isNotEmpty) {
              blocks.add(OfficeParagraphBlock(
                isListItem: true,
                runs: [OfficeTextRun(text: txt)],
              ));
            }
          }
        } else if (el.name.local == 'table') {
          final rows = <List<String>>[];
          for (final tr in el.childElements
              .where((e) => e.name.local == 'table-row')) {
            final cells = tr.childElements
                .where((e) => e.name.local == 'table-cell')
                .map((c) => c.innerText.trim())
                .toList();
            if (cells.isNotEmpty) rows.add(cells);
          }
          if (rows.isNotEmpty) blocks.add(OfficeTableBlock(rows: rows));
        }
      }
    }
    return OfficeDocument(title: title, blocks: blocks);
  }

  /// Writes an [OfficeDocument] to a standards-compliant `.docx` file.
  static Future<void> writeDocx(OfficeDocument doc, File outFile) async {
    final bodyBuf = StringBuffer();
    for (final block in doc.blocks) {
      if (block is OfficeParagraphBlock) {
        bodyBuf.write('<w:p><w:pPr>');
        if (block.headingLevel > 0) {
          bodyBuf.write('<w:pStyle w:val="Heading${block.headingLevel}"/>');
        }
        if (block.isListItem) {
          bodyBuf.write('<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr>');
        }
        if (block.alignment != 'left') {
          bodyBuf.write('<w:jc w:val="${block.alignment}"/>');
        }
        bodyBuf.write('</w:pPr>');
        for (final run in block.runs) {
          bodyBuf.write('<w:r><w:rPr>');
          if (run.bold) bodyBuf.write('<w:b/>');
          if (run.italic) bodyBuf.write('<w:i/>');
          if (run.underline) bodyBuf.write('<w:u w:val="single"/>');
          bodyBuf.write('</w:rPr><w:t xml:space="preserve">${_xmlEscape(run.text)}</w:t></w:r>');
        }
        bodyBuf.write('</w:p>');
      } else if (block is OfficeTableBlock) {
        bodyBuf.write('<w:tbl>');
        for (final row in block.rows) {
          bodyBuf.write('<w:tr>');
          for (final cell in row) {
            bodyBuf.write(
              '<w:tc><w:p><w:r><w:t xml:space="preserve">${_xmlEscape(cell)}</w:t></w:r></w:p></w:tc>',
            );
          }
          bodyBuf.write('</w:tr>');
        }
        bodyBuf.write('</w:tbl>');
      }
    }

    final documentXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body>$bodyBuf<w:sectPr/></w:body></w:document>';

    final archive = Archive();
    _addUtf8(
      archive,
      '[Content_Types].xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
          '</Types>',
    );
    _addUtf8(
      archive,
      '_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
          '</Relationships>',
    );
    _addUtf8(archive, 'word/document.xml', documentXml);

    final encoded = ZipEncoder().encode(archive);
    await outFile.writeAsBytes(encoded, flush: true);
  }

  // ---------------------------------------------------------------------------
  // SPREADSHEET: .xlsx, .ods, .csv, .tsv
  // ---------------------------------------------------------------------------

  static Future<OfficeWorkbook> parseSpreadsheetFile(File file) async {
    final ext = file.path.split('.').last.toLowerCase();
    if (ext == 'csv' || ext == 'tsv') {
      final raw = await file.readAsString();
      final sep = ext == 'tsv' ? '\t' : ',';
      final rows = _parseDelimited(raw, sep);
      return OfficeWorkbook(sheets: [OfficeSheet(name: 'Sheet1', rows: rows)]);
    }
    final bytes = await file.readAsBytes();
    if (ext == 'ods') {
      return _parseOds(bytes);
    }
    return _parseXlsx(bytes);
  }

  static OfficeWorkbook _parseXlsx(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);

    // 1. Parse sharedStrings.xml if present
    final sharedStrings = <String>[];
    final ssEntry = archive.findFile('xl/sharedStrings.xml');
    if (ssEntry != null) {
      try {
        final ssDoc = XmlDocument.parse(utf8.decode(ssEntry.content));
        for (final si in ssDoc.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'si')) {
          final text = si.descendants
              .whereType<XmlElement>()
              .where((e) => e.name.local == 't')
              .map((e) => e.innerText)
              .join();
          sharedStrings.add(text);
        }
      } catch (_) {}
    }

    // 2. Discover sheet names from xl/workbook.xml
    final sheetNames = <String>[];
    final wbEntry = archive.findFile('xl/workbook.xml');
    if (wbEntry != null) {
      try {
        final wbDoc = XmlDocument.parse(utf8.decode(wbEntry.content));
        for (final s in wbDoc.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'sheet')) {
          final name = s.getAttribute('name');
          if (name != null && name.isNotEmpty) sheetNames.add(name);
        }
      } catch (_) {}
    }

    // 3. Parse xl/worksheets/sheet*.xml in numeric order
    final sheetFiles = archive.files
        .where((f) =>
            f.isFile &&
            RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(f.name))
        .toList()
      ..sort((a, b) => _extractTrailingNumber(a.name)
          .compareTo(_extractTrailingNumber(b.name)));

    final sheets = <OfficeSheet>[];
    for (int idx = 0; idx < sheetFiles.length; idx++) {
      final sf = sheetFiles[idx];
      final name = idx < sheetNames.length ? sheetNames[idx] : 'Sheet${idx + 1}';
      final xmlDoc = XmlDocument.parse(utf8.decode(sf.content));
      final sheet = OfficeSheet(name: name, rows: <List<String>>[]);

      int autoRow = 0;
      for (final rowEl in xmlDoc.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'row')) {
        final rAttr = int.tryParse(rowEl.getAttribute('r') ?? '');
        final rowIdx = rAttr != null ? (rAttr - 1) : autoRow;
        autoRow = rowIdx + 1;
        int autoCol = 0;

        for (final cEl in rowEl.childElements
            .where((e) => e.name.local == 'c')) {
          final refAttr = cEl.getAttribute('r');
          int colIdx = autoCol;
          if (refAttr != null) {
            final parsed = OfficeSheet.parseCellRef(refAttr);
            if (parsed != null) colIdx = parsed.$2;
          }
          autoCol = colIdx + 1;

          final type = cEl.getAttribute('t') ?? '';
          final fEl = cEl.childElements
              .where((e) => e.name.local == 'f')
              .firstOrNull;
          final vEl = cEl.childElements
              .where((e) => e.name.local == 'v')
              .firstOrNull;
          final isEl = cEl.childElements
              .where((e) => e.name.local == 'is')
              .firstOrNull;

          String value = '';
          if (fEl != null && fEl.innerText.trim().isNotEmpty) {
            value = '=${fEl.innerText.trim()}';
          } else if (type == 's' && vEl != null) {
            final sIdx = int.tryParse(vEl.innerText.trim());
            if (sIdx != null && sIdx >= 0 && sIdx < sharedStrings.length) {
              value = sharedStrings[sIdx];
            }
          } else if (type == 'inlineStr' && isEl != null) {
            value = isEl.innerText;
          } else if (vEl != null) {
            value = vEl.innerText;
          }
          sheet.setCell(rowIdx, colIdx, value);
        }
      }
      if (sheet.rows.isEmpty) {
        sheet.rows.add(['']);
      }
      sheets.add(sheet);
    }

    if (sheets.isEmpty) {
      sheets.add(OfficeSheet(name: 'Sheet1', rows: [['']]));
    }
    return OfficeWorkbook(sheets: sheets);
  }

  static OfficeWorkbook _parseOds(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final contentEntry = archive.findFile('content.xml');
    if (contentEntry == null) {
      throw const FormatException('Invalid ODS: missing content.xml');
    }
    final xmlDoc = XmlDocument.parse(utf8.decode(contentEntry.content));
    final sheets = <OfficeSheet>[];
    for (final tbl in xmlDoc.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'table')) {
      final name = tbl.getAttribute('table:name') ?? 'Sheet${sheets.length + 1}';
      final rows = <List<String>>[];
      for (final tr in tbl.childElements
          .where((e) => e.name.local == 'table-row')) {
        final cells = <String>[];
        for (final tc in tr.childElements
            .where((e) => e.name.local == 'table-cell')) {
          final repeat = (int.tryParse(
                      tc.getAttribute('table:number-columns-repeated') ?? '1') ??
                  1)
              .clamp(1, 32);
          final txt = tc.innerText.trim();
          for (int k = 0; k < repeat; k++) {
            cells.add(txt);
          }
        }
        while (cells.isNotEmpty && cells.last.isEmpty) {
          cells.removeLast();
        }
        if (cells.isNotEmpty) rows.add(cells);
      }
      sheets.add(OfficeSheet(name: name, rows: rows.isEmpty ? [['']] : rows));
    }
    if (sheets.isEmpty) {
      sheets.add(OfficeSheet(name: 'Sheet1', rows: [['']]));
    }
    return OfficeWorkbook(sheets: sheets);
  }

  /// Writes an [OfficeWorkbook] to a standards-compliant `.xlsx` file.
  static Future<void> writeXlsx(OfficeWorkbook wb, File outFile) async {
    final archive = Archive();
    final sheetOverrides = StringBuffer();
    final wbSheets = StringBuffer();
    final wbRels = StringBuffer();

    for (int i = 0; i < wb.sheets.length; i++) {
      final sheetNum = i + 1;
      final sheet = wb.sheets[i];
      sheetOverrides.write(
        '<Override PartName="/xl/worksheets/sheet$sheetNum.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
      wbSheets.write(
        '<sheet name="${_xmlEscape(sheet.name)}" sheetId="$sheetNum" r:id="rId$sheetNum"/>',
      );
      wbRels.write(
        '<Relationship Id="rId$sheetNum" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$sheetNum.xml"/>',
      );

      final rowsBuf = StringBuffer();
      for (int r = 0; r < sheet.rows.length; r++) {
        rowsBuf.write('<row r="${r + 1}">');
        for (int c = 0; c < sheet.rows[r].length; c++) {
          final val = sheet.rows[r][c];
          if (val.isEmpty) continue;
          final cellRef = '${OfficeSheet.columnLabel(c)}${r + 1}';
          if (val.startsWith('=')) {
            final computed = sheet.evaluateCell(r, c);
            rowsBuf.write(
              '<c r="$cellRef"><f>${_xmlEscape(val.substring(1))}</f>'
              '${double.tryParse(computed) != null ? '<v>$computed</v>' : ''}</c>',
            );
          } else if (double.tryParse(val) != null) {
            rowsBuf.write('<c r="$cellRef"><v>$val</v></c>');
          } else {
            rowsBuf.write(
              '<c r="$cellRef" t="inlineStr"><is><t>${_xmlEscape(val)}</t></is></c>',
            );
          }
        }
        rowsBuf.write('</row>');
      }

      _addUtf8(
        archive,
        'xl/worksheets/sheet$sheetNum.xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
            '<sheetData>$rowsBuf</sheetData></worksheet>',
      );
    }

    _addUtf8(
      archive,
      '[Content_Types].xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '$sheetOverrides</Types>',
    );
    _addUtf8(
      archive,
      '_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
          '</Relationships>',
    );
    _addUtf8(
      archive,
      'xl/workbook.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
          '<sheets>$wbSheets</sheets></workbook>',
    );
    _addUtf8(
      archive,
      'xl/_rels/workbook.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '$wbRels</Relationships>',
    );

    await outFile.writeAsBytes(ZipEncoder().encode(archive), flush: true);
  }

  static Future<void> writeCsv(OfficeSheet sheet, File outFile,
      {String sep = ','}) async {
    final buf = StringBuffer();
    for (final row in sheet.rows) {
      buf.writeln(row.map((cell) {
        if (cell.contains(sep) || cell.contains('"') || cell.contains('\n')) {
          return '"${cell.replaceAll('"', '""')}"';
        }
        return cell;
      }).join(sep));
    }
    await outFile.writeAsString(buf.toString(), flush: true);
  }

  // ---------------------------------------------------------------------------
  // PRESENTATION: .pptx & .odp
  // ---------------------------------------------------------------------------

  static Future<OfficePresentation> parsePresentationFile(File file) async {
    final bytes = await file.readAsBytes();
    final ext = file.path.split('.').last.toLowerCase();
    if (ext == 'odp') return _parseOdp(bytes);
    return _parsePptx(bytes);
  }

  static OfficePresentation _parsePptx(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final slideFiles = archive.files
        .where((f) =>
            f.isFile && RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(f.name))
        .toList()
      ..sort((a, b) => _extractTrailingNumber(a.name)
          .compareTo(_extractTrailingNumber(b.name)));

    final slides = <OfficeSlide>[];
    for (int i = 0; i < slideFiles.length; i++) {
      final sf = slideFiles[i];
      final xmlDoc = XmlDocument.parse(utf8.decode(sf.content));

      // Extract slide images via slide rels
      final images = <Uint8List>[];
      final relsPath =
          'ppt/slides/_rels/${sf.name.split('/').last}.rels';
      final relsEntry = archive.findFile(relsPath);
      if (relsEntry != null) {
        try {
          final relDoc = XmlDocument.parse(utf8.decode(relsEntry.content));
          for (final rel in relDoc.findAllElements('Relationship')) {
            final target = rel.getAttribute('Target') ?? '';
            if (target.contains('media/')) {
              final normalized = target.replaceFirst('../', 'ppt/');
              final mediaFile = archive.findFile(normalized);
              if (mediaFile != null) {
                images.add(Uint8List.fromList(mediaFile.content));
              }
            }
          }
        } catch (_) {}
      }

      String title = '';
      final bodyLines = <String>[];
      for (final sp in xmlDoc.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'sp')) {
        final phType = sp.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'ph')
            .map((e) => e.getAttribute('type') ?? '')
            .firstOrNull ??
            '';
        final paragraphs = sp.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'p')
            .map((p) => p.descendants
                .whereType<XmlElement>()
                .where((e) => e.name.local == 't')
                .map((e) => e.innerText)
                .join()
                .trim())
            .where((s) => s.isNotEmpty)
            .toList();
        if (paragraphs.isEmpty) continue;
        if ((phType == 'title' || phType == 'ctrTitle') && title.isEmpty) {
          title = paragraphs.join(' ');
        } else {
          bodyLines.addAll(paragraphs);
        }
      }

      if (title.isEmpty && bodyLines.isNotEmpty) {
        title = bodyLines.removeAt(0);
      }
      if (title.isEmpty) {
        title = 'Slide ${i + 1}';
      }

      slides.add(OfficeSlide(
        title: title,
        bodyLines: bodyLines,
        images: images,
      ));
    }

    if (slides.isEmpty) {
      slides.add(OfficeSlide(title: 'Slide 1', bodyLines: []));
    }
    return OfficePresentation(slides: slides);
  }

  static OfficePresentation _parseOdp(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final contentEntry = archive.findFile('content.xml');
    if (contentEntry == null) {
      throw const FormatException('Invalid ODP: missing content.xml');
    }
    final xmlDoc = XmlDocument.parse(utf8.decode(contentEntry.content));
    final slides = <OfficeSlide>[];
    int idx = 0;
    for (final page in xmlDoc.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'page')) {
      idx++;
      final lines = page.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'p')
          .map((p) => p.innerText.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      final title = lines.isNotEmpty ? lines.removeAt(0) : 'Slide $idx';
      slides.add(OfficeSlide(title: title, bodyLines: lines));
    }
    if (slides.isEmpty) {
      slides.add(OfficeSlide(title: 'Slide 1', bodyLines: []));
    }
    return OfficePresentation(slides: slides);
  }

  /// Writes an [OfficePresentation] to a valid `.pptx` file.
  static Future<void> writePptx(OfficePresentation pres, File outFile) async {
    final archive = Archive();
    final slideOverrides = StringBuffer();
    final sldIdLst = StringBuffer();
    final presRels = StringBuffer();

    for (int i = 0; i < pres.slides.length; i++) {
      final n = i + 1;
      final slide = pres.slides[i];
      slideOverrides.write(
        '<Override PartName="/ppt/slides/slide$n.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>',
      );
      sldIdLst.write('<p:sldId id="${255 + n}" r:id="rId$n"/>');
      presRels.write(
        '<Relationship Id="rId$n" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide$n.xml"/>',
      );

      final bodyPs = slide.bodyLines
          .map((line) => '<a:p><a:r><a:t>${_xmlEscape(line)}</a:t></a:r></a:p>')
          .join();
      final slideXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
          'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
          '<p:cSld><p:spTree>'
          '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>'
          '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>'
          '<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>${_xmlEscape(slide.title)}</a:t></a:r></a:p></p:txBody></p:sp>'
          '<p:sp><p:nvSpPr><p:cNvPr id="3" name="Content"/><p:cNvSpPr/><p:nvPr><p:ph type="body"/></p:nvPr></p:nvSpPr>'
          '<p:txBody><a:bodyPr/><a:lstStyle/>$bodyPs</p:txBody></p:sp>'
          '</p:spTree></p:cSld></p:sld>';
      _addUtf8(archive, 'ppt/slides/slide$n.xml', slideXml);
    }

    _addUtf8(
      archive,
      '[Content_Types].xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>'
          '$slideOverrides</Types>',
    );
    _addUtf8(
      archive,
      '_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>'
          '</Relationships>',
    );
    _addUtf8(
      archive,
      'ppt/presentation.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
          '<p:sldIdLst>$sldIdLst</p:sldIdLst></p:presentation>',
    );
    _addUtf8(
      archive,
      'ppt/_rels/presentation.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '$presRels</Relationships>',
    );

    await outFile.writeAsBytes(ZipEncoder().encode(archive), flush: true);
  }

  // ---------------------------------------------------------------------------
  // TEXT / RTF
  // ---------------------------------------------------------------------------

  static Future<String> readTextFile(File file) async {
    final bytes = await file.readAsBytes();
    final raw = utf8.decode(bytes, allowMalformed: true);
    if (file.path.toLowerCase().endsWith('.rtf')) {
      return stripRtf(raw);
    }
    return raw;
  }

  static String stripRtf(String rtf) {
    return rtf
        .replaceAll(RegExp(r'\\par\b'), '\n')
        .replaceAll(RegExp(r'\\tab\b'), '\t')
        .replaceAll(RegExp(r'\\[a-zA-Z]+-?\d*\s?'), '')
        .replaceAll(RegExp(r'[{}]'), '')
        .trim();
  }

  // ---------------------------------------------------------------------------
  // HELPERS
  // ---------------------------------------------------------------------------

  static void _addUtf8(Archive archive, String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  static String _xmlEscape(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static int _extractTrailingNumber(String path) {
    final m = RegExp(r'(\d+)\.xml$').firstMatch(path);
    return m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
  }

  static List<List<String>> _parseDelimited(String raw, String sep) {
    final rows = <List<String>>[];
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    for (final line in lines) {
      if (line.isEmpty && rows.isNotEmpty) continue;
      final row = <String>[];
      final buf = StringBuffer();
      bool inQuotes = false;
      for (int i = 0; i < line.length; i++) {
        final ch = line[i];
        if (inQuotes) {
          if (ch == '"' && i + 1 < line.length && line[i + 1] == '"') {
            buf.write('"');
            i++;
          } else if (ch == '"') {
            inQuotes = false;
          } else {
            buf.write(ch);
          }
        } else {
          if (ch == '"') {
            inQuotes = true;
          } else if (ch == sep) {
            row.add(buf.toString());
            buf.clear();
          } else {
            buf.write(ch);
          }
        }
      }
      row.add(buf.toString());
      rows.add(row);
    }
    return rows.isEmpty ? [['']] : rows;
  }
}

/// Tiny recursive-descent arithmetic expression parser (`+`, `-`, `*`, `/`, `()`).
class _ArithmeticParser {
  final String _input;
  int _pos = 0;

  _ArithmeticParser(this._input);

  double parse() {
    final v = _parseExpr();
    return v;
  }

  void _skipWs() {
    while (_pos < _input.length && _input.codeUnitAt(_pos) <= 32) {
      _pos++;
    }
  }

  double _parseExpr() {
    double left = _parseTerm();
    while (true) {
      _skipWs();
      if (_pos >= _input.length) break;
      final ch = _input[_pos];
      if (ch == '+') {
        _pos++;
        left += _parseTerm();
      } else if (ch == '-') {
        _pos++;
        left -= _parseTerm();
      } else {
        break;
      }
    }
    return left;
  }

  double _parseTerm() {
    double left = _parseFactor();
    while (true) {
      _skipWs();
      if (_pos >= _input.length) break;
      final ch = _input[_pos];
      if (ch == '*') {
        _pos++;
        left *= _parseFactor();
      } else if (ch == '/') {
        _pos++;
        final d = _parseFactor();
        left = d == 0 ? 0 : left / d;
      } else {
        break;
      }
    }
    return left;
  }

  double _parseFactor() {
    _skipWs();
    if (_pos >= _input.length) return 0;
    if (_input[_pos] == '+') {
      _pos++;
      return _parseFactor();
    }
    if (_input[_pos] == '-') {
      _pos++;
      return -_parseFactor();
    }
    if (_input[_pos] == '(') {
      _pos++;
      final val = _parseExpr();
      _skipWs();
      if (_pos < _input.length && _input[_pos] == ')') _pos++;
      return val;
    }
    final start = _pos;
    while (_pos < _input.length &&
        (RegExp(r'[0-9.]').hasMatch(_input[_pos]))) {
      _pos++;
    }
    if (start == _pos) return 0;
    return double.tryParse(_input.substring(start, _pos)) ?? 0;
  }
}
