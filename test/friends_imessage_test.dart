import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/models/messenger_models.dart';
import 'package:cloudex/screens/chat_conversation_screen.dart';
import 'package:cloudex/screens/friends_sharing_screen.dart';
import 'package:cloudex/services/account_service.dart';
import 'package:cloudex/services/appearance_service.dart';
import 'package:cloudex/services/cloud_state.dart';
import 'package:cloudex/services/messenger_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final secureValues = <String, String>{};

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      'cloudex_account_v1': jsonEncode({
        'cloudexId': 'CX-ALI-1',
        'username': 'ali',
        'displayName': 'Ali Rahman',
        'email': 'ali@cloudex.test',
        'authMethod': 'Email & Password',
        'isSignedIn': true,
        'createdAt': '2026-01-01T00:00:00.000Z',
      }),
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = (call.arguments as Map?) ?? {};
        final key = args['key']?.toString() ?? '';
        switch (call.method) {
          case 'read':
            return secureValues[key];
          case 'write':
            secureValues[key] = args['value']?.toString() ?? '';
            return null;
          case 'delete':
            secureValues.remove(key);
            return null;
          case 'readAll':
            return secureValues;
          default:
            return null;
        }
      },
    );

    final tempPath = Directory.systemTemp.path;
    for (final name in [
      'plugins.flutter.io/path_provider',
      'plugins.flutter.io/path_provider_windows',
      'plugins.flutter.io/path_provider_macos',
      'plugins.flutter.io/path_provider_android',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => tempPath);
    }

    for (final name in [
      'com.bytex.cloudex/audio_player',
      'com.bytex.cloudex/audio_events',
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    await AccountService.instance.ensureInitialized();
  });

  Widget wrapWithProviders({
    Key? key,
    required Widget child,
    required Brightness brightness,
  }) {
    return MultiProvider(
      key: key,
      providers: [
        ChangeNotifierProvider<CloudState>(create: (_) => CloudState()),
        ChangeNotifierProvider<AccountService>.value(
            value: AccountService.instance),
        ChangeNotifierProvider<AppearanceService>(
            create: (_) => AppearanceService()),
      ],
      child: MaterialApp(
        theme: ThemeData.light(useMaterial3: true),
        darkTheme: ThemeData.dark(useMaterial3: true),
        themeMode:
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        home: child,
      ),
    );
  }

  group('iMessage Friends & Chat UI Tests', () {
    testWidgets(
      'FriendsSharingScreen renders iMessage inbox and switches all 4 segments cleanly (Dark 360x780 & Light 768x1024)',
      (tester) async {
        for (final pair in [
          (Brightness.dark, const Size(360, 780)),
          (Brightness.light, const Size(768, 1024)),
        ]) {
          tester.view.physicalSize = pair.$2;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            wrapWithProviders(
              key: ValueKey('messenger_case_${pair.$1}_${pair.$2}'),
              brightness: pair.$1,
              child: const FriendsSharingScreen(),
            ),
          );
          await tester.pump(const Duration(milliseconds: 250));

          expect(find.text('Messages'), findsWidgets);
          expect(find.byType(CupertinoSearchTextField), findsOneWidget);
          expect(find.byType(CupertinoSlidingSegmentedControl<int>),
              findsOneWidget);
          expect(tester.takeException(), isNull);

          // Click through all 4 segments
          for (final label in ['Calls', 'Requests', 'Shared', 'Messages']) {
            await tester.tap(find.textContaining(label).last);
            await tester.pump(const Duration(milliseconds: 180));
            expect(tester.takeException(), isNull);
          }

          // Tap Copy ID action
          await tester.tap(find.bySemanticsLabel('Copy CloudeX ID'));
          await tester.pump(const Duration(milliseconds: 120));
          expect(tester.takeException(), isNull);
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        await tester.pumpWidget(const SizedBox.shrink());
        MessengerService.instance.disconnect(clearData: true);
        await tester.pump();
      },
    );

    testWidgets(
      'ChatConversationScreen renders iMessage header, inline pill composer, attachment menu & contact info',
      (tester) async {
        const peer = ChatPeer(
          cloudexId: 'CX-9999',
          username: 'aisha',
          displayName: 'Aisha',
          online: true,
        );

        for (final pair in [
          (Brightness.dark, const Size(360, 780)),
          (Brightness.light, const Size(768, 1024)),
        ]) {
          tester.view.physicalSize = pair.$2;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            wrapWithProviders(
              brightness: pair.$1,
              child: const ChatConversationScreen(peer: peer),
            ),
          );
          await tester.pump(const Duration(milliseconds: 250));

          expect(find.text('Aisha'), findsOneWidget);
          expect(find.text('iMessage'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Typing switches embedded mic/waveform button to blue up-arrow send action
          await tester.enterText(find.byType(TextField), 'Assalamualaikum');
          await tester.pump(const Duration(milliseconds: 120));
          expect(find.bySemanticsLabel('Send message'), findsOneWidget);

          // Opening + attachment sheet
          await tester.tap(find.bySemanticsLabel('Add attachment or timer'));
          await tester.pumpAndSettle();
          expect(find.text('Photo or Video'), findsOneWidget);
          expect(find.text('Temporary Chat Timer'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Dismiss sheet with Navigator pop via barrier
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();

          // Opening centered Contact Info sheet
          await tester
              .tap(find.bySemanticsLabel('Contact info for Aisha'));
          await tester.pumpAndSettle();
          expect(find.text('Temporary Chat'), findsOneWidget);
          expect(find.text('search'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Trigger inline message search from Contact Info
          await tester.tap(find.text('search'));
          await tester.pumpAndSettle();
          expect(find.text('Done'), findsOneWidget);
          await tester.tap(find.text('Done'));
          await tester.pumpAndSettle();
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets(
      'Messenger Settings, Smart Invites, Inbox Filters, Create Group & Shared Hub work without overflow',
      (tester) async {
        await AccountService.instance.ensureInitialized();

        for (final pair in [
          (Brightness.dark, const Size(360, 780)),
          (Brightness.light, const Size(768, 1024)),
        ]) {
          tester.view.physicalSize = pair.$2;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            wrapWithProviders(
              key: ValueKey('messenger_case_${pair.$1}_${pair.$2}'),
              brightness: pair.$1,
              child: const FriendsSharingScreen(),
            ),
          );
          await tester.pump(const Duration(milliseconds: 250));

          // Verify Inbox Filter Pills exist
          for (final filterLabel in [
            'All',
            'Unread',
            'Groups',
            'Archived',
            'Locked',
          ]) {
            expect(find.text(filterLabel), findsOneWidget);
          }

          // Open Privacy & Personalization Settings sheet
          await tester.tap(find.bySemanticsLabel('Messenger settings'));
          await tester.pumpAndSettle();
          expect(find.text('Privacy & Personalization'), findsOneWidget);
          expect(find.text('Read Receipts'), findsOneWidget);
          expect(find.text('Online & Last Seen Status'), findsOneWidget);
          expect(find.text('Emerald'), findsOneWidget);
          expect(find.text('Large Text'), findsOneWidget);

          await tester.tap(find.text('Emerald'));
          await tester.pumpAndSettle();
          expect(MessengerService.instance.preferences.accentTheme, 'emerald');

          await tester.tap(find.text('Large Text'));
          await tester.pumpAndSettle();
          expect(MessengerService.instance.preferences.textScale, 'large');

          // Close settings sheet via close icon
          await tester.tap(find.byIcon(CupertinoIcons.xmark_circle_fill).first);
          await tester.pumpAndSettle();

          // Open Smart Invites sheet
          await tester.tap(find.bySemanticsLabel('Smart invites and links'));
          await tester.pumpAndSettle();
          expect(find.text('CloudeX Smart Invites'), findsOneWidget);
          expect(find.text('Create Friend Link'), findsOneWidget);
          expect(find.text('Redeem'), findsOneWidget);

          await tester.tap(find.byIcon(CupertinoIcons.xmark_circle_fill).first);
          await tester.pumpAndSettle();

          // Shared tab shows Shared With You hub
          await tester.tap(find.textContaining('Shared').last);
          await tester.pumpAndSettle();
          expect(find.text('Shared With You'), findsOneWidget);
          expect(find.text('Create File Link'), findsOneWidget);

          // Return to Messages tab & test Create Group flow
          await tester.tap(find.textContaining('Messages').last);
          await tester.pumpAndSettle();

          await tester.tap(find.bySemanticsLabel('Find friend or start chat'));
          await tester.pumpAndSettle();
          expect(find.text('Create Group Chat'), findsOneWidget);
          await tester.tap(find.text('Create Group Chat'));
          await tester.pumpAndSettle();
          expect(find.text('New Group Chat'), findsOneWidget);

          await tester.enterText(
            find.byType(CupertinoTextField).last,
            'Weekend Trip',
          );
          await tester.tap(find.text('Create Group'));
          await tester.pumpAndSettle();

          // Should navigate straight into Group Conversation screen
          expect(find.text('Weekend Trip'), findsWidgets);
          expect(find.text('1 members'), findsWidgets);
          expect(find.bySemanticsLabel('Group info for Weekend Trip'),
              findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        await tester.pumpWidget(const SizedBox.shrink());
        MessengerService.instance.disconnect(clearData: true);
        await tester.pump();
      },
    );
  });
}
