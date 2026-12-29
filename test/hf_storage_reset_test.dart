import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/models/media_metadata.dart';
import 'package:cloudex/services/hf_service.dart';

void main() {
  group('BTX/CloudeX Fresh Storage Reset Models & Helpers', () {
    test('resolveUniqueTargetPath disambiguates duplicate filenames cleanly', () {
      final existing = {
        'photos/sample.jpg',
        'photos/sample (1).jpg',
        'documents/pdf/report.pdf',
      };

      expect(
        HfService.resolveUniqueTargetPath('photos/new_photo.jpg', existing),
        'photos/new_photo.jpg',
      );
      expect(
        HfService.resolveUniqueTargetPath('photos/sample.jpg', existing),
        'photos/sample (2).jpg',
      );
      expect(
        HfService.resolveUniqueTargetPath('documents/pdf/report.pdf', existing),
        'documents/pdf/report (1).pdf',
      );
    });

    test('MediaMetadataRecord serializes, deserializes, and formats durationMs', () {
      const record = MediaMetadataRecord(
        mediaId: 'vid_001',
        mediaType: 'video',
        fileName: 'lecture.mp4',
        storagePath: 'Photos/Videos/lecture.mp4',
        thumbnailPath: 'Photos/Thumbnails/vid_001.webp',
        metadataPath: 'Photos/Metadata/vid_001.json',
        mimeType: 'video/mp4',
        fileSize: 1048576,
        durationMs: 125400,
        width: 1920,
        height: 1080,
        aspectRatio: 1.7778,
        codec: 'h264',
        thumbnailStatus: 'completed',
        metadataStatus: 'completed',
        revision: 1,
      );

      final roundTrip = MediaMetadataRecord.fromJson(record.toJson());
      expect(roundTrip.mediaId, 'vid_001');
      expect(roundTrip.durationMs, 125400);
      expect(roundTrip.formattedDuration, '2:05');
      expect(MediaMetadataRecord.formatDurationMs(3661000), '1:01:01');
      expect(MediaMetadataRecord.formatDurationMs(0), '0:00');
    });
  });
}

