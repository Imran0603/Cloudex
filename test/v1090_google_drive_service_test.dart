import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/services/google_drive_service.dart';
import 'package:cloudex/services/social_media_download_service.dart';

void main() {
  test('GoogleDriveService parses folder, file, open?id, and Google Docs links', () {
    final folder = GoogleDriveService.parseLink(
      'https://drive.google.com/drive/folders/1AbCdEfGhIjKlMnOpQrStUvWxYz?usp=sharing',
    );
    expect(folder, isNotNull);
    expect(folder!.id, '1AbCdEfGhIjKlMnOpQrStUvWxYz');
    expect(folder.isDefinitelyFolder, isTrue);

    final file = GoogleDriveService.parseLink(
      'https://drive.google.com/file/d/9ZyXwVuTsRqPoNmLkJiHgFeDcBa/view?usp=drive_link',
    );
    expect(file, isNotNull);
    expect(file!.id, '9ZyXwVuTsRqPoNmLkJiHgFeDcBa');
    expect(file.isDefinitelyFile, isTrue);
    expect(
      GoogleDriveService.buildDirectDownloadUrl(file.id),
      'https://drive.usercontent.google.com/download?id=9ZyXwVuTsRqPoNmLkJiHgFeDcBa&export=download&confirm=t',
    );

    final openLink = GoogleDriveService.parseLink(
      'https://drive.google.com/open?id=1234567890abcdef',
    );
    expect(openLink, isNotNull);
    expect(openLink!.id, '1234567890abcdef');

    final sheet = GoogleDriveService.parseLink(
      'https://docs.google.com/spreadsheets/d/1SheetIdExample12345/edit#gid=0',
    );
    expect(sheet, isNotNull);
    expect(sheet!.docsExportExt, 'xlsx');

    expect(
      SocialMediaDownloadService.detectPlatform(
        'https://drive.google.com/drive/folders/1AbCdEfGhIjKlMnOpQrStUvWxYz',
      ),
      SocialMediaPlatform.googleDrive,
    );
  });
}
