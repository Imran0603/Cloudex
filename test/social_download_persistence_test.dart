import 'dart:convert';
import 'package:cloudex/models/cloud_file.dart';
import 'package:cloudex/services/cloud_state.dart';
import 'package:cloudex/services/social_media_download_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sanitizeFilename removes # ? & % = so Hugging Face URLs and paths never break', () {
    final clean = SocialMediaDownloadService.sanitizeFilename(
      'Funny Bus Ride #fyp #viral?viewkey=655&a=100% ok!',
    );
    expect(clean.contains('#'), isFalse);
    expect(clean.contains('?'), isFalse);
    expect(clean.contains('&'), isFalse);
    expect(clean.contains('%'), isFalse);
    expect(clean.contains('='), isFalse);
  });

  test('SocialBackgroundQueueService persists interrupted download and resumes on reopen', () async {
    SharedPreferences.setMockInitialValues({
      'cdx_social_bg_queue_v1': jsonEncode([
        {
          'id': 'sq_resume_1',
          'url': 'https://example.com/clip.mp4',
          'platform': 'web',
          'createdAt': DateTime.now().toIso8601String(),
          'title': 'Clip One',
          'status': 'downloading',
          'progress': 0.42,
          'statusText': 'Downloading 42%...',
        },
        {
          'id': 'sq_done_2',
          'url': 'https://example.com/done.mp4',
          'platform': 'web',
          'createdAt': DateTime.now().toIso8601String(),
          'title': 'Done Clip',
          'status': 'completed',
          'progress': 1.0,
          'statusText': 'Saved 1 item to Cloud',
          'savedCount': 1,
        },
      ]),
    });

    bool resumedInvoked = false;
    final restoredQueue = SocialBackgroundQueueService(
      resolver: (url) async {
        resumedInvoked = true;
        return SocialMediaResolvedPackage(
          platform: SocialMediaPlatform.web,
          source: 'test',
          title: 'Clip One',
          author: 'test',
          thumbnailUrl: '',
          durationSec: 10,
          items: const [
            SocialMediaItem(
              id: 'i1',
              label: 'MP4',
              kind: SocialMediaItemKind.video,
              ext: 'mp4',
              mimeType: 'video/mp4',
              directUrl: 'https://example.com/clip.mp4',
            ),
          ],
        );
      },
      downloader: ({
        required CloudState cloudState,
        required SocialMediaResolvedPackage package,
        required List<SocialMediaItem> items,
        String? targetFolder,
        bool isVault = false,
        void Function(double progress, String statusText)? onProgress,
      }) async {
        onProgress?.call(0.8, 'Uploading 1/1 to CloudeX Cloud...');
        return 1;
      },
    );

    final cloud = CloudState();
    await restoredQueue.restoreQueue(cloud);
    await Future.delayed(const Duration(milliseconds: 80));

    expect(restoredQueue.hasAnyTasks, isTrue);
    expect(resumedInvoked, isTrue);
    expect(restoredQueue.completedCount, 2);
  });

  test('CloudState restores cached files & offline pending files across reopen without wiping', () async {
    final existingFile = CloudFile(
      id: 'cf_1',
      filename: 'SampleNote.pdf',
      path: 'documents/pdf/SampleNote.pdf',
      mimeType: 'application/pdf',
      extension: 'pdf',
      size: 1024,
      downloadUrl: 'https://example.com/SampleNote.pdf',
      createdAt: DateTime(2026, 12, 9),
      modifiedAt: DateTime(2026, 12, 9),
    );
    final pendingFile = CloudFile(
      id: 'opt_pending_1',
      filename: 'DownloadedClip.mp4',
      path: 'videos/DownloadedClip.mp4',
      mimeType: 'video/mp4',
      extension: 'mp4',
      size: 5242880,
      downloadUrl: 'file:///tmp/DownloadedClip.mp4',
      createdAt: DateTime(2026, 12, 9),
      modifiedAt: DateTime(2026, 12, 9),
    );

    SharedPreferences.setMockInitialValues({
      'cdx_cloud_files_cache_v1': jsonEncode([existingFile.toJson()]),
      'cdx_offline_pending_files_v1': jsonEncode([pendingFile.toJson()]),
    });

    final cloud = CloudState();
    await cloud.init();

    expect(cloud.allFiles.any((f) => f.filename == 'SampleNote.pdf'), isTrue);
    expect(cloud.allFiles.any((f) => f.filename == 'DownloadedClip.mp4'), isTrue);
  });
}
