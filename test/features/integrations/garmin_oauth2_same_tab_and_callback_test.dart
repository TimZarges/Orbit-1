/// Datei-Header: `test/features/integrations/garmin_oauth2_same_tab_and_callback_test.dart`
/// Zweck: Verifiziert V2.0.3 Punkt 3 (Garmin OAuth 2.0 UX):
/// 1. Auf Flutter Web nutzt `launchAuthUrl` einen Same-Tab-Redirect (`_self`),
///    auf Mobile `LaunchMode.externalApplication` (kein Popup-Blocker).
/// 2. Eingehende Callback-Parameter (`code` + `state`) werden im
///    `GarminConnectionScreen` vollautomatisch ohne manuelles Kopieren
///    über `completeGarminOAuth2` verarbeitet und mit grüner Bestätigung quittiert.
/// 3. `parseGarminCallbackUri` extrahiert `code` & `state` aus Web- und Deep-Link-URLs.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/features/integrations/models/garmin_status.dart';
import 'package:orbit/features/integrations/providers/garmin_provider.dart';
import 'package:orbit/features/integrations/screens/garmin_connection_screen.dart';
import 'package:url_launcher/url_launcher.dart';

class _StubGarminService extends GarminService {
  String? completedCode;
  String? completedState;
  int completeCalls = 0;

  @override
  Future<void> completeGarminOAuth2({
    required String code,
    String? state,
    String? fallbackOauthToken,
  }) async {
    completeCalls += 1;
    completedCode = code;
    completedState = state;
  }

  @override
  Future<Map<String, dynamic>> syncActivitiesNow({int days = 90}) async {
    return {'count': 3};
  }
}

void main() {
  test(
    'launchAuthUrl nutzt Same-Tab-Redirect (_self) auf Web und externalApplication auf Mobile',
    () async {
      Uri? webUri;
      String? webTarget;
      final webService = GarminService(
        isWebOverride: true,
        urlLauncher: (
          uri, {
          mode = LaunchMode.platformDefault,
          webOnlyWindowName,
        }) async {
          webUri = uri;
          webTarget = webOnlyWindowName;
          return true;
        },
      );

      await webService.launchAuthUrl(
        'https://connect.garmin.com/oauth2Confirm?client_id=abc&state=xyz',
      );
      expect(webUri?.host, 'connect.garmin.com');
      expect(webTarget, '_self');

      LaunchMode? nativeMode;
      String? nativeTarget;
      final nativeService = GarminService(
        isWebOverride: false,
        urlLauncher: (
          uri, {
          mode = LaunchMode.platformDefault,
          webOnlyWindowName,
        }) async {
          nativeMode = mode;
          nativeTarget = webOnlyWindowName;
          return true;
        },
      );

      await nativeService.launchAuthUrl(
        'https://connect.garmin.com/oauth2Confirm?client_id=abc&state=xyz',
      );
      expect(nativeMode, LaunchMode.externalApplication);
      expect(nativeTarget, isNull);
    },
  );

  test(
    'parseGarminCallbackUri extrahiert code & state aus Web- und App-Callback-URIs',
    () {
      final webParams = parseGarminCallbackUri(
        Uri.parse(
          'https://orbit-app-mvp.web.app/callback/garmin?code=AUTH_CODE_42&state=STATE_99',
        ),
      );
      expect(webParams.code, 'AUTH_CODE_42');
      expect(webParams.state, 'STATE_99');
      expect(webParams.error, isNull);

      final appParams = parseGarminCallbackUri(
        Uri.parse('orbit://oauth/garmin?code=APP_CODE_7&state=STATE_7'),
      );
      expect(appParams.code, 'APP_CODE_7');
      expect(appParams.state, 'STATE_7');
    },
  );

  testWidgets(
    'GarminConnectionScreen tauscht code + state vollautomatisch ohne manuelles Kopieren ein',
    (tester) async {
      final stub = _StubGarminService();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            garminServiceProvider.overrideWithValue(stub),
            garminStatusStreamProvider.overrideWith(
              (ref) => Stream.value(
                const GarminStatus(state: GarminConnectionState.disconnected),
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const GarminConnectionScreen(
              initialCode: 'GARMIN_CODE_AUTO_123',
              initialState: 'GARMIN_STATE_456',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(stub.completeCalls, 1);
      expect(stub.completedCode, 'GARMIN_CODE_AUTO_123');
      expect(stub.completedState, 'GARMIN_STATE_456');
      expect(
        find.textContaining('Erfolgreich mit Garmin verbunden!'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'GarminConnectionScreen verarbeitet ?garmin=connected nach vollem Page-Reload ohne In-Memory-State',
    (tester) async {
      final stub = _StubGarminService();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            garminServiceProvider.overrideWithValue(stub),
            garminStatusStreamProvider.overrideWith(
              (ref) => Stream.value(
                const GarminStatus(
                  state: GarminConnectionState.connected,
                  garminUserId: 'garmin_srv_302',
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const GarminConnectionScreen(
              initialGarminResult: 'connected',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(stub.completeCalls, 0);
      expect(find.text('Verbunden'), findsOneWidget);
      expect(find.byKey(const Key('garmin_disconnect_button')), findsOneWidget);
      expect(find.byKey(const Key('garmin_verifier_textfield')), findsNothing);
      expect(
        find.textContaining('Erfolgreich mit Garmin verbunden!'),
        findsOneWidget,
      );
    },
  );
}
