import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/models/cloud_file.dart';
import 'package:cloudex/services/cloud_index_db_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CloudIndexDbService & Cloud-Synced Trash/Favorites', () {
    test('round-trips .trash_index.json and drops expired >30 day items', () {
      final now = DateTime.now();
      final activeDeleted = CloudFile(
        id: 'videos/a.mp4',
        filename: 'a.mp4',
        path: 'videos/a.mp4',
        mimeType: 'video/mp4',
        extension: 'mp4',
        size: 1024,
        downloadUrl: 'https://huggingface.co/datasets/u/r/resolve/main/videos/a.mp4',
        isDeleted: true,
        deletedAt: now.subtract(const Duration(days: 2)),
        createdAt: now,
        modifiedAt: now,
      );
      final expiredDeleted = CloudFile(
        id: 'videos/old.mp4',
        filename: 'old.mp4',
        path: 'videos/old.mp4',
        mimeType: 'video/mp4',
        extension: 'mp4',
        size: 2048,
        downloadUrl: 'https://huggingface.co/datasets/u/r/resolve/main/videos/old.mp4',
        isDeleted: true,
        deletedAt: now.subtract(const Duration(days: 35)),
        createdAt: now,
        modifiedAt: now,
      );

      final encoded =
          CloudIndexDbService.encodeTrashIndex([activeDeleted, expiredDeleted]);
      final decoded = CloudIndexDbService.decodeTrashIndex(encoded);
      expect(decoded.length, 1);
      expect(decoded.first.path, 'videos/a.mp4');
      expect(decoded.first.isDeleted, isTrue);
    });

    test('round-trips .favorites_index.json deterministically', () {
      final encoded = CloudIndexDbService.encodeFavoritesIndex({
        'g::videos/b.mp4',
        'g::photos/a.jpg',
      });
      final decoded = CloudIndexDbService.decodeFavoritesIndex(encoded);
      expect(decoded, {'g::videos/b.mp4', 'g::photos/a.jpg'});
    });

    test('stores 2,500+ files without 1,500-item truncation and paginates LIMIT 100', () async {
      final now = DateTime.now();
      final files = List<CloudFile>.generate(2500, (i) {
        final ts = now.subtract(Duration(seconds: i));
        return CloudFile(
          id: 'videos/clip_$i.mp4',
          filename: 'clip_$i.mp4',
          path: 'videos/clip_$i.mp4',
          mimeType: 'video/mp4',
          extension: 'mp4',
          size: 500 + i,
          downloadUrl: 'https://example.com/clip_$i.mp4',
          createdAt: ts,
          modifiedAt: ts,
        );
      });

      await CloudIndexDbService.instance.saveSnapshot(
        repoId: 'test/large_repo',
        files: files,
      );
      final all = await CloudIndexDbService.instance.loadAllForRepo('test/large_repo');
      expect(all.length, 2500);

      final page1 = await CloudIndexDbService.instance.queryPage(
        repoId: 'test/large_repo',
        limit: 100,
        offset: 0,
      );
      final page25 = await CloudIndexDbService.instance.queryPage(
        repoId: 'test/large_repo',
        limit: 100,
        offset: 2400,
      );
      expect(page1.length, 100);
      expect(page25.length, 100);
      expect(page1.first.path, 'videos/clip_0.mp4');
      expect(page25.last.path, 'videos/clip_2499.mp4');
    });
  });
}
