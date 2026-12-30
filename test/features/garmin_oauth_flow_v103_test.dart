/// @file garmin_oauth_flow_v103_test.dart
/// @description Tests für URI-Parsing, Statusmodell, entschlackte 1-Button-UI
/// und `COLOR_SYSTEM_V1`-Konformität des `GarminConnectionScreen`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_colors.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/providers/activities_provider.dart';
import 'package:orbit/features/integrations/models/garmin_status.dart';
import 'package:orbit/features/integrations/providers/garmin_provider.dart';
import 'package:orbit/features/integrations/screens/garmin_connection_screen.dart';

/// Mock-Service ohne Firebase-Abhängigkeit zur deterministischen Prüfung aller Zustände.
class _FakeGarminService extends GarminService {
  int startCalls = 0;
  int disconnectCalls = 0;
  int completeOAuth2Calls = 0;
  String? lastCompletedCode;
  String? lastCompletedState;

  @override
  Future<GarminAuthStartResult?> startGarminAuthSession() async {
    startCalls++;
    return const GarminAuthStartResult(
      authUrl: 'https://connect.garmin.com/oauth2Confirm?state=state_1',
      state: 'state_1',
      oauthToken: 'state_1',
    );
  }

  @override
  Future<void> disconnectGarmin() async {
    disconnectCalls++;
  }

  @override
  Future<void> completeGarminOAuth2({
    required String code,
    String? state,
  }) async {
    completeOAuth2Calls++;
    lastCompletedCode = code;
    lastCompletedState = state;
  }
}

void main() {
  group('Garmin OAuth Flow — URI-Parsing & Statusmodell', () {
    test(
        'parseGarminCallbackUri extrahiert gültige Parameter und blockt null/denied',
        () {
      final validUri = Uri.parse(
        'orbit://oauth/garmin?oauth_token=tok_123&oauth_verifier=ver_456',
      );
      final valid = parseGarminCallbackUri(validUri);
      expect(valid.hasValidVerifier, isTrue);
      expect(valid.verifier, equals('ver_456'));
      expect(valid.token, equals('tok_123'));
      expect(valid.isCancelledOrError, isFalse);

      final nullVerifierUri = Uri.parse(
        'https://orbit-app-mvp.web.app/callback/garmin?oauth_token=tok_123&oauth_verifier=null',
      );
      final cancelledNull = parseGarminCallbackUri(nullVerifierUri);
      expect(cancelledNull.hasValidVerifier, isFalse);
      expect(cancelledNull.verifier, isNull);
      expect(cancelledNull.isCancelledOrError, isTrue);
      expect(cancelledNull.error, equals('cancelled'));

      final deniedUri =
          Uri.parse('orbit://oauth/garmin?denied=tok_123&error=access_denied');
      final denied = parseGarminCallbackUri(deniedUri);
      expect(denied.hasValidVerifier, isFalse);
      expect(denied.isCancelledOrError, isTrue);
      expect(denied.error, equals('access_denied'));
    });

    test(
        'GarminStatus.fromMap parst CONNECTING, ERROR, authStartedAt und errorMessage',
        () {
      final startedAt = DateTime.now().toUtc().toIso8601String();
      final connectingStatus = GarminStatus.fromMap({
        'state': 'CONNECTING',
        'authStartedAt': startedAt,
      });
      expect(connectingStatus.state, GarminConnectionState.connecting);
      expect(connectingStatus.authStartedAt, isNotNull);

      final errorStatus = GarminStatus.fromMap({
        'state': 'ERROR',
        'errorMessage': 'Sitzung abgelaufen',
      });
      expect(errorStatus.state, GarminConnectionState.error);
      expect(errorStatus.errorMessage, equals('Sitzung abgelaufen'));
    });
  });

  group('GarminConnectionScreen — Vereinfachte 1-Button-UI & Reload-Festigkeit',
      () {
    testWidgets(
        'zeigt im nicht verbundenen Zustand NUR Status + „Mit Garmin verbinden“ (keine Code-Felder oder Popup-Fallbacks)',
        (WidgetTester tester) async {
      final fakeService = _FakeGarminService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            garminServiceProvider.overrideWithValue(fakeService),
            garminStatusStreamProvider.overrideWith(
              (ref) => Stream.value(const GarminStatus()),
            ),
          ],
          child: const MaterialApp(
            home: GarminConnectionScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nicht verbunden'), findsOneWidget);
      expect(find.byKey(const Key('garmin_connect_button')), findsOneWidget);
      expect(find.text('Mit Garmin verbinden'), findsOneWidget);

      // Keine umständlichen Zwischenschritte, keine manuellen Code-Felder, kein „Browser erneut öffnen“
      expect(find.byKey(const Key('garmin_verifier_textfield')), findsNothing);
      expect(find.byKey(const Key('garmin_reopen_browser_button')), findsNothing);
      expect(find.byKey(const Key('garmin_paste_clipboard_button')), findsNothing);
      expect(find.byKey(const Key('garmin_waiting_card')), findsNothing);

      await tester.tap(find.byKey(const Key('garmin_connect_button')));
      await tester.pumpAndSettle();
      expect(fakeService.startCalls, equals(1));
    });

    testWidgets(
        'zeigt nach HTTP-302-Rückkehr (?garmin=connected) nach komplettem Page-Reload sofort Verbunden + Bestätigung ohne In-Memory-State',
        (WidgetTester tester) async {
      final fakeService = _FakeGarminService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            garminServiceProvider.overrideWithValue(fakeService),
            garminStatusStreamProvider.overrideWith(
              (ref) => Stream.value(
                const GarminStatus(
                  state: GarminConnectionState.connected,
                  garminUserId: 'garmin_42',
                ),
              ),
            ),
            activitiesProvider.overrideWith(
              (ref) => Stream.value(<Activity>[]),
            ),
          ],
          child: const MaterialApp(
            home: GarminConnectionScreen(
              initialGarminResult: 'connected',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Kein erneuter Token-Austausch nötig, da der Server das per 302 bereits erledigt hat
      expect(fakeService.completeOAuth2Calls, equals(0));
      expect(find.text('Verbunden'), findsOneWidget);
      expect(find.byKey(const Key('garmin_disconnect_button')), findsOneWidget);
      expect(
        find.textContaining('Erfolgreich mit Garmin verbunden!'),
        findsOneWidget,
      );
    });

    testWidgets(
        'zeigt bei serverseitigem Fehler-Redirect (?garmin=error&reason=session_expired) klare Fehlermeldung',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            garminStatusStreamProvider.overrideWith(
              (ref) => Stream.value(const GarminStatus()),
            ),
          ],
          child: const MaterialApp(
            home: GarminConnectionScreen(
              initialGarminResult: 'error',
              initialReason: 'session_expired',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('garmin_error_banner')), findsOneWidget);
      expect(find.textContaining('abgelaufen'), findsOneWidget);
    });

    testWidgets(
        'respektiert COLOR_SYSTEM_V1 (Light: Navy ohne Volt; Dark: Volt auf Tiefdunkel)',
        (WidgetTester tester) async {
      const disconnectedStatus = GarminStatus();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            garminStatusStreamProvider.overrideWith(
              (ref) => Stream.value(disconnectedStatus),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData.light(),
            home: const GarminConnectionScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final lightBtn = tester.widget<ElevatedButton>(
        find.byKey(const Key('garmin_connect_button')),
      );
      expect(
        lightBtn.style?.backgroundColor?.resolve(<WidgetState>{}),
        equals(AppColors.navy),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            garminStatusStreamProvider.overrideWith(
              (ref) => Stream.value(disconnectedStatus),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: const GarminConnectionScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final darkBtn = tester.widget<ElevatedButton>(
        find.byKey(const Key('garmin_connect_button')),
      );
      expect(
        darkBtn.style?.backgroundColor?.resolve(<WidgetState>{}),
        equals(AppColors.volt),
      );
    });
  });
}
