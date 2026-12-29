import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/services/btx_normalization_layer.dart';
import 'package:cloudex/services/learn_service.dart';
import 'package:cloudex/services/telegram_session_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v1.0.93 BTX answer normalization hardening', () {
    test('resolves localized Map correctAnswer even when correctOptionIndex is -1', () {
      final raw = {
        'id': 'ch4_q_01_01',
        'type': 'mcq',
        'prompt': {'en': 'Differentiate y = 2x^3', 'ms': 'Bezakan y = 2x^3'},
        'options': [
          {'en': r'$6x^{2}$', 'ms': r'$6x^{2}$'},
          {'en': r'$2x^{2}$', 'ms': r'$2x^{2}$'},
          {'en': r'$6x$', 'ms': r'$6x$'},
          {'en': r'$3x^{2}$', 'ms': r'$3x^{2}$'},
        ],
        'correctOptionIndex': -1,
        'correctAnswer': {'en': r'$6x^2$', 'ms': r'$6x^2$'},
      };

      final normalized =
          BtxNormalizationLayer.normalizeQuestionMap(raw, jsonPath: 'test[0]');
      expect(normalized['correctOptionIndex'], 0);
    });

    test('resolves option_b / opt_2 / B. prefix and isCorrect option flag', () {
      final rawAlias = {
        'id': 'q_alias',
        'type': 'mcq',
        'prompt': 'Pick second',
        'options': ['First', 'Second', 'Third', 'Fourth'],
        'correctAnswer': 'option_b',
      };
      expect(
        BtxNormalizationLayer.normalizeQuestionMap(rawAlias,
            jsonPath: 'test[1]')['correctOptionIndex'],
        1,
      );

      final rawFlag = {
        'id': 'q_flag',
        'type': 'mcq',
        'prompt': 'Pick third via flag',
        'options': [
          {'text': 'Alpha', 'isCorrect': false},
          {'text': 'Beta', 'isCorrect': false},
          {'text': 'Gamma', 'isCorrect': true},
          {'text': 'Delta', 'isCorrect': false},
        ],
      };
      expect(
        BtxNormalizationLayer.normalizeQuestionMap(rawFlag,
            jsonPath: 'test[2]')['correctOptionIndex'],
        2,
      );
    });
  });

  group('v1.0.93 BTX course permanent deletion tombstone', () {
    test('permanentlyDeleteCourse persists tombstone for student-owned BTX', () async {
      SharedPreferences.setMockInitialValues({});
      final learn = LearnService();
      await learn.permanentlyDeleteCourse(
        'btx_course_delete_test',
        allowUserOwnedBtx: true,
      );

      final prefs = await SharedPreferences.getInstance();
      final deleted =
          prefs.getStringList('cloudex_learn_deleted_course_ids_v1') ?? [];
      expect(deleted, contains('btx_course_delete_test'));
    });
  });

  group('v1.0.93 Telegram private URL detection', () {
    test('distinguishes private Telegram links from public channel links', () {
      expect(
        TelegramSessionService.isPrivateTelegramUrl(
            'https://t.me/c/1987654321/42'),
        isTrue,
      );
      expect(
        TelegramSessionService.isPrivateTelegramUrl(
            'https://t.me/+AbCdEfGhIjK123'),
        isTrue,
      );
      expect(
        TelegramSessionService.isPrivateTelegramUrl(
            'https://t.me/joinchat/XYZ987'),
        isTrue,
      );
      expect(
        TelegramSessionService.isPrivateTelegramUrl(
            'https://t.me/publicchannel/123'),
        isFalse,
      );
      expect(
        TelegramSessionService.isTelegramUrl(
            'https://t.me/publicchannel/123'),
        isTrue,
      );
    });
  });
}
