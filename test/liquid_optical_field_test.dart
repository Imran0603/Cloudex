import 'package:cloudex/services/appearance_service.dart';
import 'package:cloudex/services/remote_ui_config_service.dart';
import 'package:cloudex/widgets/liquid_glass.dart';
import 'package:cloudex/widgets/liquid_navbar.dart';
import 'package:cloudex/widgets/liquid_optical_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('LiquidOpticalFieldController', () {
    test('untouched pink emitter casts top-edge bounce on neighbor below only within radius', () {
      final controller = LiquidOpticalFieldController();
      const pink = Color(0xFFFF3B8D);
      final topId = Object();
      final belowId = Object();
      final farId = Object();

      controller.registerOrUpdate(
        id: topId,
        globalRect: const Rect.fromLTWH(20, 20, 140, 44),
        emitColor: pink,
        restingEmission: 0.32,
        pressIntensity: 0.0,
        pressLocalFraction: Offset.zero,
      );
      controller.registerOrUpdate(
        id: belowId,
        globalRect: const Rect.fromLTWH(20, 74, 140, 44),
        emitColor: Colors.white,
        restingEmission: 0.0,
        pressIntensity: 0.0,
        pressLocalFraction: Offset.zero,
      );
      controller.registerOrUpdate(
        id: farId,
        globalRect: const Rect.fromLTWH(20, 320, 140, 44),
        emitColor: Colors.white,
        restingEmission: 0.0,
        pressIntensity: 0.0,
        pressLocalFraction: Offset.zero,
      );

      final nearHits = controller.computeBouncesFor(
        belowId,
        const Rect.fromLTWH(20, 74, 140, 44),
      );
      final farHits = controller.computeBouncesFor(
        farId,
        const Rect.fromLTWH(20, 320, 140, 44),
      );

      expect(nearHits, hasLength(1));
      expect(nearHits.first.color.toARGB32(), pink.toARGB32());
      expect(nearHits.first.sourceAlignment.y, lessThan(0));
      expect(nearHits.first.strength, greaterThan(0.15));
      expect(farHits, isEmpty);

      controller.dispose();
    });

    test('pressing button amplifies radiated glow strength onto adjacent neighbors', () {
      final controller = LiquidOpticalFieldController();
      final a = Object();
      final b = Object();

      controller.registerOrUpdate(
        id: a,
        globalRect: const Rect.fromLTWH(0, 0, 120, 48),
        emitColor: const Color(0xFF0A84FF),
        restingEmission: 0.0,
        pressIntensity: 0.0,
        pressLocalFraction: Offset.zero,
      );
      controller.registerOrUpdate(
        id: b,
        globalRect: const Rect.fromLTWH(132, 0, 120, 48),
        emitColor: Colors.white,
        restingEmission: 0.0,
        pressIntensity: 0.0,
        pressLocalFraction: Offset.zero,
      );

      expect(
        controller.computeBouncesFor(b, const Rect.fromLTWH(132, 0, 120, 48)),
        isEmpty,
      );

      controller.registerOrUpdate(
        id: a,
        globalRect: const Rect.fromLTWH(0, 0, 120, 48),
        emitColor: const Color(0xFF0A84FF),
        restingEmission: 0.0,
        pressIntensity: 1.0,
        pressLocalFraction: const Offset(0.5, 0.0),
      );

      final pressedHits = controller.computeBouncesFor(
        b,
        const Rect.fromLTWH(132, 0, 120, 48),
      );
      expect(pressedHits, hasLength(1));
      expect(pressedHits.first.sourceAlignment.x, lessThan(0));
      expect(pressedHits.first.strength, greaterThan(0.6));

      controller.dispose();
    });
  });

  group('LiquidOpticalSurface Widget & Spring Physics', () {
    testWidgets('squishes on press and rebounds cleanly with neighbor bounce', (tester) async {
      int taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiquidOpticalFieldScope(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LiquidOpticalSurface(
                    onTap: () => taps++,
                    glowColor: const Color(0xFFFF3B8D),
                    ambientEmission: 0.30,
                    innerObjectColor: const Color(0xFFFF3B8D),
                    child: const SizedBox(
                      width: 140,
                      height: 44,
                      child: Center(child: Text('Pink Top')),
                    ),
                  ),
                  const SizedBox(height: 8),
                  LiquidGlass(
                    onTap: () {},
                    child: const Text('Neighbor Glass'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(tester.getCenter(find.text('Pink Top')));
      await tester.pump(const Duration(milliseconds: 90));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();

      expect(taps, 1);
      expect(find.text('Neighbor Glass'), findsOneWidget);
    });

    testWidgets('respects AppearanceService.fluidTouchEffects = false while preserving tap', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appearance = AppearanceService();
      await appearance.setFluidTouchEffects(false);
      int taps = 0;

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: appearance,
          child: MaterialApp(
            home: Scaffold(
              body: LiquidOpticalSurface(
                onTap: () => taps++,
                child: const Text('Static Fallback'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(LiquidOpticalSurface),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );
      await tester.tap(find.text('Static Fallback'));
      expect(taps, 1);
    });

    testWidgets('LiquidNavBar uses a single unified capsule without 3 inner LiquidOpticalSurface pills', (tester) async {
      final appearance = AppearanceService();
      final remote = RemoteUiConfigService();
      int selected = 0;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: appearance),
            ChangeNotifierProvider.value(value: remote),
          ],
          child: MaterialApp(
            home: Scaffold(
              bottomNavigationBar: LiquidNavBar(
                currentIndex: selected,
                onIndexChanged: (i) => selected = i,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Only the unified outer dock hosts 1 LiquidOpticalSurface (never 3 separate tab pills).
      expect(find.byType(LiquidOpticalSurface), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Photos'), findsOneWidget);
      expect(find.text('Library'), findsOneWidget);

      await tester.tap(find.text('Photos'));
      expect(selected, 1);
    });
  });
}
