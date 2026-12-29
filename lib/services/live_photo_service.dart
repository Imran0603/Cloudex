import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

/// Structured payload for sending a Live Photo (still image + motion video)
/// inside CloudeX Messages or viewing in CloudeX Cloud Media.
class CloudeXLivePhoto {
  final String photoPath;
  final String videoPath;
  final String label;

  const CloudeXLivePhoto({
    required this.photoPath,
    required this.videoPath,
    this.label = 'Live Photo',
  });

  Map<String, dynamic> toJson() => {
        'photoPath': photoPath,
        'videoPath': videoPath,
        'label': label,
      };

  factory CloudeXLivePhoto.fromJson(Map<String, dynamic> json) {
    return CloudeXLivePhoto(
      photoPath: json['photoPath']?.toString() ?? '',
      videoPath: json['videoPath']?.toString() ?? '',
      label: json['label']?.toString() ?? 'Live Photo',
    );
  }

  String encodeMessagePayload() => '[CDX_LIVE_PHOTO]${jsonEncode(toJson())}';

  static CloudeXLivePhoto? tryDecodePayload(String body) {
    const prefix = '[CDX_LIVE_PHOTO]';
    if (!body.startsWith(prefix)) return null;
    try {
      final decoded = jsonDecode(body.substring(prefix.length).trim());
      if (decoded is Map<String, dynamic>) {
        final lp = CloudeXLivePhoto.fromJson(decoded);
        if (lp.photoPath.isNotEmpty && lp.videoPath.isNotEmpty) return lp;
      }
    } catch (_) {}
    return null;
  }
}

/// Pure-Dart Motion Photo / Live Photo detector & MP4 trailer extractor.
/// Supports Android Motion Photos (Pixel MVIMG/MP.jpg, Samsung Motion Photo,
/// Xiaomi Dynamic Shots) as well as paired iPhone Live Photos (photo + .mov/.mp4).
class LivePhotoService {
  LivePhotoService._();

  /// Returns the byte offset of an embedded MP4 `ftyp` box inside a Motion Photo
  /// (after JPEG EOI / offset > 512), or `-1` if [bytes] is a regular static image.
  static int findEmbeddedMp4Offset(Uint8List bytes) {
    if (bytes.length < 1024) return -1;
    // Search for ASCII "ftyp" (0x66 0x74 0x79 0x70) preceded by a valid 32-bit BE box size (16..64).
    for (int i = 512; i <= bytes.length - 12; i++) {
      if (bytes[i] == 0x66 &&
          bytes[i + 1] == 0x74 &&
          bytes[i + 2] == 0x79 &&
          bytes[i + 3] == 0x70) {
        final boxStart = i - 4;
        if (boxStart < 0) continue;
        final boxSize = ((bytes[boxStart] & 0xFF) << 24) |
            ((bytes[boxStart + 1] & 0xFF) << 16) |
            ((bytes[boxStart + 2] & 0xFF) << 8) |
            (bytes[boxStart + 3] & 0xFF);
        if (boxSize >= 16 && boxSize <= 64 && boxStart + boxSize <= bytes.length) {
          return boxStart;
        }
      }
    }
    return -1;
  }

  /// Checks whether [bytes] contains an embedded Motion Photo MP4 video trailer.
  static bool isMotionPhotoBytes(Uint8List bytes) =>
      findEmbeddedMp4Offset(bytes) >= 0;

  /// If [imageFile] is an Android Motion Photo (JPEG with embedded MP4 trailer),
  /// extracts the playable MP4 video to cache and returns its [File].
  /// Returns `null` for standard static images.
  static Future<File?> extractMotionVideo(File imageFile) async {
    if (!await imageFile.exists()) return null;
    final bytes = await imageFile.readAsBytes();
    final mp4Offset = findEmbeddedMp4Offset(bytes);
    if (mp4Offset < 0) return null;

    final tempDir = await getTemporaryDirectory();
    final hash = sha1
        .convert(utf8.encode('${imageFile.path}:${bytes.length}:$mp4Offset'))
        .toString()
        .substring(0, 12);
    final outFile = File('${tempDir.path}/cloudex_live_$hash.mp4');
    if (!await outFile.exists() || await outFile.length() == 0) {
      await outFile.writeAsBytes(
        Uint8List.sublistView(bytes, mp4Offset),
        flush: true,
      );
    }
    return outFile;
  }
}
