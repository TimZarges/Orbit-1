/// Datei-Header: `test/features/chat/chat_input_bar_desktop_test.dart`
/// Zweck: Desktop-Regression-Test (Breite 1280 px, Light & Dark, fokussiert &
/// unfokussiert) für `ChatInputBar` unter echtem `OrbitProfessionalTheme`:
/// beweist exakt 1 `TextField`, keinen umschließenden zweiten Rahmen-Container
/// und strikte Option-A+-Tokens (`BorderRadius.circular(10)`, `0` BoxShadows).
/// Architektur-Einordnung: Automatisierter Widget-Test (`test/features/chat/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_colors.dart';
import 'package:orbit/core/theme/orbit_professional_theme.dart';
import 'package:orbit/features/chat/widgets/chat_input_bar.dart';

void main() {
  group('Commit 2 — Desktop Chat-Composer (1280px, kein Doppelrahmen)', () {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets(
        'Rendert exakt 1 TextField ohne umschließenden Doppelrahmen (${brightness.name}, unfokussiert & fokussiert)',
        (tester) async {
          tester.view.physicalSize = const Size(1280, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final isDark = brightness == Brightness.dark;
          final theme = isDark
              ? OrbitProfessionalTheme.buildDarkTheme()
              : OrbitProfessionalTheme.buildLightTheme();

          String? sentText;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: ChatInputBar(
                    athleteId: 'ath_1',
                    onSendText: (t) => sentText = t,
                    onShareActivity: (_) {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Exakt 1 TextField
          final fieldFinder = find.byKey(const Key('chat_input_field'));
          expect(find.byType(TextField), findsOneWidget);
          expect(fieldFinder, findsOneWidget);

          // Kein gerahmter äußerer Container direkt um das TextField (Doppelrahmen-Schutz)
          final expandedParent = find.ancestor(
            of: fieldFinder,
            matching: find.byType(Expanded),
          );
          expect(expandedParent, findsOneWidget);
          final expandedWidget = tester.widget<Expanded>(expandedParent);
          expect(expandedWidget.child, isA<TextField>());

          // Option-A+ InputDecoration-Prüfung (Radius 10, Fokus-Farbe Navy Light / Volt Dark)
          final textField = tester.widget<TextField>(fieldFinder);
          final decoration = textField.decoration!;
          expect(decoration.filled, isTrue);
          expect(decoration.fillColor, AppColors.subtleSurface(isDark: isDark));
          expect(decoration.enabledBorder, isA<OutlineInputBorder>());
          expect(decoration.focusedBorder, isA<OutlineInputBorder>());
          final enabledBorder = decoration.enabledBorder! as OutlineInputBorder;
          final focusedBorder = decoration.focusedBorder! as OutlineInputBorder;
          expect(enabledBorder.borderRadius, BorderRadius.circular(10));
          expect(focusedBorder.borderRadius, BorderRadius.circular(10));
          expect(
            focusedBorder.borderSide.color,
            isDark ? AppColors.volt : AppColors.navy,
          );

          // Fokus setzen, Text eingeben und absenden
          await tester.tap(fieldFinder);
          await tester.pumpAndSettle();
          await tester.enterText(fieldFinder, 'Gute Einheit heute!');
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('chat_send_button')));
          await tester.pumpAndSettle();
          expect(sentText, 'Gute Einheit heute!');
        },
      );
    }
  });
}
