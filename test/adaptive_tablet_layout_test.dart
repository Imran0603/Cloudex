import 'package:cloudex/main.dart';
import 'package:cloudex/screens/friends_sharing_screen.dart';
import 'package:cloudex/screens/home_screen.dart';
import 'package:cloudex/services/account_service.dart';
import 'package:cloudex/services/appearance_service.dart';
import 'package:cloudex/services/cloud_state.dart';
import 'package:cloudex/services/remote_ui_config_service.dart';
import 'package:cloudex/widgets/adaptive_layout.dart';
import 'package:cloudex/widgets/liquid_navbar.dart';
import 'package:cloudex/widgets/liquid_optical_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrapWithProviders({
  required Widget child,
  required Size viewport,
}) {
  SharedPreferences.setMockInitialValues({});
  final cloud = CloudState();
  final appearance = AppearanceService();
  final remote = RemoteUiConfigService();
  final account = AccountService.instance;

  return MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: cloud),
      ChangeNotifierProvider.value(value: appearance),
      ChangeNotifierProvider.value(value: remote),
      ChangeNotifierProvider.value(value: account),
    ],
    child: MediaQuery(
      data: MediaQueryData(size: viewport),
      child: MaterialApp(
        home: LiquidOpticalFieldScope(child: child),
      ),
    ),
  );
}

void main() {
  testWidgets('AdaptiveLayout switches RootNavigationContainer between TabletNavigationRail and LiquidNavBar', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrapWithProviders(
        viewport: const Size(1280, 800),
        child: const RootNavigationContainer(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(TabletNavigationRail), findsOneWidget);
    expect(find.byType(LiquidNavBar), findsNothing);
    expect(find.text('WORKSPACES'), findsOneWidget);
    expect(find.text('Cloudhat Chat'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('HomeScreen renders 2-column Bento dashboard on 1280x800 tablet', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrapWithProviders(
        viewport: const Size(1280, 800),
        child: const Scaffold(body: HomeScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Recent Files'), findsOneWidget);
    expect(find.text('Cloudhat & Linked Devices'), findsOneWidget);
    expect(find.text('Courses, Notes & BTX'), findsOneWidget);
    expect(find.text('Live Desktop Sync'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('FriendsSharingScreen renders split-pane detail welcome on tablet width', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrapWithProviders(
        viewport: const Size(1280, 800),
        child: const FriendsSharingScreen(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Messages'), findsWidgets);
    expect(find.text('Cloudhat Messages'), findsOneWidget);
  });
}
