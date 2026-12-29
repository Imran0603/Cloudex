import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/models/cloud_file.dart';
import 'package:cloudex/services/file_date_ledger.dart';

CloudFile _file(String path, String sha, DateTime date) => CloudFile(
      id: path,
      filename: path.split('/').last,
      path: path,
      size: 10,
      mimeType: 'video/mp4',
      extension: 'mp4',
      sha256: sha,
      downloadUrl: 'https://x/$path',
      createdAt: date,
      modifiedAt: date,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('moved file keeps its original date via content identity', () async {
    SharedPreferences.setMockInitialValues({});
    final ledger = FileDateLedger.instance;
    await ledger.ensureLoaded();

    final old = DateTime(2025, 3, 2, 9);
    final sha = 'aabbccddeeff00112233445566778899';
    final before = [_file('Videos/a.mp4', sha, old)];
    ledger.applyTo(before);

    final movedNow = DateTime.now();
    final after = [_file('Albums/Trip/a.mp4', sha, movedNow)];
    ledger.applyTo(after);

    expect(after.first.createdAt, old);
    expect(after.first.modifiedAt, old);
  });

  test('camera style file names yield a capture date', () {
    expect(FileDateLedger.dateFromFilename('IMG_20240512_101530.jpg'),
        DateTime(2024, 5, 12, 12));
    expect(FileDateLedger.dateFromFilename('VID-20231231-WA0001.mp4'),
        DateTime(2023, 12, 31, 12));
    expect(FileDateLedger.dateFromFilename('holiday.mp4'), isNull);
  });
}
