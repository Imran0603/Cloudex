import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Result metadata returned after generating a CDXDELTA v1 binary patch.
class DeltaPatchBuildResult {
  final String fromSha256;
  final String targetSha256;
  final int oldSize;
  final int newSize;
  final int patchSize;
  final int matchedBytes;

  const DeltaPatchBuildResult({
    required this.fromSha256,
    required this.targetSha256,
    required this.oldSize,
    required this.newSize,
    required this.patchSize,
    required this.matchedBytes,
  });

  double get savingsRatio =>
      newSize <= 0 ? 0.0 : (1.0 - (patchSize / newSize)).clamp(0.0, 1.0);
}

class _ZipEntrySpan {
  final String name;
  final int offset;
  final int length;
  final int crc32;

  const _ZipEntrySpan({
    required this.name,
    required this.offset,
    required this.length,
    required this.crc32,
  });
}

class _PatchOp {
  final bool isCopy;
  final int oldOffset;
  final int newOffset;
  final int length;

  const _PatchOp.copy(this.oldOffset, this.length)
      : isCopy = true,
        newOffset = 0;

  const _PatchOp.insert(this.newOffset, this.length)
      : isCopy = false,
        oldOffset = 0;
}

/// Pure-Dart CDXDELTA v1 APK binary delta generator and verifier.
///
/// Format (inside a GZIP stream, big-endian):
/// - 8-byte magic: "CDXDLTA1"
/// - 4-byte uint32: targetSize
/// - Repeated operations until OP_EOF (0x00):
///   - 0x01 (OP_COPY):   uint32 oldOffset, uint32 length
///   - 0x02 (OP_INSERT): uint32 length, [length raw bytes]
///   - 0x00 (OP_EOF)
///
/// Reconstructs the target APK bit-for-bit (preserving APK Signature Scheme
/// v1/v2/v3/v4 and SHA-256 identity).
class ApkDeltaPatcher {
  static const List<int> magic = <int>[
    0x43, 0x44, 0x58, 0x44, 0x4C, 0x54, 0x41, 0x31, // "CDXDLTA1"
  ];
  static const int opEof = 0x00;
  static const int opCopy = 0x01;
  static const int opInsert = 0x02;

  static const int _blockSize = 4096;

  /// Compute lowercase hex SHA-256 of any file using streaming reads.
  static Future<String> computeFileSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }

  /// Generate a GZIP-compressed CDXDELTA v1 patch that transforms [oldFile]
  /// into [newFile] bit-for-bit.
  static Future<DeltaPatchBuildResult> generatePatch({
    required File oldFile,
    required File newFile,
    required File outPatchFile,
  }) async {
    final oldBytes = await oldFile.readAsBytes();
    final newBytes = await newFile.readAsBytes();

    final fromSha = sha256.convert(oldBytes).toString().toLowerCase();
    final targetSha = sha256.convert(newBytes).toString().toLowerCase();

    final ops = <_PatchOp>[];
    int matchedBytes = 0;

    // 1. Parse ZIP entries from both APKs (if valid ZIPs) for shift-invariant
    //    whole-file COPY matching (handles .so libraries & assets shifted by any offset).
    final oldSpans = _parseZipEntrySpans(oldBytes);
    final newSpans = _parseZipEntrySpans(newBytes);

    final oldByKey = <String, List<_ZipEntrySpan>>{};
    for (final span in oldSpans) {
      final key = '${span.name}|${span.crc32}|${span.length}';
      (oldByKey[key] ??= <_ZipEntrySpan>[]).add(span);
    }

    // Build fixed 4 KB block index of oldBytes for non-ZIP or modified regions.
    final blockIndex = <int, int>{};
    for (int off = 0; off + _blockSize <= oldBytes.length; off += _blockSize) {
      final h = _hashBlock(oldBytes, off, _blockSize);
      blockIndex.putIfAbsent(h, () => off);
    }

    void emitRangeWithBlockDiff(int start, int end) {
      int pos = start;
      int insertStart = start;

      void flushInsert(int upTo) {
        if (upTo > insertStart) {
          ops.add(_PatchOp.insert(insertStart, upTo - insertStart));
        }
      }

      while (pos + _blockSize <= end) {
        final h = _hashBlock(newBytes, pos, _blockSize);
        final candidate = blockIndex[h];
        if (candidate != null &&
            _regionsEqual(oldBytes, candidate, newBytes, pos, _blockSize)) {
          flushInsert(pos);
          // Greedily extend match forward
          int matchLen = _blockSize;
          while (pos + matchLen < end &&
              candidate + matchLen < oldBytes.length &&
              oldBytes[candidate + matchLen] == newBytes[pos + matchLen]) {
            matchLen++;
          }
          ops.add(_PatchOp.copy(candidate, matchLen));
          matchedBytes += matchLen;
          pos += matchLen;
          insertStart = pos;
        } else {
          pos += _blockSize;
        }
      }
      flushInsert(end);
    }

    int cursor = 0;
    for (final nSpan in newSpans) {
      if (nSpan.offset < cursor) continue;
      final key = '${nSpan.name}|${nSpan.crc32}|${nSpan.length}';
      final candidates = oldByKey[key];
      _ZipEntrySpan? exactMatch;
      if (candidates != null) {
        for (final c in candidates) {
          if (_regionsEqual(
              oldBytes, c.offset, newBytes, nSpan.offset, nSpan.length)) {
            exactMatch = c;
            break;
          }
        }
      }

      if (exactMatch != null) {
        if (nSpan.offset > cursor) {
          emitRangeWithBlockDiff(cursor, nSpan.offset);
        }
        ops.add(_PatchOp.copy(exactMatch.offset, exactMatch.length));
        matchedBytes += exactMatch.length;
        cursor = nSpan.offset + nSpan.length;
      }
    }

    if (cursor < newBytes.length) {
      emitRangeWithBlockDiff(cursor, newBytes.length);
    }

    // Coalesce adjacent COPY or INSERT ops to minimize instruction overhead.
    final compactOps = <_PatchOp>[];
    for (final op in ops) {
      if (op.length <= 0) continue;
      if (compactOps.isNotEmpty) {
        final prev = compactOps.last;
        if (prev.isCopy &&
            op.isCopy &&
            prev.oldOffset + prev.length == op.oldOffset) {
          compactOps[compactOps.length - 1] =
              _PatchOp.copy(prev.oldOffset, prev.length + op.length);
          continue;
        }
        if (!prev.isCopy &&
            !op.isCopy &&
            prev.newOffset + prev.length == op.newOffset) {
          compactOps[compactOps.length - 1] =
              _PatchOp.insert(prev.newOffset, prev.length + op.length);
          continue;
        }
      }
      compactOps.add(op);
    }

    // Write GZIP-compressed CDXDELTA v1 stream.
    final rawOut = BytesBuilder(copy: false);
    rawOut.add(magic);
    rawOut.add(_uint32Be(newBytes.length));

    for (final op in compactOps) {
      if (op.isCopy) {
        rawOut.addByte(opCopy);
        rawOut.add(_uint32Be(op.oldOffset));
        rawOut.add(_uint32Be(op.length));
      } else {
        rawOut.addByte(opInsert);
        rawOut.add(_uint32Be(op.length));
        rawOut.add(Uint8List.sublistView(
            newBytes, op.newOffset, op.newOffset + op.length));
      }
    }
    rawOut.addByte(opEof);

    final compressed = GZipCodec(level: 6).encode(rawOut.takeBytes());
    await outPatchFile.writeAsBytes(compressed, flush: true);

    return DeltaPatchBuildResult(
      fromSha256: fromSha,
      targetSha256: targetSha,
      oldSize: oldBytes.length,
      newSize: newBytes.length,
      patchSize: compressed.length,
      matchedBytes: matchedBytes,
    );
  }

  /// Pure-Dart patch applicator (used in unit tests and as fallback if native
  /// Kotlin patcher is unavailable). Verifies [expectedTargetSha256] when given.
  static Future<String> applyPatch({
    required File baseFile,
    required File patchFile,
    required File outputFile,
    String? expectedTargetSha256,
  }) async {
    final compressed = await patchFile.readAsBytes();
    final stream = Uint8List.fromList(GZipCodec().decode(compressed));

    if (stream.length < 12) {
      throw const FormatException('CDXDELTA patch too short.');
    }
    for (int i = 0; i < magic.length; i++) {
      if (stream[i] != magic[i]) {
        throw const FormatException('Invalid CDXDELTA magic header.');
      }
    }
    final expectedSize = _readUint32Be(stream, 8);
    int pos = 12;

    final baseRaf = await baseFile.open(mode: FileMode.read);
    final outSink = outputFile.openWrite();
    int totalWritten = 0;

    try {
      bool sawEof = false;
      while (pos < stream.length) {
        final op = stream[pos++];
        if (op == opEof) {
          sawEof = true;
          break;
        } else if (op == opCopy) {
          if (pos + 8 > stream.length) {
            throw const FormatException('Truncated OP_COPY in CDXDELTA.');
          }
          final oldOffset = _readUint32Be(stream, pos);
          final length = _readUint32Be(stream, pos + 4);
          pos += 8;

          await baseRaf.setPosition(oldOffset);
          int remaining = length;
          while (remaining > 0) {
            final toRead = remaining > 65536 ? 65536 : remaining;
            final chunk = await baseRaf.read(toRead);
            if (chunk.isEmpty) {
              throw const FormatException('OP_COPY exceeded base file bounds.');
            }
            outSink.add(chunk);
            remaining -= chunk.length;
            totalWritten += chunk.length;
          }
        } else if (op == opInsert) {
          if (pos + 4 > stream.length) {
            throw const FormatException('Truncated OP_INSERT in CDXDELTA.');
          }
          final length = _readUint32Be(stream, pos);
          pos += 4;
          if (pos + length > stream.length) {
            throw const FormatException('OP_INSERT payload truncated.');
          }
          outSink.add(Uint8List.sublistView(stream, pos, pos + length));
          pos += length;
          totalWritten += length;
        } else {
          throw FormatException('Unknown CDXDELTA opcode: $op');
        }
      }

      if (!sawEof) {
        throw const FormatException('Missing OP_EOF in CDXDELTA patch.');
      }
      await outSink.flush();
      await outSink.close();
    } catch (_) {
      await outSink.close();
      if (await outputFile.exists()) {
        await outputFile.delete();
      }
      rethrow;
    } finally {
      await baseRaf.close();
    }

    if (totalWritten != expectedSize) {
      if (await outputFile.exists()) {
        await outputFile.delete();
      }
      throw FormatException(
        'Reconstructed APK size mismatch: got $totalWritten, expected $expectedSize.',
      );
    }

    final actualSha = await computeFileSha256(outputFile);
    if (expectedTargetSha256 != null &&
        expectedTargetSha256.trim().isNotEmpty &&
        actualSha != expectedTargetSha256.trim().toLowerCase()) {
      if (await outputFile.exists()) {
        await outputFile.delete();
      }
      throw FormatException(
        'Reconstructed APK SHA-256 mismatch: got $actualSha, expected $expectedTargetSha256.',
      );
    }
    return actualSha;
  }

  /// Parse sorted local-file spans from a ZIP archive's Central Directory.
  /// Returns an empty list if [bytes] is not a standard ZIP archive.
  static List<_ZipEntrySpan> _parseZipEntrySpans(Uint8List bytes) {
    if (bytes.length < 22) return const [];

    // Locate End of Central Directory (EOCD: 0x06054b50) within last 65 KB + 22
    final minSearch = (bytes.length - 65557).clamp(0, bytes.length - 22);
    int eocdPos = -1;
    for (int i = bytes.length - 22; i >= minSearch; i--) {
      if (bytes[i] == 0x50 &&
          bytes[i + 1] == 0x4B &&
          bytes[i + 2] == 0x05 &&
          bytes[i + 3] == 0x06) {
        eocdPos = i;
        break;
      }
    }
    if (eocdPos < 0) return const [];

    final cdSize = _readUint32Le(bytes, eocdPos + 12);
    final cdOffset = _readUint32Le(bytes, eocdPos + 16);
    if (cdOffset + cdSize > bytes.length) return const [];

    final rawEntries = <({String name, int offset, int crc32})>[];
    int pos = cdOffset;
    final cdEnd = cdOffset + cdSize;
    while (pos + 46 <= cdEnd) {
      if (bytes[pos] != 0x50 ||
          bytes[pos + 1] != 0x4B ||
          bytes[pos + 2] != 0x01 ||
          bytes[pos + 3] != 0x02) {
        break;
      }
      final crc32 = _readUint32Le(bytes, pos + 16);
      final nameLen = _readUint16Le(bytes, pos + 28);
      final extraLen = _readUint16Le(bytes, pos + 30);
      final commentLen = _readUint16Le(bytes, pos + 32);
      final localOffset = _readUint32Le(bytes, pos + 42);
      if (pos + 46 + nameLen > cdEnd) break;
      final name = String.fromCharCodes(bytes, pos + 46, pos + 46 + nameLen);
      rawEntries.add((name: name, offset: localOffset, crc32: crc32));
      pos += 46 + nameLen + extraLen + commentLen;
    }

    if (rawEntries.isEmpty) return const [];
    rawEntries.sort((a, b) => a.offset.compareTo(b.offset));

    // Compute exact local span length up to the next entry (or cdOffset / signing block).
    final spans = <_ZipEntrySpan>[];
    for (int i = 0; i < rawEntries.length; i++) {
      final cur = rawEntries[i];
      final nextOffset = (i + 1 < rawEntries.length)
          ? rawEntries[i + 1].offset
          : cdOffset;
      final len = nextOffset - cur.offset;
      if (len > 0 && cur.offset + len <= bytes.length) {
        spans.add(_ZipEntrySpan(
          name: cur.name,
          offset: cur.offset,
          length: len,
          crc32: cur.crc32,
        ));
      }
    }
    return spans;
  }

  static int _hashBlock(Uint8List data, int offset, int length) {
    // 32-bit FNV-1a (fast, JS-safe for Flutter Web + native VM)
    int hash = 0x811c9dc5;
    final end = offset + length;
    for (int i = offset; i < end; i++) {
      hash ^= data[i];
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash;
  }

  static bool _regionsEqual(
    Uint8List a,
    int aOff,
    Uint8List b,
    int bOff,
    int len,
  ) {
    if (aOff + len > a.length || bOff + len > b.length) return false;
    for (int i = 0; i < len; i++) {
      if (a[aOff + i] != b[bOff + i]) return false;
    }
    return true;
  }

  static Uint8List _uint32Be(int value) {
    return Uint8List.fromList([
      (value >>> 24) & 0xFF,
      (value >>> 16) & 0xFF,
      (value >>> 8) & 0xFF,
      value & 0xFF,
    ]);
  }

  static int _readUint32Be(Uint8List b, int off) {
    return ((b[off] & 0xFF) << 24) |
        ((b[off + 1] & 0xFF) << 16) |
        ((b[off + 2] & 0xFF) << 8) |
        (b[off + 3] & 0xFF);
  }

  static int _readUint32Le(Uint8List b, int off) {
    return (b[off] & 0xFF) |
        ((b[off + 1] & 0xFF) << 8) |
        ((b[off + 2] & 0xFF) << 16) |
        ((b[off + 3] & 0xFF) << 24);
  }

  static int _readUint16Le(Uint8List b, int off) {
    return (b[off] & 0xFF) | ((b[off + 1] & 0xFF) << 8);
  }
}
