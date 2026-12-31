/// @file garmin_status.dart
/// @description Datenmodell für den Verbindungs- und Synchronisationsstatus von Garmin Connect
/// inklusive OAuth-2.0-PKCE-Metadaten (`authVersion`, `permissions`, `code`, `state`).
library;

/// Verbindungszustände der Garmin-Connect-Integration in Firestore (`integrationStatus/garmin`).
enum GarminConnectionState {
  /// Keine aktive Verknüpfung vorhanden.
  disconnected,

  /// OAuth-2.0-PKCE-Anfrage wurde gestartet; Wartezeit auf Nutzerbestätigung im Browser.
  connecting,

  /// Dauerhafte OAuth-Tokens hinterlegt; Synchronisation aktiv.
  connected,

  /// Fehler oder Zeitüberschreitung beim letzten Verbindungs- bzw. Sync-Versuch.
  error,
}

/// Repräsentiert den öffentlichen Synchronisations- und Verbindungsstatus eines Athleten für Garmin Connect.
class GarminStatus {
  /// Aktueller Verbindungszustand.
  final GarminConnectionState state;

  /// Eindeutige Garmin-Nutzer-ID (für Push-Webhook-Zuordnung).
  final String? garminUserId;

  /// Verwendete Authentifizierungs-Generation (`'OAUTH2'` oder Legacy `'OAUTH1'`).
  final String authVersion;

  /// Vom Athleten in Garmin Connect erteilte Datenfreigaben (z. B. `ACTIVITY_EXPORT`, `HEALTH_EXPORT`).
  final List<String> permissions;

  /// Zeitpunkt der erfolgreichen Kopplung.
  final DateTime? connectedAt;

  /// Zeitpunkt, zu dem der letzte offene Verbindungsversuch gestartet wurde.
  final DateTime? authStartedAt;

  /// Zeitpunkt der letzten abgeschlossenen Aktivitäts- oder Health-Synchronisation.
  final DateTime? lastSyncAt;

  /// Anzahl der beim letzten Lauf synchronisierten Aktivitäten.
  final int lastSyncCount;

  /// Menschlesbare Statusmeldung des letzten Synchronisationslaufs.
  final String? lastSyncMessage;

  /// Gibt an, ob aktuell ein historischer Backfill über Garmin läuft.
  final bool isBackfillInProgress;

  /// Anzahl bisher über den Backfill eingegangener Aktivitäten.
  final int receivedActivities;

  /// Anzahl bisher über den Backfill eingegangener Gesundheitstage.
  final int receivedHealthDays;

  /// Ziel-Zeitraum des angeforderten Backfills in Tagen.
  final int targetDays;

  /// Aktueller Status-Code des historischen Backfills (`IDLE`, `IN_PROGRESS`, `COMPLETED`, `RATE_LIMITED`, `SIMULATED_COMPLETED`).
  final String backfillState;

  /// Anzahl bereits abgeschlossener 30-Tage-Fenster im historischen Sync.
  final int backfillCompletedWindows;

  /// Gesamtanzahl der 30-Tage-Fenster im historischen Sync.
  final int backfillTotalWindows;

  /// Startzeitpunkt des historischen Backfill-Zeitraums.
  final DateTime? backfillFrom;

  /// Endzeitpunkt des historischen Backfill-Zeitraums.
  final DateTime? backfillTo;

  /// Optionale Hinweise zum Backfill (z. B. Rate-Limit-Hinweis oder Emulator-Simulation).
  final String? backfillNotes;

  /// `true`, wenn der Backfill lokal im Emulator simuliert wurde.
  final bool isBackfillSimulated;

  /// Verständliche Fehlermeldung bei Verbindungs- oder Sync-Problemen.
  final String? errorMessage;

  /// Erzeugt ein unveränderliches [GarminStatus]-Objekt.
  const GarminStatus({
    this.state = GarminConnectionState.disconnected,
    this.garminUserId,
    this.authVersion = 'OAUTH2',
    this.permissions = const [],
    this.connectedAt,
    this.authStartedAt,
    this.lastSyncAt,
    this.lastSyncCount = 0,
    this.lastSyncMessage,
    this.isBackfillInProgress = false,
    this.receivedActivities = 0,
    this.receivedHealthDays = 0,
    this.targetDays = 90,
    this.backfillState = 'IDLE',
    this.backfillCompletedWindows = 0,
    this.backfillTotalWindows = 0,
    this.backfillFrom,
    this.backfillTo,
    this.backfillNotes,
    this.isBackfillSimulated = false,
    this.errorMessage,
  });

  /// Wandelt Firestore-`Timestamp`, ISO-Strings oder `DateTime` sicher in ein [DateTime] um.
  static DateTime? _parseTimestamp(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    try {
      final dynamic converted = (raw as dynamic).toDate();
      if (converted is DateTime) return converted;
    } catch (_) {
      // Fallback über String-Parsing für sonstige Datumsformate.
    }
    return DateTime.tryParse(raw.toString());
  }

  /// Erstellt eine [GarminStatus]-Instanz aus einem Firestore-Dokument.
  factory GarminStatus.fromMap(Map<String, dynamic>? data) {
    if (data == null) return const GarminStatus();

    final stateStr = data['state'] as String?;
    final GarminConnectionState state;
    switch (stateStr) {
      case 'CONNECTED':
        state = GarminConnectionState.connected;
        break;
      case 'CONNECTING':
        state = GarminConnectionState.connecting;
        break;
      case 'ERROR':
        state = GarminConnectionState.error;
        break;
      default:
        state = GarminConnectionState.disconnected;
    }

    final backfillData = data['backfill'] as Map<String, dynamic>?;
    final backfillState = (backfillData?['state'] as String?) ?? 'IDLE';
    final isBackfill = backfillState == 'IN_PROGRESS';
    final receivedActivities =
        (backfillData?['receivedActivities'] as num?)?.toInt() ?? 0;
    final receivedHealthDays =
        (backfillData?['receivedHealthDays'] as num?)?.toInt() ?? 0;
    final targetDays = (backfillData?['targetDays'] as num?)?.toInt() ?? 90;
    final completedWindows =
        (backfillData?['completedWindows'] as num?)?.toInt() ?? 0;
    final totalWindows =
        (backfillData?['totalWindows'] as num?)?.toInt() ??
            (backfillData?['chunksRequested'] as num?)?.toInt() ??
            0;

    final rawPerms = data['permissions'];
    final permissions = rawPerms is List
        ? rawPerms
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];

    final rawAuthVersion = (data['authVersion'] as String?)?.trim();
    // V1-Bestandsverbindungen ohne explizites `authVersion`-Feld stammen aus OAuth 1.0a
    // und dürfen nicht blind als `'OAUTH2'` klassifiziert werden.
    final resolvedAuthVersion = (rawAuthVersion != null && rawAuthVersion.isNotEmpty)
        ? rawAuthVersion
        : (state == GarminConnectionState.connected ? 'OAUTH1_LEGACY' : 'OAUTH2');

    return GarminStatus(
      state: state,
      garminUserId: data['garminUserId'] as String?,
      authVersion: resolvedAuthVersion,
      permissions: permissions,
      connectedAt: _parseTimestamp(data['connectedAt']),
      authStartedAt: _parseTimestamp(data['authStartedAt']),
      lastSyncAt: _parseTimestamp(data['lastSyncAt']),
      lastSyncCount: (data['lastSyncCount'] as num?)?.toInt() ?? 0,
      lastSyncMessage: data['lastSyncMessage'] as String?,
      isBackfillInProgress: isBackfill,
      receivedActivities: receivedActivities,
      receivedHealthDays: receivedHealthDays,
      targetDays: targetDays,
      backfillState: backfillState,
      backfillCompletedWindows: completedWindows,
      backfillTotalWindows: totalWindows,
      backfillFrom: _parseTimestamp(backfillData?['from']),
      backfillTo: _parseTimestamp(backfillData?['to']),
      backfillNotes: backfillData?['notes'] as String?,
      isBackfillSimulated: backfillData?['simulated'] == true,
      errorMessage: data['errorMessage'] as String?,
    );
  }
}

/// Normalisierte Parameter eines Garmin-OAuth-2.0- (bzw. Legacy-1.0a-) Callbacks aus Deep-Link oder Web-URL.
class GarminCallbackParams {
  /// Offizieller OAuth-2.0-Autorisierungscode (`code`).
  final String? code;

  /// Zugehöriger OAuth-2.0-CSRF-State (`state`).
  final String? state;

  /// Abwärtskompatibler Legacy-`oauth_verifier` (null bei Abbruch, fehlendem Parameter oder `'null'`).
  final String? verifier;

  /// Optionaler Legacy-`oauth_token`.
  final String? token;

  /// Verständlicher Abbruch-/Fehlercode (z. B. `'cancelled'` oder `'access_denied'`).
  final String? error;

  /// Erzeugt ein unveränderliches Ergebnis-Objekt.
  const GarminCallbackParams({
    this.code,
    this.state,
    this.verifier,
    this.token,
    this.error,
  });

  /// Gibt `true` zurück, wenn ein valider OAuth-2.0-Autorisierungscode vorliegt.
  bool get hasValidCode => code != null && code!.isNotEmpty;

  /// Gibt `true` zurück, wenn ein valider Legacy-Verifier vorliegt.
  bool get hasValidVerifier => verifier != null && verifier!.isNotEmpty;

  /// Gibt `true` zurück, wenn entweder ein OAuth-2.0-`code` oder ein Legacy-`verifier` vorliegt.
  bool get hasValidAuthorization => hasValidCode || hasValidVerifier;

  /// Gibt `true` zurück, wenn der Vorgang explizit abgebrochen oder fehlerhaft war.
  bool get isCancelledOrError => error != null && error!.isNotEmpty;
}

/// Extrahiert und bereinigt Garmin-Callback-Parameter (`code`, `state`, `oauth_verifier`, `oauth_token`, `error`/`denied`)
/// deterministisch aus einer eingehenden Deep-Link- oder Web-Router-URI.
GarminCallbackParams parseGarminCallbackUri(Uri uri) {
  final rawCode = (uri.queryParameters['code'] ?? '').trim();
  final rawState = (uri.queryParameters['state'] ?? '').trim();
  final rawToken = (uri.queryParameters['oauth_token'] ?? '').trim();
  final rawVerifier = (uri.queryParameters['oauth_verifier'] ?? '').trim();
  final rawDenied = (uri.queryParameters['denied'] ?? '').trim();
  final rawError = (uri.queryParameters['error'] ?? '').trim();

  final cleanState = rawState.isNotEmpty ? rawState : null;
  final cleanToken = rawToken.isNotEmpty ? rawToken : null;

  bool isInvalidValue(String val) {
    final lower = val.toLowerCase();
    return lower == 'null' ||
        lower == 'undefined' ||
        lower == 'denied' ||
        lower == 'access_denied';
  }

  if (rawDenied.isNotEmpty ||
      rawError.isNotEmpty ||
      (rawCode.isNotEmpty && isInvalidValue(rawCode)) ||
      (rawVerifier.isNotEmpty && isInvalidValue(rawVerifier))) {
    return GarminCallbackParams(
      state: cleanState,
      token: cleanToken,
      error: rawError.isNotEmpty
          ? rawError
          : (rawDenied.isNotEmpty ? rawDenied : 'cancelled'),
    );
  }

  return GarminCallbackParams(
    code: rawCode.isNotEmpty ? rawCode : null,
    state: cleanState,
    verifier: rawVerifier.isNotEmpty ? rawVerifier : null,
    token: cleanToken,
  );
}
