import 'package:cloudex/services/appearance_service.dart';
import 'package:cloudex/widgets/liquid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
      'AppearanceService persists Real Liquid Glass toggle & matches calibrated optical preset',
      () async {
    expect(LiquidGlassShader.opticalZoom, 1.25);
    expect(LiquidGlassShader.opticalRefract, 13.0);
    expect(LiquidGlassShader.opticalChromatic, 4.0);
    expect(LiquidGlassShader.opticalBevel, 16.0);

    final s1 = AppearanceService();
    await s1.initialize();
    expect(s1.realLiquidGlass, false);

    await s1.setRealLiquidGlass(true);
    expect(s1.realLiquidGlass, true);

    final s2 = AppearanceService();
    await s2.initialize();
    expect(s2.realLiquidGlass, true);
  });

  testWidgets(
      'LiquidGlass renders cleanly with Real Liquid Glass ON in Dark & Light themes',
      (tester) async {
    final appearance = AppearanceService();
    await appearance.initialize();
    await appearance.setRealLiquidGlass(true);

    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      await tester.pumpWidget(
        ChangeNotifierProvider<AppearanceService>.value(
          value: appearance,
          child: MaterialApp(
            themeMode: mode,
            theme: ThemeData.light(),
            darkTheme: ThemeData.dark(),
            home: Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LiquidGlass(
                      borderRadius: BorderRadius.circular(24),
                      child: const Text('Optical Glass Pill'),
                    ),
                    const SizedBox(height: 12),
                    const LiquidGlass(
                      isCircular: true,
                      child: Icon(Icons.search),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Optical Glass Pill'), findsOneWidget);
      expect(find.byIcon(Icons.search), findsOneWidget);
    }
  });

  test(
      'LiquidGlassShader.buildFilter accepts optical bounds & center blur safely',
      () {
    final filter = LiquidGlassShader.buildFilter(
      blur: 1.0,
      screenLogicalSize: const Size(400, 800),
      cornerRadiusDp: 48.0,
      isDark: true,
      tintColor: const Color(0x220A84FF),
      opticalMode: true,
      refractDp: LiquidGlassShader.opticalRefract,
      chromaticDp: LiquidGlassShader.opticalChromatic,
      zoom: LiquidGlassShader.opticalZoom,
      bevelDp: LiquidGlassShader.opticalBevel,
      widgetLogicalBounds: const Rect.fromLTWH(40, 200, 300, 120),
    );
    expect(filter, isNotNull);
  });
}
