import 'package:cloudex/models/cloud_file.dart';
import 'package:cloudex/models/storage_overview.dart';
import 'package:flutter_test/flutter_test.dart';

CloudFile _file({
  required String name,
  required String path,
  required String mime,
  required int size,
  bool isVault = false,
  bool isDeleted = false,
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
  );
}

void main() {
  test('counts active non-vault files once in disjoint categories', () {
    final files = [
      _file(name: 'photo.jpg', path: 'photo.jpg', mime: 'image/jpeg', size: 10),
      _file(name: 'clip.mp4', path: 'clip.mp4', mime: 'video/mp4', size: 20),
      _file(name: 'song.mp3', path: 'song.mp3', mime: 'audio/mpeg', size: 30),
      _file(
          name: 'report.pdf',
          path: 'report.pdf',
          mime: 'application/pdf',
          size: 40),
      _file(
          name: 'bundle.zip',
          path: 'bundle.zip',
          mime: 'application/zip',
          size: 50),
      _file(
          name: 'app.apk',
          path: 'app.apk',
          mime: 'application/vnd.android.package-archive',
          size: 60),
      _file(
          name: 'notes.bin',
          path: 'notes.bin',
          mime: 'application/octet-stream',
          size: 70),
      _file(
          name: 'cover.jpg',
          path: 'music/covers/cover.jpg',
          mime: 'image/jpeg',
          size: 80),
      _file(
          name: 'private.pdf',
          path: 'vault/private.pdf',
          mime: 'application/pdf',
          size: 90,
          isVault: true),
      _file(
          name: 'deleted.txt',
          path: 'deleted.txt',
          mime: 'text/plain',
          size: 100,
          isDeleted: true),
    ];

    final result = StorageOverview.fromFiles(files);

    expect(result.fileCount, 8);
    expect(result.totalBytes, 360);
    expect(result.photoBytes, 10);
    expect(result.videoBytes, 20);
    expect(result.audioBytes, 30);
    expect(result.documentBytes, 40);
    expect(result.archiveBytes, 50);
    expect(result.apkBytes, 60);
    expect(result.otherBytes, 150); // unknown file + internal cover
    expect(
      result.photoBytes +
          result.videoBytes +
          result.audioBytes +
          result.documentBytes +
          result.archiveBytes +
          result.apkBytes +
          result.otherBytes,
      result.totalBytes,
    );
  });

  test('formats binary units consistently', () {
    expect(StorageOverview.formatBytes(0), '0 B');
    expect(StorageOverview.formatBytes(1024), '1.0 KB');
    expect(StorageOverview.formatBytes(1024 * 1024), '1.0 MB');
  });
}
