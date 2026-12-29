/// Datei-Header: `test/features/phase38_global_bug_beetle_test.dart`
/// Zweck: Widget-Tests zur Sicherstellung der V2.0.1-Vorgabe, dass kein schwebender
/// Bug-Käfer oder AppBar-Käfer-Icon sichtbar ist und „Fehler melden“ sauber über
/// die Einstellungen erreichbar bleibt.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/config/release_config.dart';
import 'package:orbit/features/beta_feedback/widgets/beta_bug_reporter_sheet.dart';
import 'package:orbit/features/settings/screens/settings_screen.dart';

void main() {
  tearDown(() {
    ReleaseConfig.resetTestingOverrides();
  });

  testWidgets(
      'Kein schwebender Bug-Käfer oder Topbar-Käfer; Fehler melden nur in Einstellungen',
      (tester) async {
    ReleaseConfig.overrideForTesting(v2: true);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: SettingsScreen(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // 1. Kein schwebender Overlay-Bug-Button und kein Topbar-Käfer-Icon
    expect(find.byKey(const Key('global_floating_bug_beetle')), findsNothing);
    expect(find.byKey(const Key('beta_bug_report_icon_button')), findsNothing);

    // 2. Fehler melden ist sauber in den Einstellungen erreichbar
    final settingsBugTile = find.byKey(const Key('settings_bug_report_tile'));
    await tester.scrollUntilVisible(settingsBugTile, 250);
    expect(settingsBugTile, findsOneWidget);

    await tester.tap(settingsBugTile);
    await tester.pumpAndSettle();

    expect(find.byType(BetaBugReporterSheet), findsOneWidget);
  });
}
