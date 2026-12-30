/// Datei-Header: `test/features/auth/forgot_password_hardening_test.dart`
/// Zweck: Verifiziert V2.0.3 Punkt 1 („Passwort vergessen“):
/// 1. Keine Account-Enumeration: Erfolg und `user-not-found` liefern exakt
///    dieselbe neutrale Bestätigungsmeldung (DE & EN).
/// 2. Cooldown-Schutz verhindert direkt aufeinanderfolgende Mehrfach-Anfragen.
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/features/auth/providers/auth_provider.dart';
import 'package:orbit/features/auth/screens/login_screen.dart';

class _StubAuthService implements AuthService {
  final String? throwFirebaseErrorCode;
  int resetCallCount = 0;
  String? lastEmail;

  _StubAuthService({this.throwFirebaseErrorCode});

  @override
  Future<void> resetPassword(String email) async {
    resetCallCount += 1;
    lastEmail = email;
    if (throwFirebaseErrorCode != null) {
      throw FirebaseAuthException(code: throwFirebaseErrorCode!);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const expectedDeMessage =
      'Falls ein Konto mit dieser E-Mail existiert, haben wir dir einen Link zum Zurücksetzen gesendet.';

  testWidgets(
    'Erfolg und user-not-found liefern exakt dieselbe neutrale Meldung (Anti-Enumeration) + Cooldown greift',
    (tester) async {
      // Fall A: Bekannte E-Mail (Erfolg)
      final authSuccess = _StubAuthService();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authServiceProvider.overrideWithValue(authSuccess)],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('login_forgot_password_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('forgot_password_email_field')),
        'bekannt@orbit.training',
      );
      await tester.tap(find.byKey(const Key('forgot_password_submit_button')));
      await tester.pumpAndSettle();

      expect(authSuccess.resetCallCount, 1);
      expect(find.text(expectedDeMessage), findsOneWidget);

      // Direktes erneutes Anfordern wird durch Cooldown geblockt (kein 2. Call)
      await tester.tap(find.byKey(const Key('login_forgot_password_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('forgot_password_email_field')),
        'bekannt@orbit.training',
      );
      await tester.tap(find.byKey(const Key('forgot_password_submit_button')));
      await tester.pump();

      expect(authSuccess.resetCallCount, 1);
      expect(find.textContaining('Bitte warte noch'), findsOneWidget);

      // Fall B: Unbekannte E-Mail (`user-not-found`) → exakt dieselbe neutrale Meldung!
      final authNotFound =
          _StubAuthService(throwFirebaseErrorCode: 'user-not-found');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authServiceProvider.overrideWithValue(authNotFound)],
          child: MaterialApp(
            key: UniqueKey(),
            theme: AppTheme.darkTheme,
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('login_forgot_password_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('forgot_password_email_field')),
        'unbekannt@orbit.training',
      );
      await tester.tap(find.byKey(const Key('forgot_password_submit_button')));
      await tester.pumpAndSettle();

      expect(authNotFound.resetCallCount, 1);
      expect(find.text(expectedDeMessage), findsOneWidget);
    },
  );

  testWidgets(
    'Echte Firebase-Fehler (z. B. unauthorized-continue-uri / too-many-requests) werden NICHT verschluckt sondern angezeigt',
    (tester) async {
      final authBrokenConfig = _StubAuthService(
        throwFirebaseErrorCode: 'unauthorized-continue-uri',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authServiceProvider.overrideWithValue(authBrokenConfig)],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('login_forgot_password_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('forgot_password_email_field')),
        'tim@orbit.training',
      );
      await tester.tap(find.byKey(const Key('forgot_password_submit_button')));
      await tester.pumpAndSettle();

      expect(authBrokenConfig.resetCallCount, 1);
      // Dialog bleibt offen und zeigt den echten Fehler (keine Fake-Erfolgs-SnackBar!)
      expect(find.text(expectedDeMessage), findsNothing);
      expect(find.textContaining('Rückleitungs-Konfiguration'), findsOneWidget);
    },
  );
}
