import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/models/cloud_file.dart';
import 'package:cloudex/services/hf_virtual_catalog_service.dart';

void main() {
  group('HfVirtualCatalogService (100% Hugging Face Virtual File System)', () {
    test('routes file types cleanly into storage/{photos,videos,audio,documents,other}', () {
      expect(
        HfVirtualCatalogService.storageFolderForFile(mimeType: 'image/jpeg', extension: 'jpg'),
        'storage/photos',
      );
      expect(
        HfVirtualCatalogService.storageFolderForFile(mimeType: 'video/mp4', extension: 'mp4'),
        'storage/videos',
      );
      expect(
        HfVirtualCatalogService.storageFolderForFile(mimeType: 'audio/mpeg', extension: 'mp3'),
        'storage/audio',
      );
      expect(
        HfVirtualCatalogService.storageFolderForFile(mimeType: 'application/pdf', extension: 'pdf'),
        'storage/documents',
      );
      expect(
        HfVirtualCatalogService.storageFolderForFile(mimeType: 'application/octet-stream', extension: 'bin'),
        'storage/other',
      );
    });

    test('gzip catalog round-trips 5,000 files compactly with active, trash, and favorite flags', () {
      final now = DateTime.now();
      final entries = List<CloudFile>.generate(5000, (i) {
        final isDel = i % 50 == 0;
        final isFav = i % 25 == 1;
        return CloudFile(
          id: 'storage/videos/v_$i.mp4',
          filename: 'v_$i.mp4',
          path: 'storage/videos/v_$i.mp4',
          mimeType: 'video/mp4',
          extension: 'mp4',
          size: 1024 * (i + 1),
          downloadUrl: 'https://huggingface.co/datasets/u/r/resolve/main/storage/videos/v_$i.mp4',
          isDeleted: isDel,
          deletedAt: isDel ? now.subtract(const Duration(days: 1)) : null,
          isFavorite: isFav,
          createdAt: now.subtract(Duration(seconds: i)),
          modifiedAt: now.subtract(Duration(seconds: i)),
        );
      });

      final gzBytes = HfVirtualCatalogService.encodeCatalogGzip(entries);
      // 5,000 files compressed in gzip should be very compact (<250 KB)
      expect(gzBytes.length, lessThan(250 * 1024));

      final decoded = HfVirtualCatalogService.decodeCatalogGzip(gzBytes);
      expect(decoded.length, 5000);
      expect(decoded.where((f) => f.isDeleted).length, 100);
      expect(decoded.where((f) => f.isFavorite).length, 200);
    });

    test('protects physical blob until zero virtual references remain', () {
      final now = DateTime.now();
      final copyA = CloudFile(
        id: 'copyA',
        filename: 'video.mp4',
        path: 'storage/videos/123_video.mp4',
        mimeType: 'video/mp4',
        extension: 'mp4',
        size: 5000,
        downloadUrl: 'https://huggingface.co/datasets/u/r/resolve/main/storage/videos/123_video.mp4',
        createdAt: now,
        modifiedAt: now,
      );
      expect(
        HfVirtualCatalogService.canSafelyPurgePhysicalBlob(
          storagePath: 'storage/videos/123_video.mp4',
          remainingEntries: [copyA],
        ),
        isFalse,
      );
      expect(
        HfVirtualCatalogService.canSafelyPurgePhysicalBlob(
          storagePath: 'storage/videos/123_video.mp4',
          remainingEntries: const [],
        ),
        isTrue,
      );
    });
  });
}
