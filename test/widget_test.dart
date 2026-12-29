import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/main.dart';
import 'package:cloudex/screens/cloudex_auth_screen.dart';
import 'package:cloudex/services/account_service.dart';
import 'package:cloudex/services/appearance_service.dart';
import 'package:cloudex/services/cloud_state.dart';
import 'package:cloudex/services/remote_ui_config_service.dart';
import 'package:provider/provider.dart';

import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('App shell builds with its required providers',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => CloudState()),
          ChangeNotifierProvider(create: (_) => RemoteUiConfigService()),
          ChangeNotifierProvider(create: (_) => AppearanceService()),
          ChangeNotifierProvider.value(value: AccountService.instance),
        ],
        child: const BytexCloudApp(
          homeOverride: Scaffold(body: Text('CloudEX')),
        ),
      ),
    );

    expect(find.text('CloudEX'), findsOneWidget);
  });

  testWidgets('First-time setup Auth Screen renders Welcome & Create Account flows',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final account = AccountService.instance;
    final appearance = AppearanceService();
    await appearance.initialize();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => CloudState()),
          ChangeNotifierProvider(create: (_) => RemoteUiConfigService()),
          ChangeNotifierProvider.value(value: appearance),
          ChangeNotifierProvider.value(value: account),
        ],
        child: MaterialApp(
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: ThemeMode.dark,
          home: const CloudeXAuthScreen(isFirstTimeSetup: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('CloudeX'), findsOneWidget);
    expect(find.text('Continue with Email'), findsOneWidget);
    expect(find.text('Continue with Phone Number'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue as Guest'), findsOneWidget);
    expect(find.text('Create New Account'), findsOneWidget);

    await tester.ensureVisible(find.text('Create New Account'));
    await tester.tap(find.text('Create New Account'));
    await tester.pumpAndSettle();
    expect(find.text('Join CloudeX and start your journey.'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
  });
}
