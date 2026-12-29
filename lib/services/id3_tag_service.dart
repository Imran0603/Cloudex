import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

/// Pure-Dart ID3v2.3 Metadata Service
/// Embeds Cover Art (APIC), Lyrics (USLT), Title (TIT2), Artist (TPE1), and Album (TALB)
/// directly into MP3 audio files.
class Id3TagService {
  /// Embeds song metadata, lyrics, and album cover directly into an MP3 file
  static Future<File> embedMetadata({
    required File mp3File,
    required String title,
    String artist = 'Bytex Music Studio',
    String album = 'Bytex Cloud Lossless',
    String? lyricsText,
    String? enhancedLrc,
    String? lyricsFxYaml,
    File? coverImageFile,
    Uint8List? coverImageBytes,
  }) async {
    try {
      if (!await mp3File.exists()) return mp3File;

      final originalBytes = await mp3File.readAsBytes();
      if (originalBytes.length < 10) return mp3File;

      // 1. Identify and strip any existing ID3v2 tag
      int audioStartIndex = 0;
      if (originalBytes[0] == 0x49 &&
          originalBytes[1] == 0x44 &&
          originalBytes[2] == 0x33) {
        // 'ID3' header present
        final tagSize = ((originalBytes[6] & 0x7F) << 21) |
            ((originalBytes[7] & 0x7F) << 14) |
            ((originalBytes[8] & 0x7F) << 7) |
            (originalBytes[9] & 0x7F);
        audioStartIndex = 10 + tagSize;
        if (audioStartIndex > originalBytes.length) {
          audioStartIndex = 0;
        }
      }

      final audioBytes = originalBytes.sublist(audioStartIndex);

      // 2. Build ID3v2.3 frames
      final framesBytes = BytesBuilder();

      // TIT2: Title
      if (title.isNotEmpty) {
        framesBytes.add(_buildTextFrame('TIT2', title));
      }

      // TPE1: Artist
      if (artist.isNotEmpty) {
        framesBytes.add(_buildTextFrame('TPE1', artist));
      }

      // TALB: Album
      if (album.isNotEmpty) {
        framesBytes.add(_buildTextFrame('TALB', album));
      }

      // USLT: Standard Lyrics (Readable by universal players)
      if (lyricsText != null && lyricsText.trim().isNotEmpty) {
        framesBytes.add(_buildLyricsFrame(lyricsText.trim()));
      }

      // TXXX: Enhanced LRC (Word-level timestamps)
      if (enhancedLrc != null && enhancedLrc.trim().isNotEmpty) {
        framesBytes.add(_buildTxxxFrame('ENHANCED_LYRICS', enhancedLrc.trim()));
      }

      // TXXX: Bytex Lyrics FX & Animation YAML/JSON
      if (lyricsFxYaml != null && lyricsFxYaml.trim().isNotEmpty) {
        framesBytes
            .add(_buildTxxxFrame('BYTEX_LYRICS_FX', lyricsFxYaml.trim()));
      }

      // APIC: Album Art / Cover Picture
      Uint8List? imageBytes = coverImageBytes;
      if (imageBytes == null &&
          coverImageFile != null &&
          await coverImageFile.exists()) {
        imageBytes = await coverImageFile.readAsBytes();
      }

      if (imageBytes != null && imageBytes.isNotEmpty) {
        // Detect MIME type (PNG or JPEG)
        String mime = 'image/jpeg';
        if (imageBytes.length > 4 &&
            imageBytes[0] == 0x89 &&
            imageBytes[1] == 0x50 &&
            imageBytes[2] == 0x4E &&
            imageBytes[3] == 0x47) {
          mime = 'image/png';
        }
        framesBytes.add(_buildApicFrame(imageBytes, mime));
      }

      final frames = framesBytes.toBytes();
      if (frames.isEmpty) return mp3File;

      // 3. Build ID3v2.3 Header (10 bytes)
      final header = Uint8List(10);
      header[0] = 0x49; // 'I'
      header[1] = 0x44; // 'D'
      header[2] = 0x33; // '3'
      header[3] = 0x03; // Major version: 3 (ID3v2.3.0)
      header[4] = 0x00; // Revision: 0
      header[5] = 0x00; // Flags

      // Syncsafe size for header (excluding 10-byte header itself)
      final tagLen = frames.length;
      header[6] = (tagLen >> 21) & 0x7F;
      header[7] = (tagLen >> 14) & 0x7F;
      header[8] = (tagLen >> 7) & 0x7F;
      header[9] = tagLen & 0x7F;

      // 4. Combine: Header + Frames + Pure MP3 Audio data
      final output = BytesBuilder(copy: false);
      output.add(header);
      output.add(frames);
      output.add(audioBytes);

      await mp3File.writeAsBytes(output.toBytes(), flush: true);
      debugPrint(
          'Id3TagService: Successfully embedded tags into ${mp3File.path} (Lyrics: ${lyricsText != null}, Cover: ${imageBytes != null})');
      return mp3File;
    } catch (e) {
      debugPrint('Id3TagService error embedding metadata: $e');
      return mp3File;
    }
  }

  /// Helper to build a standard text frame (UTF-8 encoding = 0x03)
  static Uint8List _buildTextFrame(String frameId, String text) {
    final textBytes = utf8.encode(text);
    final bodyLen = 1 + textBytes.length; // 1 byte encoding + text bytes

    final frame = BytesBuilder();
    // 4 bytes ID
    frame.add(ascii.encode(frameId));
    // 4 bytes length in big-endian
    frame.add([
      (bodyLen >> 24) & 0xFF,
      (bodyLen >> 16) & 0xFF,
      (bodyLen >> 8) & 0xFF,
      bodyLen & 0xFF,
    ]);
    // 2 bytes flags
    frame.add([0x00, 0x00]);
    // Body: 0x03 = UTF-8 encoding
    frame.addByte(0x03);
    frame.add(textBytes);

    return frame.toBytes();
  }

  /// Helper to build USLT (Unsynchronized lyrics transcription) frame
  static Uint8List _buildLyricsFrame(String lyrics) {
    final lyricsBytes = utf8.encode(lyrics);
    // USLT body: 1 byte encoding (0x03) + 3 bytes lang ('eng') + 1 byte null descriptor (0x00) + lyrics
    final bodyLen = 1 + 3 + 1 + lyricsBytes.length;

    final frame = BytesBuilder();
    frame.add(ascii.encode('USLT'));
    frame.add([
      (bodyLen >> 24) & 0xFF,
      (bodyLen >> 16) & 0xFF,
      (bodyLen >> 8) & 0xFF,
      bodyLen & 0xFF,
    ]);
    frame.add([0x00, 0x00]); // Flags

    frame.addByte(0x03); // UTF-8
    frame.add(ascii.encode('eng')); // Language
    frame.addByte(0x00); // Empty content descriptor null-terminator
    frame.add(lyricsBytes);

    return frame.toBytes();
  }

  /// Helper to build APIC (Attached picture / Cover art) frame
  static Uint8List _buildApicFrame(Uint8List imageBytes, String mimeType) {
    final mimeAscii = ascii.encode(mimeType);
    // APIC body: 1 byte encoding (0x00 = ISO-8859-1 for mime) + mime + 0x00 (null) + 1 byte picture type (0x03 = front cover) + 0x00 (description null) + image bytes
    final bodyLen = 1 + mimeAscii.length + 1 + 1 + 1 + imageBytes.length;

    final frame = BytesBuilder();
    frame.add(ascii.encode('APIC'));
    frame.add([
      (bodyLen >> 24) & 0xFF,
      (bodyLen >> 16) & 0xFF,
      (bodyLen >> 8) & 0xFF,
      bodyLen & 0xFF,
    ]);
    frame.add([0x00, 0x00]); // Flags

    frame.addByte(0x00); // ISO-8859-1 encoding for MIME and description
    frame.add(mimeAscii);
    frame.addByte(0x00); // Null terminator for MIME
    frame.addByte(0x03); // Picture type: Cover (front)
    frame.addByte(0x00); // Description: empty (null terminator)
    frame.add(imageBytes);

    return frame.toBytes();
  }

  /// Helper to build TXXX (User-defined text information) frame
  /// Allows embedding custom structured data like Enhanced LRC and Lyric FX YAML
  static Uint8List _buildTxxxFrame(String description, String value) {
    final descBytes = utf8.encode(description);
    final valBytes = utf8.encode(value);
    // TXXX body: 1 byte encoding (0x03 = UTF-8) + desc + 0x00 (null terminator) + value
    final bodyLen = 1 + descBytes.length + 1 + valBytes.length;

    final frame = BytesBuilder();
    frame.add(ascii.encode('TXXX'));
    frame.add([
      (bodyLen >> 24) & 0xFF,
      (bodyLen >> 16) & 0xFF,
      (bodyLen >> 8) & 0xFF,
      bodyLen & 0xFF,
    ]);
    frame.add([0x00, 0x00]); // Flags
    frame.addByte(0x03); // UTF-8 encoding
    frame.add(descBytes);
    frame.addByte(0x00); // Null terminator between description and value
    frame.add(valBytes);

    return frame.toBytes();
  }
}
