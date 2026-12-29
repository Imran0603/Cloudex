import 'package:cloudex/screens/linked_devices_screen.dart';
import 'package:cloudex/services/cloud_state.dart';
import 'package:cloudex/services/friends_sharing_service.dart';
import 'package:cloudex/services/native_telecom_service.dart';
import 'package:cloudex/widgets/liquid_optical_field.dart';
import 'package:cloudex/widgets/messenger_attachment_sheets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('LinkedDevicesScreen renders QR matrix, pairing code & Virtual Number controls', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: LinkedDevicesScreen(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Linked Devices & Virtual Number'), findsOneWidget);
    expect(find.text('Copy Number'), findsOneWidget);
    expect(find.text('Rotate Alias'), findsOneWidget);
    expect(find.text('Copy Call Link'), findsOneWidget);
    expect(find.text('Link Phone Dialler'), findsOneWidget);
    expect(find.text('Free Call'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -450));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Pair'), findsOneWidget);
    expect(find.text('Generate New QR & Code'), findsOneWidget);
  });

  test('NativeTelecomService normalizes virtual number & builds free Web Call URI', () {
    expect(NativeTelecomService.normalizeVirtualDigits('+60 11-4821 7730'),
        '601148217730');
    expect(NativeTelecomService.buildFreeWebCallUrl('+60 11-4821 7730'),
        'https://cloudex.bytex.work/call/601148217730');
    expect(
      NativeTelecomService.buildDeepCallUri('+60 11-4821 7730', video: true)
          .toString(),
      'cloudex://call?number=601148217730&video=true',
    );
  });

  testWidgets('LiquidOpticalSurface tracks pointer hover & emits dual fluid wave on tap', (tester) async {
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiquidOpticalFieldScope(
            child: Center(
              child: LiquidOpticalSurface(
                onTap: () => taps++,
                glowColor: const Color(0xFFFF3B8D),
                child: const SizedBox(
                  width: 160,
                  height: 52,
                  child: Center(child: Text('Fluid Touch')),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final boxCenter = tester.getCenter(find.text('Fluid Touch'));
    await mouse.moveTo(boxCenter + const Offset(-30, -8));
    await tester.pump(const Duration(milliseconds: 30));
    await mouse.moveTo(boxCenter + const Offset(28, 6));
    await tester.pump(const Duration(milliseconds: 30));

    await tester.tap(find.text('Fluid Touch'));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  test('FriendContact serializes and restores avatarUrl cleanly', () {
    final c = FriendContact(
      cloudexId: 'BYTEX-88888',
      username: 'alina_z',
      displayName: 'Alina Zain',
      avatarUrl: 'https://example.com/alina.jpg',
      status: FriendStatus.accepted,
      updatedAt: DateTime(2026, 12, 9),
    );
    final roundTrip = FriendContact.fromJson(c.toJson());
    expect(roundTrip.avatarUrl, 'https://example.com/alina.jpg');
    expect(roundTrip.username, 'alina_z');
  });

  testWidgets('MessengerInAppCloudPickerSheet filters Photo, Video, Music, Document tabs', (tester) async {
    final state = CloudState();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessengerInAppCloudPickerSheet(cloudState: state),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Photo'), findsOneWidget);
    expect(find.text('Video'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Document'), findsOneWidget);
  });

  testWidgets('MessengerLocationShareSheet toggles Static Pin and Live Location durations', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MessengerLocationShareSheet(
            initialLat: 3.139003,
            initialLng: 101.686855,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('3.139003, 101.686855'), findsOneWidget);
    expect(find.text('Send Current Location'), findsOneWidget);

    await tester.tap(find.text('Live Location'));
    await tester.pumpAndSettle();
    expect(find.text('15 min'), findsOneWidget);
    expect(find.text('1h'), findsOneWidget);
    expect(find.text('8h'), findsOneWidget);

    await tester.tap(find.text('15 min'));
    await tester.pumpAndSettle();
    expect(find.text('Share Live Location (15 min)'), findsOneWidget);
  });
}
