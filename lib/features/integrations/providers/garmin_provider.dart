/// @file garmin_provider.dart
/// @description Riverpod-Provider und Service-Schicht für die offizielle Garmin-Connect-OAuth-2.0-PKCE-Integration.
///
/// Steuert den Status-Stream (`integrationStatus/garmin`), den Start/Abbruch/Abschluss der
/// OAuth-2.0-PKCE-Autorisierung (inkl. Legacy-OAuth-1.0a-Abwärtskompatibilität) über Cloud Functions
/// in `europe-west3`, den Browser-Launch sowie verständliche lokalisierbare Fehlermeldungen.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../auth/providers/auth_provider.dart';
import '../models/garmin_status.dart';
import '../services/garmin_web_callback_bridge.dart';

/// Live-Stream des öffentlichen Garmin-Verbindungsstatus aus `users/{uid}/integrationStatus/garmin`.
/// Reagiert reaktiv auf `authStateChangesProvider` und `authSessionEpochProvider`,
/// damit Konto-Wechsel und Dev-Auto-Login den Stream ohne Cache-Leak aktualisieren.
final garminStatusStreamProvider =
    StreamProvider.autoDispose<GarminStatus>((ref) {
  ref.watch(authSessionEpochProvider);
  if (Firebase.apps.isEmpty) {
    return Stream.value(const GarminStatus());
  }
  final user = ref.watch(authStateChangesProvider).valueOrNull ??
      FirebaseAuth.instance.currentUser;
  if (user == null) {
    return Stream.value(const GarminStatus());
  }

  return FirebaseFirestore.instance
      .collection('users')
      .doc(user.uid)
      .collection('integrationStatus')
      .doc('garmin')
      .snapshots()
      .map((doc) => GarminStatus.fromMap(doc.data()));
});

/// Stellt die zentrale [GarminService]-Instanz für UI und Onboarding bereit.
final garminServiceProvider = Provider<GarminService>((ref) {
  return GarminService();
});

/// Ergebnis beim Start einer neuen Garmin-OAuth-2.0-PKCE-Sitzung.
class GarminAuthStartResult {
  /// Von `garminAuthStart` erzeugter CSRF-`state` (OAuth 2.0).
  final String? state;

  /// Abwärtskompatibles Sitzungs-Token (entspricht bei OAuth 2.0 dem `state`).
  final String? oauthToken;

  /// Authentifizierungs-Generation (`'OAUTH2'`).
  final String authVersion;

  /// Vollständige Garmin-Connect-Autorisierungs-URL (`connect.garmin.com/oauth2Confirm?...`).
  final String authUrl;

  /// Erzeugt ein unveränderliches Startergebnis.
  const GarminAuthStartResult({
    required this.authUrl,
    this.state,
    this.oauthToken,
    this.authVersion = 'OAUTH2',
  });
}

/// Signatur für einen injizierbaren URL-Launcher (ermöglicht deterministische Unit-Tests).
typedef GarminUrlLauncher = Future<bool> Function(
  Uri uri, {
  LaunchMode mode,
  String? webOnlyWindowName,
});

/// Service zur Kommunikation mit den Garmin-Cloud-Functions in `europe-west3`.
class GarminService {
  final FirebaseFunctions? _functionsOverride;
  final GarminUrlLauncher? _urlLauncherOverride;
  final bool? _isWebOverride;

  /// Erzeugt einen [GarminService] optional mit injizierter [FirebaseFunctions]-Instanz
  /// und optionalem URL-Launcher für automatisierte Tests.
  GarminService({
    FirebaseFunctions? functions,
    GarminUrlLauncher? urlLauncher,
    bool? isWebOverride,
  })  : _functionsOverride = functions,
        _urlLauncherOverride = urlLauncher,
        _isWebOverride = isWebOverride;

  /// Lazy-Zugriff auf die `europe-west3`-Functions-Instanz, damit Mocks ohne Firebase-Init lauffähig bleiben.
  FirebaseFunctions get _functions =>
      _functionsOverride ??
      FirebaseFunctions.instanceFor(region: 'europe-west3');

  /// Öffnet eine Garmin-Autorisierungs-URL ohne Popup-Blocker:
  /// - Auf Flutter Web (`kIsWeb`): Same-Tab-Redirect (`webOnlyWindowName: '_self'`),
  ///   damit Browser nach dem `await garminAuthStart` niemals ein Popup blockieren.
  /// - Auf Android/iOS: `LaunchMode.externalApplication` mit `inAppBrowserView`-Fallback.
  Future<void> launchAuthUrl(String authUrl) async {
    final uri = Uri.parse(authUrl);
    final useWebSameTab = _isWebOverride ?? kIsWeb;
    final launcher = _urlLauncherOverride ??
        (
          Uri target, {
          LaunchMode mode = LaunchMode.platformDefault,
          String? webOnlyWindowName,
        }) =>
            launchUrl(
              target,
              mode: mode,
              webOnlyWindowName: webOnlyWindowName,
            );

    if (useWebSameTab) {
      if (kIsWeb) {
        GarminWebCallbackBridge.markWebOAuthStart();
      }
      final redirected = await launcher(
        uri,
        mode: LaunchMode.platformDefault,
        webOnlyWindowName: '_self',
      );
      if (!redirected) {
        throw Exception(
          'Weiterleitung zu Garmin Connect konnte nicht gestartet werden.',
        );
      }
      return;
    }

    final launched = await launcher(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched) {
      final fallbackLaunched = await launcher(
        uri,
        mode: LaunchMode.inAppBrowserView,
      );
      if (!fallbackLaunched) {
        throw Exception(
          'Browser für Garmin-Login konnte nicht geöffnet werden.',
        );
      }
    }
  }

  /// Startet den OAuth-2.0-PKCE-Flow bei Garmin Connect, öffnet den Browser und gibt
  /// `state` sowie `authUrl` zurück (z. B. für „Browser erneut öffnen“).
  Future<GarminAuthStartResult?> startGarminAuthSession() async {
    final callable = _functions.httpsCallable('garminAuthStart');
    final result = await callable.call();
    final data = result.data as Map?;
    final authUrl = data?['authUrl'] as String?;
    final state = data?['state'] as String?;
    final oauthToken = (data?['oauthToken'] as String?) ?? state;
    final authVersion = (data?['authVersion'] as String?) ?? 'OAUTH2';

    if (authUrl != null && authUrl.isNotEmpty) {
      await launchAuthUrl(authUrl);
      return GarminAuthStartResult(
        authUrl: authUrl,
        state: state ?? oauthToken,
        oauthToken: oauthToken,
        authVersion: authVersion,
      );
    }
    return null;
  }

  /// Abwärtskompatibler Wrapper für Onboarding-Flows; gibt das Sitzungs-Token (`state`) zurück.
  Future<String?> startGarminAuth() async {
    final session = await startGarminAuthSession();
    return session?.state ?? session?.oauthToken;
  }

  /// Bricht eine noch nicht bestätigte Garmin-Anmeldung sauber im Backend ab
  /// und bereinigt temporäre PKCE-/OAuth-Reste (`DISCONNECTED` bzw. Timeout-Hinweis).
  Future<void> cancelGarminAuth({String reason = 'cancelled'}) async {
    if (kIsWeb) {
      GarminWebCallbackBridge.clearPendingWebCallback();
    }
    final callable = _functions.httpsCallable('garminAuthCancel');
    await callable.call({'reason': reason});
  }

  /// Schließt die offizielle Garmin-OAuth-2.0-PKCE-Autorisierung mit `code` und `state` ab.
  /// Fällt bei reinen Legacy-Parametern automatisch auf [completeGarminAuth] zurück.
  Future<void> completeGarminOAuth2({
    required String code,
    String? state,
  }) async {
    final callable = _functions.httpsCallable('garminAuthCallback');
    final Map<String, dynamic> data = {
      'code': code,
      if (state != null && state.isNotEmpty) 'state': state,
    };
    await callable.call(data);
    if (kIsWeb) {
      GarminWebCallbackBridge.clearPendingWebCallback();
    }
  }

  /// Abwärtskompatible Methode für Legacy-Verifier und bestehende V1.0.3-Widget-Tests.
  Future<void> completeGarminAuth({
    required String oauthVerifier,
    String? oauthToken,
  }) async {
    final callable = _functions.httpsCallable('garminAuthCallback');
    final Map<String, dynamic> data = {
      'oauthVerifier': oauthVerifier,
      if (oauthToken != null && oauthToken.isNotEmpty) 'oauthToken': oauthToken,
    };
    await callable.call(data);
    if (kIsWeb) {
      GarminWebCallbackBridge.clearPendingWebCallback();
    }
  }

  /// Trennt die Garmin-Verbindung, deregistriert bei Garmin und löscht alle Tokens sowie Webhook-Indizes.
  Future<void> disconnectGarmin() async {
    if (kIsWeb) {
      GarminWebCallbackBridge.clearPendingWebCallback();
    }
    final callable = _functions.httpsCallable('garminDisconnect');
    await callable.call();
  }

  /// Fordert einen Aktivitäten- und Gesundheits-Backfill der letzten X Tage an (Standard 90 Tage).
  Future<void> triggerBackfill({int days = 90}) async {
    final callable = _functions.httpsCallable('requestGarminBackfill');
    await callable.call({'days': days});
  }

  /// Startet den V2.0.0 History-Garmin-Sync für bis zu 365 Tage in API-konformen
  /// 30-Tage-Fenstern (mit Rate-Limit-Schutz und lokaler Emulator-Unterstützung).
  Future<Map<String, dynamic>> triggerHistorySync({int days = 180}) async {
    final callable = _functions.httpsCallable('requestGarminHistorySync');
    final result = await callable.call({'days': days});
    return Map<String, dynamic>.from(result.data as Map);
  }

  /// Führt eine sofortige aktive REST-Pull-Synchronisation aller Aktivitäten
  /// und Gesundheitsdaten durch und speichert sie direkt in Firestore & Storage.
  Future<Map<String, dynamic>> syncActivitiesNow({int days = 90}) async {
    final callable = _functions.httpsCallable('syncGarminActivitiesNow');
    final result = await callable.call({'days': days});
    return Map<String, dynamic>.from(result.data as Map);
  }

  /// Übersetzt technische Cloud-Function- oder Netzwerkfehler in verständliches Deutsch.
  static String resolveErrorMessage(Object error) {
    if (error is FirebaseFunctionsException) {
      switch (error.code) {
        case 'cancelled':
          return 'Garmin-Autorisierung wurde im Browser abgebrochen.';
        case 'not-found':
          return 'Keine offene Garmin-Anmeldesitzung gefunden. Bitte starte den Vorgang erneut.';
        case 'failed-precondition':
          return error.message ??
              'Die Garmin-Sitzung ist veraltet oder noch nicht konfiguriert.';
        case 'unauthenticated':
          return 'Bitte melde dich zuerst erneut bei ORBIT an.';
        case 'deadline-exceeded':
          return 'Garmin-Sitzung ist abgelaufen oder Garmin hat nicht rechtzeitig geantwortet.';
        default:
          return error.message ?? 'Verbindung zu Garmin fehlgeschlagen.';
      }
    }
    return error.toString().replaceFirst('Exception: ', '');
  }
}
