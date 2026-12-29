import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/services/bot_maker_service.dart';
import 'package:cloudex/services/live_photo_service.dart';
import 'package:cloudex/services/sticker_pack_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Stickers, Audio Stickers & Bot Maker Tests', () {
    test('encodes and decodes regular and audio sticker payloads accurately', () {
      const audioSticker = CloudeXSticker(
        id: 'cst_1',
        label: 'Mantap Boss',
        emoji: '🔥',
        imagePath: '/tmp/pic.png',
        audioPath: '/tmp/voice.mp3',
        audioDurationSec: 3,
      );
      expect(audioSticker.hasAudio, isTrue);

      final encoded = audioSticker.encodeMessagePayload();
      final decoded = CloudeXSticker.tryDecodePayload(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.label, equals('Mantap Boss'));
      expect(decoded.audioPath, equals('/tmp/voice.mp3'));
      expect(decoded.hasAudio, isTrue);
      expect(CloudeXSticker.tryDecodePayload('normal chat text'), isNull);
    });

    test('normalizes bot usernames, issues unique tokens, and resolves slash commands', () async {
      expect(BotMakerService.normalizeBotUsername('Study Helper'),
          equals('study_helper_bot'));
      expect(BotMakerService.normalizeBotUsername('@my_cool_bot'),
          equals('my_cool_bot'));

      final service = BotMakerService.instance;
      final bot = await service.createBot(
        name: 'Nota Helper',
        username: 'nota_helper',
        description: 'Bantu cari nota',
      );
      expect(bot.botId.startsWith('BOT-'), isTrue);
      expect(bot.username, equals('nota_helper_bot'));
      expect(bot.apiToken.startsWith('cdxbot_'), isTrue);

      final startReply = await service.resolveBotReply(
        botId: bot.botId,
        senderId: 'BYTEX-TEST',
        text: '/start',
      );
      expect(startReply, contains('Nota Helper'));

      final oldToken = bot.apiToken;
      final rotated = await service.regenerateToken(bot.botId);
      expect(rotated, isNotNull);
      expect(rotated!.apiToken, isNot(equals(oldToken)));
    });

    test('detects embedded Motion Photo MP4 trailer and encodes Live Photo payload', () {
      // Static JPEG (no MP4 trailer)
      final staticJpg = Uint8List(2048);
      staticJpg[0] = 0xFF;
      staticJpg[1] = 0xD8;
      expect(LivePhotoService.isMotionPhotoBytes(staticJpg), isFalse);

      // Android Motion Photo: JPEG followed by MP4 ftyp box at offset 1200
      final motionJpg = Uint8List(2048);
      motionJpg[0] = 0xFF;
      motionJpg[1] = 0xD8;
      motionJpg[1200] = 0x00;
      motionJpg[1201] = 0x00;
      motionJpg[1202] = 0x00;
      motionJpg[1203] = 0x18; // 24-byte ftyp box
      motionJpg[1204] = 0x66; // 'f'
      motionJpg[1205] = 0x74; // 't'
      motionJpg[1206] = 0x79; // 'y'
      motionJpg[1207] = 0x70; // 'p'
      expect(LivePhotoService.findEmbeddedMp4Offset(motionJpg), equals(1200));
      expect(LivePhotoService.isMotionPhotoBytes(motionJpg), isTrue);

      const lp = CloudeXLivePhoto(
        photoPath: '/tmp/live.jpg',
        videoPath: '/tmp/live.mp4',
      );
      final decoded = CloudeXLivePhoto.tryDecodePayload(lp.encodeMessagePayload());
      expect(decoded, isNotNull);
      expect(decoded!.photoPath, equals('/tmp/live.jpg'));
      expect(decoded.videoPath, equals('/tmp/live.mp4'));
    });
  });
}
