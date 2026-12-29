import 'dart:convert';
import 'package:cloudex/models/messenger_models.dart';
import 'package:cloudex/services/hf_service.dart';
import 'package:cloudex/services/messenger_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  group('v1.0.87 Closed-App Push & Modern CloudeX Chat Tests', () {
    test('Per-user FCM token deduplication key isolates switched accounts', () {
      const fcmToken = 'fcm_dev_token_abc1234567890';
      final keyUserA = MessengerService.buildFcmDedupeKey('BYTEX-10001', fcmToken);
      final keyUserB = MessengerService.buildFcmDedupeKey('BYTEX-20002', fcmToken);
      expect(keyUserA, isNot(equals(keyUserB)));
      expect(keyUserA, equals('BYTEX-10001::$fcmToken'));
    });

    test('Saved Messages thread ID resolves cleanly for self-chat', () {
      expect(
        MessengerService.savedThreadIdFor('BYTEX-88888'),
        equals('saved__BYTEX-88888'),
      );
      expect(
        MessengerService.threadIdFor('BYTEX-88888', 'BYTEX-88888'),
        equals('saved__BYTEX-88888'),
      );
      expect(
        MessengerService.threadIdFor('BYTEX-88888', 'saved__BYTEX-88888'),
        equals('saved__BYTEX-88888'),
      );
    });

    test('Interactive Live Poll ChatMessage serializes and deserializes cleanly', () {
      const poll = ChatPollData(
        question: 'Which study session works best?',
        options: [
          ChatPollOption(id: 'opt_0', text: '20:00 Tonight', voterIds: ['u1', 'u2']),
          ChatPollOption(id: 'opt_1', text: '10:00 Tomorrow', voterIds: ['u3']),
        ],
        allowMultiple: true,
        anonymous: false,
      );
      final msg = ChatMessage(
        id: 'msg_poll_1',
        threadId: 'grp_test',
        senderId: 'u1',
        recipientId: 'grp_test',
        msgType: ChatMessageType.poll,
        body: poll.question,
        poll: poll,
        silent: true,
        createdAtMs: 1766400000000,
      );

      final jsonMap = msg.toJson();
      final roundTrip = ChatMessage.fromJson(
        jsonDecode(jsonEncode(jsonMap)) as Map<String, dynamic>,
      );

      expect(roundTrip.msgType, ChatMessageType.poll);
      expect(roundTrip.silent, isTrue);
      expect(roundTrip.poll, isNotNull);
      expect(roundTrip.poll!.totalVotes, 3);
      expect(roundTrip.poll!.uniqueVoterCount, 3);
      expect(roundTrip.poll!.allowMultiple, isTrue);
      expect(roundTrip.previewSummary, 'Poll: Which study session works best?');
    });

    test('Collaborative Checklist & Contact Card round-trip cleanly', () {
      const checklist = ChatChecklistData(
        title: 'Final Exam Prep',
        items: [
          ChatChecklistItem(
            id: 'chk_0',
            text: 'Review Chapter 1 circuits',
            done: true,
            checkedBy: 'Imran',
            checkedAtMs: 1766400010000,
          ),
          ChatChecklistItem(
            id: 'chk_1',
            text: 'Solve 10 BTX practice items',
            done: false,
          ),
        ],
      );
      final chkMsg = ChatMessage(
        id: 'msg_chk_1',
        threadId: 'u1__u2',
        senderId: 'u1',
        recipientId: 'u2',
        msgType: ChatMessageType.checklist,
        body: checklist.title,
        checklist: checklist,
        createdAtMs: 1766400020000,
      );
      final parsedChk = ChatMessage.fromJson(
        jsonDecode(jsonEncode(chkMsg.toJson())) as Map<String, dynamic>,
      );
      expect(parsedChk.checklist, isNotNull);
      expect(parsedChk.checklist!.completedCount, 1);
      expect(parsedChk.checklist!.items.first.checkedBy, 'Imran');

      const card = ChatContactCardData(
        cloudexId: 'BYTEX-77777',
        username: 'imran',
        displayName: 'Imran',
        statusNote: 'Building CloudeX',
      );
      final cardMsg = ChatMessage(
        id: 'msg_card_1',
        threadId: 'u1__u2',
        senderId: 'u1',
        recipientId: 'u2',
        msgType: ChatMessageType.contactCard,
        body: 'Imran (@imran)',
        contactCard: card,
        createdAtMs: 1766400030000,
      );
      final parsedCard = ChatMessage.fromJson(
        jsonDecode(jsonEncode(cardMsg.toJson())) as Map<String, dynamic>,
      );
      expect(parsedCard.contactCard?.cloudexId, 'BYTEX-77777');
      expect(parsedCard.contactCard?.statusNote, 'Building CloudeX');
    });

    test('HfService.parseRetryDelay honors Retry-After header and JSON body', () {
      final resHeader = http.Response(
        '{"error":"rate limit"}',
        429,
        headers: {'retry-after': '14'},
      );
      expect(HfService.parseRetryDelay(resHeader, 0), const Duration(seconds: 14));

      final resBody = http.Response(
        '{"error":"You have exceeded the rate limit. Please retry after 9 seconds."}',
        429,
      );
      expect(HfService.parseRetryDelay(resBody, 0), const Duration(seconds: 9));

      final resFallback = http.Response('{"error":"busy"}', 429);
      expect(HfService.parseRetryDelay(resFallback, 1), const Duration(seconds: 6));
    });

    test('Live Cloudflare Worker gateway & MessengerHubDO FCM status are healthy', () async {
      final res = await http
          .get(Uri.parse('https://cloudex.bytex.work/messenger/device-token/status'))
          .timeout(const Duration(seconds: 12));
      expect(res.statusCode, 200);
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      expect(body['ok'], isTrue);
      expect(body['fcmConfigured'], isTrue);
    });
  });
}
