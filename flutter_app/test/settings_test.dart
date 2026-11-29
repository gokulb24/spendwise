import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:family_expense_tracker/screens/settings_screen.dart';
import 'package:family_expense_tracker/services/app_lock.dart';
import 'package:family_expense_tracker/theme/app_theme.dart';
import 'package:family_expense_tracker/theme/theme_controller.dart';

void main() {
  testWidgets('Settings rows open Appearance, Security and About pages',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
        appName: 'SpendWise',
        packageName: 'com.familyexpense.family_expense_tracker',
        version: '1.1.0',
        buildNumber: '2',
        buildSignature: '');
    final theme = ThemeController();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeController>.value(value: theme),
        ChangeNotifierProvider<AppLock>(create: (_) => AppLock()),
      ],
      child: MaterialApp(
        theme: buildAppTheme(ColorScheme.fromSeed(seedColor: kBrandSeed)),
        home: const SettingsScreen(),
      ),
    ));
    await tester.pumpAndSettle();

    // One row per section, each showing its current value.
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget); // light grey is the default
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('App lock off'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(find.text('SpendWise 1.1.0'), findsOneWidget);
    // No always-on Notifications section any more (a warning row appears
    // only when the phone has notifications blocked).
    expect(find.text('Notifications'), findsNothing);
    expect(find.byType(SegmentedButton<ThemeMode>), findsNothing);

    // Appearance page: Auto / Light / Dark choices.
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.text('Light'), findsOneWidget);
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(theme.mode, ThemeMode.dark);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Dark'), findsOneWidget); // row shows the new value

    // Security page has the app lock switch.
    await tester.tap(find.text('Security'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SwitchListTile, 'App lock'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // About page: version and licences.
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text('Version 1.1.0'), findsOneWidget);
    expect(find.text('Open-source licences'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
