import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/screens/onboarding_screen.dart';
import 'package:cloudex/services/typography_service.dart';
import 'package:cloudex/theme/learn_design_system.dart';

void main() {
  testWidgets('OnboardingScreen shows Skip button and completes on tap',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    bool completed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(
          onCompleted: () => completed = true,
        ),
      ),
    );

    expect(find.text('Skip'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(completed, isTrue);
    expect(await OnboardingScreen.hasCompleted(), isTrue);
  });

  test('Multilingual typography supports Chinese, Japanese, Korean, Arabic, Thai, Tamil', () {
    expect(TypographyService.containsCjk('你好世界 — 汉语课程'), isTrue);
    expect(TypographyService.containsCjk('日本語のコース'), isTrue);
    expect(TypographyService.containsCjk('한국어 강의'), isTrue);
    expect(TypographyService.containsCjk('Hello CloudeX'), isFalse);

    expect(
      TypographyService.detectTextDirection('مرحبا بكم في دورة اللغة العربية'),
      TextDirection.rtl,
    );
    expect(
      TypographyService.detectTextDirection('Chinese 中文 Course'),
      isNull,
    );

    final style = TypographyService.withMultilingualFallback(
      const TextStyle(fontSize: 15, letterSpacing: -0.3, height: 1.3),
      sampleText: '第一课：你好 (Nǐ hǎo)',
    );
    expect(style.fontFamilyFallback, contains('Noto Sans SC'));
    expect(style.fontFamilyFallback, contains('Noto Sans TC'));
    expect(style.fontFamilyFallback, contains('Noto Sans JP'));
    expect(style.fontFamilyFallback, contains('Noto Sans KR'));
    expect(style.fontFamilyFallback, contains('Noto Sans Arabic'));
    expect(style.fontFamilyFallback, contains('Noto Sans Thai'));
    expect(style.fontFamilyFallback, contains('Noto Sans Tamil'));
    expect(style.letterSpacing, 0.0);
    expect(style.height, greaterThanOrEqualTo(1.55));

    final learnStyle = LearnTypography.bodyReading(LearnColors.dark);
    expect(learnStyle.fontFamilyFallback, contains('Noto Sans SC'));
  });
}
