import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/services/bytex_audio_playback_service.dart';
import 'package:cloudex/widgets/audio_dsp_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const audioChannel = MethodChannel('com.bytex.cloudex/audio_player');
  const eventsChannel = MethodChannel('com.bytex.cloudex/audio_events');
  const playersChannel = MethodChannel('xyz.luan/audioplayers');
  const playersGlobalChannel = MethodChannel('xyz.luan/audioplayers.global');

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockMethodCallHandler(audioChannel, (call) async {
      if (call.method == 'getPlaybackState') {
        return <String, dynamic>{
          'isPlaying': false,
          'positionMs': 0,
          'durationMs': 0,
          'audioSessionId': 0,
        };
      }
      if (call.method == 'getBeatSyncCapabilities') {
        return <String, dynamic>{
          'hasVibrator': true,
          'hasAmplitudeControl': true,
          'hasFlashlight': true,
          'hasVariableTorch': true,
        };
      }
      return true;
    });
    messenger.setMockMethodCallHandler(eventsChannel, (_) async => null);
    messenger.setMockMethodCallHandler(playersChannel, (_) async => null);
    messenger.setMockMethodCallHandler(playersGlobalChannel, (_) async => null);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await BytexAudioPlaybackService.instance.setDspSettings(
      AudioDspSettings.flat,
      persistNow: true,
    );
    await BytexAudioPlaybackService.instance.setBeatSyncSettings(
      BeatSyncSettings.off,
      persistNow: true,
    );
  });

  Future<void> pumpSoundLauncher(
    WidgetTester tester, {
    required Brightness brightness,
    required Size viewportSize,
    int initialMode = 0,
  }) async {
    tester.view.physicalSize = viewportSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(useMaterial3: true),
        darkTheme: ThemeData.dark(useMaterial3: true),
        themeMode:
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    AudioDspSheet.show(context, initialMode: initialMode),
                child: const Text('Open Sound'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Sound'));
    await tester.pumpAndSettle();
  }

  group('Reference DSP Preset Acoustic Validation', () {
    test('all active presets protect vocals and trim 250 Hz mud', () {
      expect(AudioDspSettings.presets.length, equals(6));
      for (final preset in AudioDspSettings.presets) {
        if (preset.id == 'flat') {
          expect(preset.settings.enabled, isFalse);
          expect(preset.settings.isActive, isFalse);
          continue;
        }
        final s = preset.settings;
        expect(s.enabled, isTrue);
        expect(s.isActive, isTrue);
        // 250 Hz mud carve prevents low-end bleed into vocals
        expect(s.bandsDb[3], lessThanOrEqualTo(-1.0), reason: preset.id);
        // 500 Hz, 1 kHz, 2 kHz, 4 kHz vocal bands never scooped negative
        expect(s.bandsDb[4], greaterThanOrEqualTo(0.0), reason: preset.id);
        expect(s.bandsDb[5], greaterThanOrEqualTo(0.0), reason: preset.id);
        expect(s.bandsDb[6], greaterThanOrEqualTo(0.0), reason: preset.id);
        expect(s.bandsDb[7], greaterThanOrEqualTo(0.0), reason: preset.id);
        expect(s.vocalClarity, greaterThan(0.0), reason: preset.id);
        expect(s.bassPunch, greaterThan(0.0), reason: preset.id);
      }
    });
  });

  group('AudioDspSheet UI, Responsive Layout & Interactive Controls', () {
    testWidgets(
      'Dark Mode Phone (360x780): click-through all presets, tabs, faders, graph drag, Reset & Close',
      (tester) async {
        await pumpSoundLauncher(
          tester,
          brightness: Brightness.dark,
          viewportSize: const Size(360, 780),
        );

        expect(find.text('Sound'), findsOneWidget);
        expect(find.text('Off'), findsWidgets);
        expect(tester.takeException(), isNull);

        // Power toggle ON activates Signature preset
        final powerSwitch = find.byType(CupertinoSwitch).first;
        await tester.tap(powerSwitch);
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.dspSettings.presetId,
          equals('signature'),
        );
        expect(
          BytexAudioPlaybackService.instance.dspSettings.enabled,
          isTrue,
        );

        // Cycle every preset keycap
        for (final label in ['Deep Sub', 'Speaker', 'Spatial', 'Vocal']) {
          final target = find.text(label);
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pumpAndSettle();
          expect(find.text(label), findsWidgets);
        }
        expect(
          BytexAudioPlaybackService.instance.dspSettings.presetId,
          equals('vocal'),
        );

        // Switch back to Off keycap
        await tester.ensureVisible(find.text('Off').first);
        await tester.tap(find.text('Off').first);
        await tester.pumpAndSettle();
        expect(BytexAudioPlaybackService.instance.dspSettings.isActive, isFalse);

        // Turn back on via Balance fader drag (Bass Punch)
        expect(find.text('Bass Punch'), findsOneWidget);
        expect(find.text('Vocal Clarity'), findsOneWidget);
        expect(find.text('Soundstage'), findsOneWidget);

        final graph = find.bySemanticsLabel('Frequency response graph');
        await tester.drag(graph, const Offset(0, -35));
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.dspSettings.presetId,
          equals('custom'),
        );
        expect(
          BytexAudioPlaybackService.instance.dspSettings.enabled,
          isTrue,
        );

        // Switch to 10-Band EQ mode and inspect vertical bands, Pre-Amp & Subsonic Cut
        await tester.tap(find.text('10-Band EQ'));
        await tester.pumpAndSettle();
        expect(find.text('32'), findsOneWidget);
        expect(find.text('64'), findsWidgets);
        expect(find.text('Pre-Amp'), findsOneWidget);
        expect(find.text('Subsonic Cut (28 Hz)'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Toggle Subsonic Cut switch
        await tester.ensureVisible(find.text('Subsonic Cut (28 Hz)'));
        await tester.tap(find.byType(CupertinoSwitch).last);
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.dspSettings.subsonicFilter,
          isFalse,
        );

        // Switch back to Balance mode and test Reset button
        await tester.ensureVisible(find.text('Balance'));
        await tester.tap(find.text('Balance'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Reset'));
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.dspSettings.isActive,
          isFalse,
        );

        // Close button dismisses modal sheet
        await tester.ensureVisible(find.text('Close'));
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Sound'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Light Mode Tablet (768x1024): renders cleanly and Escape closes dialog',
      (tester) async {
        await pumpSoundLauncher(
          tester,
          brightness: Brightness.light,
          viewportSize: const Size(768, 1024),
        );

        expect(find.text('Sound'), findsOneWidget);
        expect(find.text('Bass Punch'), findsOneWidget);
        expect(find.text('Vocal Clarity'), findsOneWidget);
        expect(find.text('Soundstage'), findsOneWidget);

        await tester.tap(find.text('10-Band EQ'));
        await tester.pumpAndSettle();
        expect(find.text('16k'), findsWidgets);
        expect(find.text('Pre-Amp'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Sound'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    test('BeatSyncSettings enforces safe parameter bounds', () {
      expect(BeatSyncSettings.off.isActive, isFalse);
      expect(BeatSyncSettings.off.syncDelayMs, equals(0));
      expect(BeatSyncSettings.off.hapticIntensity, equals(0.75));
      expect(BeatSyncSettings.off.flashlightIntensity, equals(0.80));

      final clampedMax = BeatSyncSettings.off.copyWith(
        hapticEnabled: true,
        hapticIntensity: 2.5,
        flashlightIntensity: -1.0,
        syncDelayMs: 999,
      );
      expect(clampedMax.isActive, isTrue);
      expect(clampedMax.hapticIntensity, equals(1.0));
      expect(clampedMax.flashlightIntensity, equals(0.15));
      expect(clampedMax.syncDelayMs, equals(200));

      final clampedMin = BeatSyncSettings.off.copyWith(syncDelayMs: -999);
      expect(clampedMin.syncDelayMs, equals(-200));
    });

    testWidgets(
      'Beat Sync Dark Mode Phone (360x780): toggles, faders, Reset & tab return',
      (tester) async {
        await pumpSoundLauncher(
          tester,
          brightness: Brightness.dark,
          viewportSize: const Size(360, 780),
        );

        await tester.tap(find.text('Beat Sync'));
        await tester.pumpAndSettle();

        expect(find.text('Beat Sync'), findsWidgets);
        expect(find.text('Music Haptics'), findsOneWidget);
        expect(find.text('Flashlight Sync'), findsOneWidget);
        expect(find.text('Sync Timing'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Toggle Music Haptics ON
        await tester.ensureVisible(find.text('Music Haptics'));
        await tester.tap(find.byType(CupertinoSwitch).first);
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.hapticEnabled,
          isTrue,
        );
        expect(find.text('Haptics active'), findsOneWidget);

        // Toggle Flashlight Sync ON
        await tester.ensureVisible(find.text('Flashlight Sync'));
        await tester.tap(find.byType(CupertinoSwitch).last);
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.flashlightEnabled,
          isTrue,
        );
        expect(find.text('Haptics & Flash'), findsOneWidget);

        // Drag Haptic Strength, Flash Brightness & Sync Timing faders
        Finder sliderFor(String label) => find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  w.properties.slider == true &&
                  w.properties.label == label,
            );

        final hapticSlider = sliderFor('Haptic Strength');
        await tester.ensureVisible(hapticSlider);
        await tester.drag(hapticSlider, const Offset(-90, 0));
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.hapticIntensity,
          lessThan(0.75),
        );

        final flashSlider = sliderFor('Flash Brightness');
        await tester.ensureVisible(flashSlider);
        await tester.drag(flashSlider, const Offset(100, 0));
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService
              .instance.beatSyncSettings.flashlightIntensity,
          greaterThan(0.80),
        );

        final delaySlider = sliderFor('Sync Timing');
        await tester.ensureVisible(delaySlider);
        await tester.drag(delaySlider, const Offset(70, 0));
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.syncDelayMs,
          greaterThan(0),
        );

        // Reset Beat Sync turns both off
        await tester.ensureVisible(find.text('Reset'));
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.isActive,
          isFalse,
        );

        // Return to Balance tab and Close
        await tester.ensureVisible(find.text('Balance'));
        await tester.tap(find.text('Balance'));
        await tester.pumpAndSettle();
        expect(find.text('Sound'), findsOneWidget);

        await tester.ensureVisible(find.text('Close'));
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Sound'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Beat Sync direct open Light Mode Tablet (768x1024): renders & Escape closes',
      (tester) async {
        await pumpSoundLauncher(
          tester,
          brightness: Brightness.light,
          viewportSize: const Size(768, 1024),
          initialMode: 2,
        );

        expect(find.text('Beat Sync'), findsWidgets);
        expect(find.text('Music Haptics'), findsOneWidget);
        expect(find.text('Flashlight Sync'), findsOneWidget);
        expect(find.text('Sync Timing'), findsOneWidget);

        await tester.tap(find.byType(CupertinoSwitch).last);
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.flashlightEnabled,
          isTrue,
        );
        expect(find.text('Flashlight active'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Music Haptics'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Beat Sync Response Feel switches cleanly between Melody & Beat and Beat Only',
      (tester) async {
        await BytexAudioPlaybackService.instance
            .setBeatSyncSettings(const BeatSyncSettings());

        await pumpSoundLauncher(
          tester,
          brightness: Brightness.dark,
          viewportSize: const Size(360, 780),
          initialMode: 2,
        );

        expect(find.text('Response Feel'), findsOneWidget);
        expect(find.text('Melody'), findsOneWidget);
        expect(find.text('Melody & Beat'), findsOneWidget);
        expect(find.text('Beat Only'), findsOneWidget);
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.isMelodyMode,
          isTrue,
        );
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.isVocalMode,
          isFalse,
        );

        await tester.ensureVisible(find.text('Melody'));
        await tester.tap(find.text('Melody'));
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.syncMode,
          BeatSyncSettings.modeVocal,
        );
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.isVocalMode,
          isTrue,
        );
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.isMelodyMode,
          isTrue,
        );

        await tester.ensureVisible(find.text('Beat Only'));
        await tester.tap(find.text('Beat Only'));
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.syncMode,
          BeatSyncSettings.modeBeat,
        );
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.isMelodyMode,
          isFalse,
        );

        await tester.ensureVisible(find.text('Melody & Beat'));
        await tester.tap(find.text('Melody & Beat'));
        await tester.pumpAndSettle();
        expect(
          BytexAudioPlaybackService.instance.beatSyncSettings.syncMode,
          BeatSyncSettings.modeMelody,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
