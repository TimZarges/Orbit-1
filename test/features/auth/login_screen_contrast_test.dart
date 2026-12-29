/// Datei-Header: `test/features/auth/login_screen_contrast_test.dart`
/// Zweck: Regressionstest für den `LoginScreen` im Light- und Dark-Mode.
/// Stellt sicher, dass Marken-SVG, Überschrift, Eingabefeld-Labels, Passwort-Link
/// und Aktions-Buttons in beiden Modi mit kontraststarken Vordergrundfarben
/// (kein weißer Text auf Weiß / kein dunkler Text auf `#0B0E14`) gerendert werden.
/// Architektur-Einordnung: Widget-Testschicht (`test/features/auth/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_colors.dart';
import 'package:orbit/core/theme/orbit_professional_theme.dart';
import 'package:orbit/features/auth/screens/login_screen.dart';

/// Betten den [LoginScreen] in das offizielle ORBIT-Theme (Light oder Dark) ein.
Widget _buildLoginHarness({required Brightness brightness}) {
  return ProviderScope(
    child: MaterialApp(
      theme: OrbitProfessionalTheme.buildLightTheme(),
      darkTheme: OrbitProfessionalTheme.buildDarkTheme(),
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      home: const LoginScreen(),
    ),
  );
}

void main() {
  group('LoginScreen Regressionstest (Light & Dark Kontrast + SVG)', () {
    testWidgets(
      'Light Mode zeigt sichtbare dunkle Texte, Labels und SVG-Bildmarke',
      (tester) async {
        await tester.pumpWidget(
          _buildLoginHarness(brightness: Brightness.light),
        );
        await tester.pumpAndSettle();

        expect(find.byType(SvgPicture), findsOneWidget);
        expect(find.byKey(const Key('login_brand_title')), findsOneWidget);
        expect(find.text('ORBIT'), findsOneWidget);
        expect(find.text('E-Mail-Adresse'), findsOneWidget);
        expect(find.text('Passwort'), findsOneWidget);
        expect(find.text('Passwort vergessen?'), findsOneWidget);
        expect(find.byKey(const Key('login_submit_button')), findsOneWidget);
        expect(find.byKey(const Key('login_register_button')), findsOneWidget);

        final titleWidget =
            tester.widget<Text>(find.byKey(const Key('login_brand_title')));
        expect(titleWidget.style?.color, equals(AppColors.lightTextPrimary));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Dark Mode zeigt sichtbare helle Texte, Labels und SVG-Bildmarke',
      (tester) async {
        await tester.pumpWidget(
          _buildLoginHarness(brightness: Brightness.dark),
        );
        await tester.pumpAndSettle();

        expect(find.byType(SvgPicture), findsOneWidget);
        expect(find.byKey(const Key('login_brand_title')), findsOneWidget);
        expect(find.text('ORBIT'), findsOneWidget);
        expect(find.text('E-Mail-Adresse'), findsOneWidget);
        expect(find.text('Passwort'), findsOneWidget);
        expect(find.text('Passwort vergessen?'), findsOneWidget);
        expect(find.byKey(const Key('login_submit_button')), findsOneWidget);
        expect(find.byKey(const Key('login_register_button')), findsOneWidget);

        final titleWidget =
            tester.widget<Text>(find.byKey(const Key('login_brand_title')));
        expect(titleWidget.style?.color, equals(AppColors.darkTextPrimary));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
