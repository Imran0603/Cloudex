import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// 100% Offline, zero-extra-dependency document text extractor for CloudeX Local AI
/// and `@CX-AI` chat file reading.
///
/// Supports:
/// - `.pdf` (text-based PDFs: uncompressed & FlateDecode streams, `Tj` / `TJ` / `'` / `"`)
/// - `.docx` (Word XML via `archive` + `xml`)
/// - `.doc` (legacy Word 97-2003 binary text-run fallback)
/// - `.pptx`, `.xlsx`, `.odt` (Office OpenXML / OpenDocument text)
/// - Plain text / code / Markdown / JSON / CSV / HTML / XML
class LocalDocumentTextExtractor {
  LocalDocumentTextExtractor._();

  static const Set<String> officeDocExtensions = {
    '.pdf',
    '.docx',
    '.doc',
    '.pptx',
    '.xlsx',
    '.odt',
    '.rtf',
  };

  static bool isSupportedDocument(String filename) {
    final lower = filename.trim().toLowerCase();
    for (final ext in officeDocExtensions) {
      if (lower.endsWith(ext)) return true;
    }
    return false;
  }

  /// Extracts readable text from [bytes] based on [filename].
  /// Returns an empty string if the file is an image-only scan or unreadable binary.
  static String extractText(Uint8List bytes, String filename) {
    if (bytes.isEmpty) return '';
    final lower = filename.trim().toLowerCase();

    if (lower.endsWith('.docx')) {
      return _extractDocx(bytes);
    }
    if (lower.endsWith('.pptx')) {
      return _extractPptx(bytes);
    }
    if (lower.endsWith('.xlsx')) {
      return _extractXlsx(bytes);
    }
    if (lower.endsWith('.odt')) {
      return _extractOdt(bytes);
    }
    if (lower.endsWith('.pdf')) {
      return _extractPdfText(bytes);
    }
    if (lower.endsWith('.doc')) {
      // Some .doc files are actually ZIP-based .docx renamed as .doc
      if (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
        final docxText = _extractDocx(bytes);
        if (docxText.isNotEmpty) return docxText;
      }
      return _extractLegacyDoc(bytes);
    }
    if (lower.endsWith('.rtf')) {
      return _extractRtf(bytes);
    }

    // Fallback: UTF-8 plain text / code / markdown / CSV / JSON
    final raw = utf8.decode(bytes, allowMalformed: true);
    return _normalizeWhitespace(raw);
  }

  // ---------------------------------------------------------------------------
  // 1. DOCX / PPTX / XLSX / ODT (ZIP + XML)
  // ---------------------------------------------------------------------------

  static String _extractDocx(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final docFile = archive.files
          .where((f) => f.name.toLowerCase() == 'word/document.xml')
          .firstOrNull;
      if (docFile == null) return '';
      final xmlStr =
          utf8.decode(docFile.content as List<int>, allowMalformed: true);
      final doc = XmlDocument.parse(xmlStr);
      final paragraphs = <String>[];
      for (final p in doc.findAllElements('w:p')) {
        final buf = StringBuffer();
        for (final node in p.descendants) {
          if (node is XmlElement) {
            if (node.name.qualified == 'w:t') {
              buf.write(node.innerText);
            } else if (node.name.qualified == 'w:tab') {
              buf.write(' ');
            } else if (node.name.qualified == 'w:br') {
              buf.write('\n');
            }
          }
        }
        final line = buf.toString().trim();
        if (line.isNotEmpty) paragraphs.add(line);
      }
      return _normalizeWhitespace(paragraphs.join('\n'));
    } catch (_) {
      return '';
    }
  }

  static String _extractPptx(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final slides = archive.files
          .where((f) => RegExp(r'^ppt/slides/slide\d+\.xml$', caseSensitive: false)
              .hasMatch(f.name))
          .toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      final out = <String>[];
      for (final slide in slides) {
        final xmlStr =
            utf8.decode(slide.content as List<int>, allowMalformed: true);
        final doc = XmlDocument.parse(xmlStr);
        final texts = doc
            .findAllElements('a:t')
            .map((e) => e.innerText.trim())
            .where((t) => t.isNotEmpty)
            .toList();
        if (texts.isNotEmpty) {
          out.add(texts.join(' '));
        }
      }
      return _normalizeWhitespace(out.join('\n'));
    } catch (_) {
      return '';
    }
  }

  static String _extractXlsx(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final ss = archive.files
          .where((f) => f.name.toLowerCase() == 'xl/sharedstrings.xml')
          .firstOrNull;
      if (ss == null) return '';
      final xmlStr = utf8.decode(ss.content as List<int>, allowMalformed: true);
      final doc = XmlDocument.parse(xmlStr);
      final items = doc
          .findAllElements('t')
          .map((e) => e.innerText.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      return _normalizeWhitespace(items.join('\n'));
    } catch (_) {
      return '';
    }
  }

  static String _extractOdt(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final content = archive.files
          .where((f) => f.name.toLowerCase() == 'content.xml')
          .firstOrNull;
      if (content == null) return '';
      final xmlStr =
          utf8.decode(content.content as List<int>, allowMalformed: true);
      final doc = XmlDocument.parse(xmlStr);
      final lines = doc
          .findAllElements('text:p')
          .map((e) => e.innerText.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      return _normalizeWhitespace(lines.join('\n'));
    } catch (_) {
      return '';
    }
  }

  // ---------------------------------------------------------------------------
  // 2. PDF TEXT EXTRACTOR (Pure Dart — FlateDecode + raw streams + BT/ET Tj/TJ)
  // ---------------------------------------------------------------------------

  static String _extractPdfText(Uint8List bytes) {
    try {
      final latin = latin1.decode(bytes, allowInvalid: true);
      final extracted = StringBuffer();

      // Find every `stream ... endstream` block in the PDF
      int searchPos = 0;
      while (searchPos < latin.length) {
        final streamIdx = latin.indexOf('stream', searchPos);
        if (streamIdx < 0) break;

        // Inspect dictionary right before `stream` to see if FlateDecode is used
        final dictStart = (streamIdx - 320).clamp(0, streamIdx);
        final dictSnippet = latin.substring(dictStart, streamIdx);

        int dataStart = streamIdx + 6;
        if (dataStart < bytes.length && bytes[dataStart] == 0x0D) dataStart++;
        if (dataStart < bytes.length && bytes[dataStart] == 0x0A) dataStart++;

        final endIdx = latin.indexOf('endstream', dataStart);
        if (endIdx < 0) break;
        searchPos = endIdx + 9;

        int dataEnd = endIdx;
        while (dataEnd > dataStart &&
            (bytes[dataEnd - 1] == 0x0A || bytes[dataEnd - 1] == 0x0D)) {
          dataEnd--;
        }
        if (dataEnd <= dataStart) continue;

        final rawSlice = bytes.sublist(dataStart, dataEnd);
        String? content;
        final isFlate = dictSnippet.contains('/FlateDecode');
        final isImage = dictSnippet.contains('/Subtype /Image') ||
            dictSnippet.contains('/Subtype/Image');
        if (isImage) continue;

        if (isFlate) {
          try {
            final decompressed = zlib.decode(rawSlice);
            content = latin1.decode(decompressed, allowInvalid: true);
          } catch (_) {
            // Try raw deflate fallback
            try {
              final decompressed = ZLibCodec(raw: true).decode(rawSlice);
              content = latin1.decode(decompressed, allowInvalid: true);
            } catch (_) {
              continue;
            }
          }
        } else {
          content = latin1.decode(rawSlice, allowInvalid: true);
        }

        if (content.contains('Tj') || content.contains('TJ')) {
          final pageText = _parsePdfTextOperators(content);
          if (pageText.isNotEmpty) {
            extracted.writeln(pageText);
          }
        }
      }

      return _normalizeWhitespace(extracted.toString());
    } catch (_) {
      return '';
    }
  }

  static String _parsePdfTextOperators(String stream) {
    final out = StringBuffer();
    // Match `(...) Tj`, `(...) '`, `[...] TJ`, `<hex> Tj`
    final tokenRe = RegExp(
      r'(\((?:\\.|[^\\)])*\)\s*(?:Tj|\x27|")|\[(?:[^\[\]]|\((?:\\.|[^\\)])*\))*\]\s*TJ|<[0-9A-Fa-f\s]+>\s*Tj|\bT\*|\bTd\b|\bTD\b|\bET\b)',
      dotAll: true,
    );

    for (final m in tokenRe.allMatches(stream)) {
      final tok = m.group(0) ?? '';
      if (tok == 'T*' || tok == 'ET') {
        out.write('\n');
        continue;
      }
      if (tok == 'Td' || tok == 'TD') {
        out.write(' ');
        continue;
      }
      if (tok.endsWith('TJ')) {
        final inner = tok.substring(1, tok.lastIndexOf(']'));
        final partRe = RegExp(r'\((?:\\.|[^\\)])*\)|<[0-9A-Fa-f\s]+>|-?\d+(?:\.\d+)?');
        for (final pm in partRe.allMatches(inner)) {
          final p = pm.group(0) ?? '';
          if (p.startsWith('(') && p.endsWith(')')) {
            out.write(_unescapePdfLiteral(p.substring(1, p.length - 1)));
          } else if (p.startsWith('<') && p.endsWith('>')) {
            out.write(_decodePdfHex(p.substring(1, p.length - 1)));
          } else {
            final kern = double.tryParse(p);
            if (kern != null && kern < -120) {
              out.write(' ');
            }
          }
        }
      } else if (tok.startsWith('(')) {
        final closeIdx = tok.lastIndexOf(')');
        if (closeIdx > 0) {
          out.write(_unescapePdfLiteral(tok.substring(1, closeIdx)));
          if (tok.endsWith("'") || tok.endsWith('"')) {
            out.write('\n');
          }
        }
      } else if (tok.startsWith('<')) {
        final closeIdx = tok.indexOf('>');
        if (closeIdx > 0) {
          out.write(_decodePdfHex(tok.substring(1, closeIdx)));
        }
      }
    }
    return out.toString();
  }

  static String _unescapePdfLiteral(String s) {
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == r'\' && i + 1 < s.length) {
        final next = s[++i];
        switch (next) {
          case 'n':
            buf.write('\n');
            break;
          case 'r':
            buf.write('\r');
            break;
          case 't':
            buf.write('\t');
            break;
          case 'b':
          case 'f':
            break;
          case '(':
          case ')':
          case r'\':
            buf.write(next);
            break;
          default:
            // Octal escape \ddd
            if (next.codeUnitAt(0) >= 48 && next.codeUnitAt(0) <= 55) {
              String oct = next;
              for (int k = 0; k < 2 && i + 1 < s.length; k++) {
                final c = s.codeUnitAt(i + 1);
                if (c >= 48 && c <= 55) {
                  oct += s[++i];
                } else {
                  break;
                }
              }
              final code = int.tryParse(oct, radix: 8);
              if (code != null && code >= 32) {
                buf.writeCharCode(code);
              }
            } else {
              buf.write(next);
            }
        }
      } else {
        buf.write(ch);
      }
    }
    return buf.toString();
  }

  static String _decodePdfHex(String hexRaw) {
    final hex = hexRaw.replaceAll(RegExp(r'\s+'), '');
    if (hex.length < 2) return '';
    final bytes = <int>[];
    for (int i = 0; i + 1 < hex.length; i += 2) {
      final b = int.tryParse(hex.substring(i, i + 2), radix: 16);
      if (b != null) bytes.add(b);
    }
    if (bytes.isEmpty) return '';
    // UTF-16BE BOM or even-length null-padded ASCII UTF-16BE
    if (bytes.length >= 2 &&
        ((bytes[0] == 0xFE && bytes[1] == 0xFF) ||
            (bytes.length.isEven && bytes[0] == 0x00 && bytes[1] >= 0x20))) {
      final start = (bytes[0] == 0xFE && bytes[1] == 0xFF) ? 2 : 0;
      final buf = StringBuffer();
      for (int i = start; i + 1 < bytes.length; i += 2) {
        final code = (bytes[i] << 8) | bytes[i + 1];
        if (code >= 32 || code == 10 || code == 13 || code == 9) {
          buf.writeCharCode(code);
        }
      }
      return buf.toString();
    }
    return latin1.decode(bytes, allowInvalid: true);
  }

  // ---------------------------------------------------------------------------
  // 3. LEGACY .DOC & .RTF FALLBACK EXTRACTORS
  // ---------------------------------------------------------------------------

  static String _extractLegacyDoc(Uint8List bytes) {
    // Extract readable UTF-16LE runs first (Word 97-2003 stores Unicode text in UTF-16LE)
    final runs = <String>[];
    final cur = StringBuffer();
    for (int i = 0; i + 1 < bytes.length; i += 2) {
      final code = bytes[i] | (bytes[i + 1] << 8);
      final printable = (code >= 32 && code <= 126) ||
          code == 10 ||
          code == 13 ||
          code == 9;
      if (printable) {
        cur.writeCharCode(code);
      } else {
        final s = cur.toString().trim();
        if (s.length >= 16 && RegExp(r'[a-zA-Z]{3,}').hasMatch(s)) {
          runs.add(s);
        }
        cur.clear();
      }
    }
    final tail = cur.toString().trim();
    if (tail.length >= 16 && RegExp(r'[a-zA-Z]{3,}').hasMatch(tail)) {
      runs.add(tail);
    }
    if (runs.isNotEmpty) {
      return _normalizeWhitespace(runs.join('\n'));
    }

    // Fallback: printable ASCII runs
    final ascii = latin1.decode(bytes, allowInvalid: true);
    final matches = RegExp(r'[A-Za-z0-9 ,.;:!?()\-/"\x27]{20,}')
        .allMatches(ascii)
        .map((m) => m.group(0)!.trim())
        .where((s) => !s.contains('Microsoft Word') && !s.contains('Root Entry'))
        .toList();
    return _normalizeWhitespace(matches.join('\n'));
  }

  static String _extractRtf(Uint8List bytes) {
    final raw = latin1.decode(bytes, allowInvalid: true);
    final cleaned = raw
        .replaceAll(RegExp(r'\\par\b'), '\n')
        .replaceAll(RegExp(r'\\[a-z]+\d*\s?'), '')
        .replaceAll('{', '')
        .replaceAll('}', '');
    return _normalizeWhitespace(cleaned);
  }

  static String _normalizeWhitespace(String raw) {
    return raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  /// Returns `true` if [text] looks like genuine human-readable document text
  /// rather than CID/Type0 binary glyph gibberish from modern subsetted PDFs.
  static bool looksLikeReadableText(String text) {
    final trimmed = text.trim();
    if (trimmed.length < 16) return false;
    // Non-space-delimited scripts (Chinese, Japanese, Korean, Thai)
    final cjkThaiCount = RegExp(
      r'[\u4E00-\u9FFF\u3040-\u30FF\uAC00-\uD7AF\u0E00-\u0E7F]',
    ).allMatches(trimmed).length;
    if (cjkThaiCount >= 10) return true;

    final words = RegExp(
      r'[A-Za-z\u0600-\u06FF]{2,}',
    ).allMatches(trimmed).length;
    if (words < 4) return false;
    final readableChars = RegExp(
      r'[A-Za-z0-9\s.,;:!?()\-/"\x27\u0600-\u06FF\u4E00-\u9FFF\u3040-\u30FF\uAC00-\uD7AF\u0E00-\u0E7F\u3000-\u303F]',
    ).allMatches(trimmed).length;
    return (readableChars / trimmed.length) >= 0.58;
  }
}
