import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/models/cloud_file.dart';
import 'package:cloudex/models/media_metadata.dart';
import 'package:cloudex/services/cloud_op_queue.dart';
import 'package:cloudex/services/cloud_state.dart';
import 'package:cloudex/services/hf_service.dart';

CloudFile _createFile({
  required String name,
  required String path,
  required String mime,
  required int size,
  bool isVault = false,
  bool isDeleted = false,
  DateTime? deletedAt,
}) {
  final now = DateTime.utc(2026, 1, 1);
  return CloudFile(
    id: name,
    filename: name,
    path: path,
    mimeType: mime,
    extension: name.contains('.') ? name.split('.').last : '',
    size: size,
    downloadUrl: '',
    createdAt: now,
    modifiedAt: now,
    isVault: isVault,
    isDeleted: isDeleted,
    deletedAt: deletedAt,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CloudFile Extensions & Attributes', () {
    test('isCode identifies common development source files', () {
      final dartFile = _createFile(name: 'main.dart', path: 'lib/main.dart', mime: 'text/plain', size: 100);
      final pyFile = _createFile(name: 'script.py', path: 'script.py', mime: 'text/x-python', size: 120);
      final jsonFile = _createFile(name: 'config.json', path: 'config.json', mime: 'application/json', size: 50);
      final imageFile = _createFile(name: 'pic.png', path: 'pic.png', mime: 'image/png', size: 500);

      expect(dartFile.isCode, isTrue);
      expect(pyFile.isCode, isTrue);
      expect(jsonFile.isCode, isTrue);
      expect(imageFile.isCode, isFalse);
    });

    test('Trash filtering accurately distinguishes active vs deleted files', () {
      final activeFile = _createFile(name: 'photo.jpg', path: 'photos/photo.jpg', mime: 'image/jpeg', size: 1000);
      final trashedFile = _createFile(
        name: 'old_doc.pdf',
        path: 'docs/old_doc.pdf',
        mime: 'application/pdf',
        size: 500,
        isDeleted: true,
        deletedAt: DateTime.now().subtract(const Duration(days: 2)),
      );

      final allFiles = [activeFile, trashedFile];
      final trashList = allFiles.where((f) => f.isDeleted).toList();
      final activeList = allFiles.where((f) => !f.isDeleted).toList();

      expect(trashList.length, equals(1));
      expect(trashList.first.filename, equals('old_doc.pdf'));
      expect(activeList.length, equals(1));
      expect(activeList.first.filename, equals('photo.jpg'));
    });

    test('Vault files are distinguished from standard files', () {
      final normal = _createFile(name: 'song.mp3', path: 'music/song.mp3', mime: 'audio/mpeg', size: 3000);
      final vault = _createFile(
        name: 'secret.enc',
        path: 'vault/secret.enc',
        mime: 'application/octet-stream',
        size: 1024,
        isVault: true,
      );

      expect(normal.isVault, isFalse);
      expect(vault.isVault, isTrue);
    });

    test('Duplicate HF oid across paths gets unique path-based IDs', () {
      final a = CloudFile.fromHfTree(
        {'path': 'Photos/dup.jpg', 'oid': 'same_sha1_oid', 'size': 1234},
        'user/repo',
      );
      final b = CloudFile.fromHfTree(
        {'path': 'folders/Work/dup.jpg', 'oid': 'same_sha1_oid', 'size': 1234},
        'user/repo',
      );
      final v = CloudFile.fromHfTree(
        {'path': 'vault/folders/Work/dup.jpg', 'oid': 'same_sha1_oid', 'size': 1234},
        'user/repo',
      );

      expect(a.id, isNot(equals(b.id)));
      expect(a.id, isNot(equals(v.id)));
      expect(b.id, isNot(equals(v.id)));
      expect(v.isVault, isTrue);
      expect(v.folderName, equals('Work'));
    });

    test('HfService.classifyPath preserves Private Vault folder hierarchy', () {
      expect(
        HfService.classifyPath('secret.jpg', folder: 'ID Cards', isVault: true),
        equals('vault/folders/ID_Cards/secret.jpg'),
      );
      expect(
        HfService.classifyPath('secret.jpg', isVault: true),
        equals('vault/secret.jpg'),
      );
      expect(
        HfService.classifyPath('trip.jpg', folder: 'Travel', isVault: false),
        equals('folders/Travel/trip.jpg'),
      );
    });

    test('CloudFile.displaySourceLabel & MediaMetadataRecord preserve origin info', () {
      final phoneFile = _createFile(name: 'a.jpg', path: 'Photos/a.jpg', mime: 'image/jpeg', size: 10)
          .copyWith(sourceDevice: 'Phone · Pixel 8');
      final ytFile = _createFile(name: 'v.mp4', path: 'Videos/v.mp4', mime: 'video/mp4', size: 20)
          .copyWith(sourceDevice: 'YouTube Link');
      final legacyFile = _createFile(name: 'b.pdf', path: 'Documents/b.pdf', mime: 'application/pdf', size: 30);

      expect(phoneFile.displaySourceLabel, equals('Phone · Pixel 8'));
      expect(ytFile.displaySourceLabel, equals('YouTube Link'));
      expect(legacyFile.displaySourceLabel, equals('Cloud Sync'));

      const meta = MediaMetadataRecord(
        mediaId: 'v.mp4',
        mediaType: 'video',
        fileName: 'v.mp4',
        storagePath: 'Videos/v.mp4',
        sourceDevice: 'YouTube Link',
      );
      final decoded = MediaMetadataRecord.fromJson(meta.toJson());
      expect(decoded.sourceDevice, equals('YouTube Link'));
    });

    test('Legacy oid recent open IDs survive upgrade to path-based IDs', () async {
      final remoteStyle = CloudFile.fromHfTree(
        {'path': 'Photos/holiday.jpg', 'oid': 'legacy_git_oid_123', 'size': 4096},
        'user/repo',
      );
      expect(remoteStyle.id, equals('Photos/holiday.jpg'));
      expect(remoteStyle.gitOid, equals('legacy_git_oid_123'));

      SharedPreferences.setMockInitialValues({
        'recent_opened_file_ids_v1': ['legacy_git_oid_123'],
        'cdx_cloud_files_cache_v1': jsonEncode([
          CloudFile(
            id: 'legacy_git_oid_123',
            filename: 'holiday.jpg',
            path: 'Photos/holiday.jpg',
            mimeType: 'image/jpeg',
            extension: 'jpg',
            size: 4096,
            downloadUrl: 'https://huggingface.co/datasets/user/repo/resolve/main/Photos/holiday.jpg',
            createdAt: DateTime.utc(2026, 12, 1),
            modifiedAt: DateTime.utc(2026, 12, 1),
          ).toJson(),
        ]),
      });

      final state = CloudState();
      await state.init(syncRemote: false);
      expect(state.allFiles.length, equals(1));
      expect(state.allFiles.first.id, equals('Photos/holiday.jpg'));
      expect(state.allFiles.first.gitOid, equals('legacy_git_oid_123'));
      expect(state.recentlyOpenedFiles.length, equals(1));
      expect(state.recentlyOpenedFiles.first.filename, equals('holiday.jpg'));
    });

    test('CloudOpQueue.encodeHfPath encodes special chars and resolveReadableUrl falls back to source while move is pending', () async {
      expect(
        CloudOpQueue.encodeHfPath('folders/My #1 Folder/clip?v=2%.mp4'),
        equals('folders/My%20%231%20Folder/clip%3Fv%3D2%25.mp4'),
      );

      SharedPreferences.setMockInitialValues({});
      await CloudOpQueue.instance.enqueue(
        PendingCloudOp(
          id: 'test_pending_move_1',
          type: CloudMutationType.move,
          sourceRepo: 'u/main',
          targetRepo: 'u/main',
          oldPath: 'Videos/my #1 clip.mp4',
          newPath: 'folders/Trips/my #1 clip.mp4',
          commitMessage: 'Move clip',
          filename: 'my #1 clip.mp4',
          isVaultTarget: false,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
        token: '',
      );

      final pendingNewUrl =
          'https://huggingface.co/datasets/u/main/resolve/main/${CloudOpQueue.encodeHfPath('folders/Trips/my #1 clip.mp4')}';
      final resolved = CloudOpQueue.instance.resolveReadableUrl(pendingNewUrl);
      expect(
        resolved,
        equals(
          'https://huggingface.co/datasets/u/main/resolve/main/Videos/my%20%231%20clip.mp4',
        ),
      );
    });
  });
}

