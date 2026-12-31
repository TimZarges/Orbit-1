/// Datei-Header: `lib/features/integrations/screens/garmin_connection_screen.dart`
/// Zweck: Schlanker Einstellungs- und Status-Screen für die offizielle
/// Garmin-Connect-OAuth-2.0-PKCE-Integration mit serverseitigem HTTP-302-Callback.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/integrations/screens/`).
/// Der komplette PKCE-State (`state` + `code_verifier`) liegt serverseitig in
/// Firestore (`garminOAuthStates/{state}`), sodass der Browser nach dem
/// Same-Tab-Redirect ohne In-Memory-Zustand und ohne manuelles Code-Kopieren
/// direkt auf `/settings/garmin?garmin=connected` zurückkehrt.
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/app_colors.dart';
import '../../activities/providers/activities_provider.dart';
import '../../home/providers/home_dashboard_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../models/garmin_status.dart';
import '../providers/garmin_provider.dart';

/// Schlanker Screen zur Verwaltung der Garmin-Connect-Kopplung.
///
/// Was: Zeigt genau einen klaren Status (*Verbunden* / *Nicht verbunden*) und
/// einen klaren primären Button (*„Mit Garmin verbinden“* bzw. *„Garmin trennen“*
/// samt optionaler Synchronisation).
/// Warum: Keine Zwischenschritte, keine manuellen Code-Felder und kein
/// Popup-Blocker-Fallback mehr nötig, da `/callback/garmin` den Token-Austausch
/// vollständig serverseitig über `garminOAuthHttpCallback` erledigt.
class GarminConnectionScreen extends ConsumerStatefulWidget {
  /// Ergebnis-Flag aus dem serverseitigen HTTP-302-Redirect (`connected`, `cancelled`, `error`).
  final String? initialGarminResult;

  /// Optionaler maschinenlesbarer Fehlergrund aus dem 302-Redirect (`session_expired`, etc.).
  final String? initialReason;

  /// Optionaler OAuth-2.0-Autorisierungscode (`code`) für native Deep-Link-Fallbacks.
  final String? initialCode;

  /// Optionaler zugehöriger OAuth-2.0-CSRF-State (`state`) für native Deep-Link-Fallbacks.
  final String? initialState;

  /// Optionaler Legacy-`oauth_verifier` (abwärtskompatibel für alte Deep-Links).
  final String? initialVerifier;

  /// Optionales Legacy-`oauth_token`.
  final String? initialToken;

  /// Optionaler Abbruch-/Fehlergrund aus einem Deep-Link.
  final String? initialError;

  /// Erstellt den Garmin-Verbindungsscreen.
  const GarminConnectionScreen({
    super.key,
    this.initialGarminResult,
    this.initialReason,
    this.initialCode,
    this.initialState,
    this.initialVerifier,
    this.initialToken,
    this.initialError,
  });

  @override
  ConsumerState<GarminConnectionScreen> createState() =>
      _GarminConnectionScreenState();
}

/// Verwaltet Ladezustände und verarbeitet einmalige Rückkehr-Parameter nach dem OAuth-Redirect.
class _GarminConnectionScreenState
    extends ConsumerState<GarminConnectionScreen> {
  bool _isLoading = false;
  bool _isSubmittingCallback = false;
  String? _localErrorMessage;
  String? _handledResultKey;
  /// Ausgewählter Zeitraum für den optionalen Rückwärts-Abruf (Standard: 7 Tage).
  int _selectedBackfillDays = 7;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _handleInitialParameters();
    });
  }

  @override
  void didUpdateWidget(GarminConnectionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialGarminResult != oldWidget.initialGarminResult ||
        widget.initialReason != oldWidget.initialReason ||
        widget.initialCode != oldWidget.initialCode ||
        widget.initialState != oldWidget.initialState ||
        widget.initialError != oldWidget.initialError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _handleInitialParameters();
      });
    }
  }

  /// Prüft, ob ein übergebener Code gültig ist (schließt `'null'`/`'denied'`/`'access_denied'` aus).
  bool _isValidCode(String? raw) {
    if (raw == null) return false;
    final trimmed = raw.trim().toLowerCase();
    return trimmed.isNotEmpty &&
        trimmed != 'null' &&
        trimmed != 'undefined' &&
        trimmed != 'denied' &&
        trimmed != 'access_denied';
  }

  /// Übersetzt maschinenlesbare Fehlergründe des serverseitigen Callbacks verständlich.
  String _localizeCallbackReason(String? reason, {required bool isEn}) {
    switch (reason) {
      case 'session_expired':
        return isEn
            ? 'The Garmin login session expired (10 min). Please connect again.'
            : 'Die Garmin-Anmeldesitzung ist abgelaufen (10 Min.). Bitte starte die Verbindung erneut.';
      case 'session_not_found':
      case 'invalid_state':
        return isEn
            ? 'The Garmin login session could not be verified. Please connect again.'
            : 'Die Garmin-Anmeldesitzung konnte nicht bestätigt werden. Bitte starte die Verbindung erneut.';
      case 'exchange_failed':
        return isEn
            ? 'Garmin authorization could not be completed. Please try again.'
            : 'Die Garmin-Autorisierung konnte nicht abgeschlossen werden. Bitte versuche es erneut.';
      default:
        return isEn
            ? 'Could not complete Garmin connection. Please try again.'
            : 'Die Garmin-Verbindung konnte nicht abgeschlossen werden. Bitte versuche es erneut.';
    }
  }

  /// Verarbeitet sowohl serverseitige 302-Ergebnisse (`?garmin=connected|cancelled|error`)
  /// als auch optionale direkte Deep-Link-Parameter (`?code=...&state=...`).
  Future<void> _handleInitialParameters() async {
    final resultKey =
        '${widget.initialGarminResult}|${widget.initialReason}|${widget.initialCode}|${widget.initialError}';
    if (resultKey == _handledResultKey) return;

    final isEn = ref.read(settingsControllerProvider).languageCode == 'en';
    final garminResult = widget.initialGarminResult?.trim().toLowerCase();

    // 1. Primärpfad: Serverseitiger HTTP-302-Callback hat den Token-Tausch bereits abgeschlossen
    if (garminResult == 'connected') {
      _handledResultKey = resultKey;
      ref.invalidate(activitiesProvider);
      ref.invalidate(homeDashboardProvider);
      if (!mounted) return;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor:
              isDark ? AppColors.successDark : AppColors.successLight,
          content: Text(
            isEn
                ? 'Successfully connected to Garmin!'
                : 'Erfolgreich mit Garmin verbunden!',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
      return;
    }

    if (garminResult == 'cancelled' ||
        (widget.initialError != null &&
            widget.initialError!.trim().isNotEmpty)) {
      _handledResultKey = resultKey;
      if (!mounted) return;
      setState(() {
        _localErrorMessage = isEn
            ? 'Garmin authorization was cancelled.'
            : 'Garmin-Autorisierung wurde abgebrochen.';
      });
      return;
    }

    if (garminResult == 'error') {
      _handledResultKey = resultKey;
      if (!mounted) return;
      setState(() {
        _localErrorMessage = _localizeCallbackReason(
          widget.initialReason,
          isEn: isEn,
        );
      });
      return;
    }

    // 2. Nativer Deep-Link-Fallback: Direkter OAuth-2.0-Code ohne HTTP-302-Umweg
    if (_isValidCode(widget.initialCode) && !_isSubmittingCallback) {
      _handledResultKey = resultKey;
      await _completeNativeDeepLinkOAuth2(
        code: widget.initialCode!.trim(),
        state: widget.initialState?.trim(),
        isEn: isEn,
      );
    }
  }

  /// Schließt einen direkten nativen Deep-Link-Callback (`orbit://oauth/garmin?code=...`) ab.
  Future<void> _completeNativeDeepLinkOAuth2({
    required String code,
    String? state,
    required bool isEn,
  }) async {
    _isSubmittingCallback = true;
    setState(() {
      _isLoading = true;
      _localErrorMessage = null;
    });

    try {
      if (kIsWeb) {
        try {
          if (FirebaseAuth.instance.currentUser == null) {
            await FirebaseAuth.instance
                .authStateChanges()
                .firstWhere((u) => u != null)
                .timeout(const Duration(seconds: 5));
          }
        } catch (_) {}
      }

      await ref.read(garminServiceProvider).completeGarminOAuth2(
            code: code,
            state: state,
          );

      ref.invalidate(activitiesProvider);
      ref.invalidate(homeDashboardProvider);

      if (!mounted) return;
      setState(() => _isLoading = false);

      final isDark = Theme.of(context).brightness == Brightness.dark;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor:
              isDark ? AppColors.successDark : AppColors.successLight,
          content: Text(
            isEn
                ? 'Successfully connected to Garmin!'
                : 'Erfolgreich mit Garmin verbunden!',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
      if (kIsWeb && mounted) {
        try {
          GoRouter.of(context).go('/settings/garmin?garmin=connected');
        } catch (_) {}
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _localErrorMessage = GarminService.resolveErrorMessage(e);
      });
    } finally {
      _isSubmittingCallback = false;
    }
  }

  /// Startet den OAuth-2.0-PKCE-Flow serverseitig und leitet im selben Tab direkt zu Garmin weiter.
  Future<void> _connectGarmin({required bool isEn}) async {
    setState(() {
      _isLoading = true;
      _localErrorMessage = null;
    });

    try {
      final session =
          await ref.read(garminServiceProvider).startGarminAuthSession();
      if (!mounted) return;
      if (session == null) {
        setState(() {
          _isLoading = false;
          _localErrorMessage = isEn
              ? 'Could not start Garmin login. Please try again.'
              : 'Garmin-Anmeldung konnte nicht gestartet werden. Bitte erneut versuchen.';
        });
        return;
      }
      // Auf Web navigiert der Browser im selben Tab weg; auf Mobile bleibt der Screen bereit.
      setState(() => _isLoading = false);
    } catch (e) {
      if (!mounted) return;
      final errorMsg = GarminService.resolveErrorMessage(e);
      setState(() {
        _isLoading = false;
        _localErrorMessage = errorMsg;
      });
    }
  }

  /// Startet eine sofortige Synchronisation bzw. einen schonenden Abgleich für [_selectedBackfillDays].
  Future<void> _syncGarminNow({required bool isEn}) async {
    setState(() => _isLoading = true);
    try {
      final syncResult = await ref
          .read(garminServiceProvider)
          .syncActivitiesNow(days: _selectedBackfillDays);
      ref.invalidate(activitiesProvider);
      ref.invalidate(homeDashboardProvider);
      if (!mounted) return;

      setState(() => _isLoading = false);
      final success = syncResult['success'] == true;
      final count = (syncResult['count'] as num?)?.toInt() ?? 0;
      final message = (syncResult['message'] as String?) ?? '';
      final isDark = Theme.of(context).brightness == Brightness.dark;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: !success
              ? (isDark ? AppColors.errorDark : AppColors.errorLight)
              : (count > 0
                  ? (isDark ? AppColors.successDark : AppColors.successLight)
                  : (isDark
                      ? AppColors.sportTriathlonDark
                      : AppColors.sportTriathlonLight)),
          content: Text(
            !success
                ? (message.isNotEmpty
                    ? message
                    : (isEn
                        ? 'Garmin sync failed.'
                        : 'Fehler bei der Garmin-Synchronisation.'))
                : (count > 0
                    ? (isEn
                        ? 'Garmin sync complete! $count activities updated.'
                        : 'Garmin-Synchronisation erfolgreich! $count Aktivitäten aktualisiert.')
                    : (message.isNotEmpty
                        ? message
                        : (isEn
                            ? 'Garmin is up to date.'
                            : 'Garmin ist synchron. Keine neuen Aktivitäten gefunden.'))),
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      final isDark = Theme.of(context).brightness == Brightness.dark;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: isDark ? AppColors.errorDark : AppColors.errorLight,
          content: Text(
            isEn
                ? 'Sync error: ${GarminService.resolveErrorMessage(e)}'
                : 'Fehler bei der Synchronisation: ${GarminService.resolveErrorMessage(e)}',
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
    }
  }

  /// Trennt die aktive Garmin-Verbindung nach ausdrücklicher Bestätigung.
  Future<void> _disconnectGarmin({required bool isEn}) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final errorColor = isDark ? AppColors.errorDark : AppColors.errorLight;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isEn ? 'Disconnect Garmin?' : 'Garmin-Verbindung trennen?',
        ),
        content: Text(
          isEn
              ? 'Automatic sync will stop. Already imported workouts remain in ORBIT.'
              : 'Die automatische Synchronisation wird gestoppt. Bereits importierte Trainings bleiben erhalten.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isEn ? 'Cancel' : 'Abbrechen'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: errorColor,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isEn ? 'Disconnect' : 'Trennen'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isLoading = true);
    try {
      await ref.read(garminServiceProvider).disconnectGarmin();
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _localErrorMessage = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Garmin disconnected.'
                : 'Garmin-Verbindung wurde erfolgreich getrennt.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Disconnect error: ${GarminService.resolveErrorMessage(e)}'
                : 'Fehler beim Trennen: ${GarminService.resolveErrorMessage(e)}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final statusAsync = ref.watch(garminStatusStreamProvider);
    final isEn = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode == 'en'),
    );
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // Farbtokens streng gemäß COLOR_SYSTEM_V1 (Light: Navy, kein Volt; Dark: Volt auf Tiefdunkel)
    final cardBg =
        isDark ? AppColors.darkCardSurface : AppColors.lightCardSurface;
    final elevatedBg = isDark
        ? AppColors.darkElevatedSurface
        : AppColors.lightSecondarySurface;
    final borderColor =
        isDark ? AppColors.darkSubtleBorder : AppColors.lightBorder;
    final accentColor = isDark ? AppColors.volt : AppColors.navy;
    final accentForeground = isDark ? AppColors.navy : Colors.white;
    final successColor =
        isDark ? AppColors.successDark : AppColors.successLight;
    final errorColor = isDark ? AppColors.errorDark : AppColors.errorLight;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Garmin Connect'),
      ),
      body: statusAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              isEn
                  ? 'Could not load status: $err'
                  : 'Fehler beim Laden des Status: $err',
              style: TextStyle(color: errorColor),
            ),
          ),
        ),
        data: (status) {
          final isConnected = status.state == GarminConnectionState.connected;
          final effectiveError = isConnected
              ? null
              : (_localErrorMessage ??
                  (status.state == GarminConnectionState.error
                      ? status.errorMessage
                      : null));

          final statusDotColor = isConnected
              ? successColor
              : (effectiveError != null
                  ? errorColor
                  : theme.colorScheme.onSurfaceVariant);
          final statusLabel = isConnected
              ? (isEn ? 'Connected' : 'Verbunden')
              : (isEn ? 'Not connected' : 'Nicht verbunden');

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                children: [
                  // Klare Status-Karte (Verbunden / Nicht verbunden)
                  Card(
                    elevation: 0,
                    color: cardBg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: borderColor, width: 1.5),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Row(
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: isDark ? elevatedBg : AppColors.navy,
                              borderRadius: BorderRadius.circular(16),
                              border: isDark
                                  ? Border.all(color: borderColor)
                                  : null,
                            ),
                            child: Icon(
                              Icons.watch,
                              color: isDark ? AppColors.volt : Colors.white,
                              size: 32,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Garmin Connect',
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: statusDotColor,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        statusLabel,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: statusDotColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  if (effectiveError != null) ...[
                    Container(
                      key: const Key('garmin_error_banner'),
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: errorColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: errorColor.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.error_outline,
                            color: errorColor,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              effectiveError,
                              style: TextStyle(
                                color: errorColor,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (isConnected) ...[
                    // Ruhiger 1-Klick-Upgrade-Hinweis für V1-Bestandskonten (OAuth 1.0a -> OAuth 2.0)
                    if (status.authVersion != 'OAUTH2') ...[
                      Container(
                        key: const Key('garmin_legacy_oauth1_upgrade_card'),
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppColors.statusWarning(isDark: isDark)
                                .withValues(alpha: 0.55),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.upgrade,
                                  size: 18,
                                  color:
                                      AppColors.statusWarning(isDark: isDark),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    isEn
                                        ? 'Upgrade connection to OAuth 2.0'
                                        : 'Verbindung auf OAuth 2.0 aktualisieren',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: theme.colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              isEn
                                  ? 'Your Garmin account is still linked via the previous version (OAuth 1.0a). Refresh once with one click so new activities keep syncing reliably.'
                                  : 'Dein Garmin-Konto ist noch über die Vorgängerversion (OAuth 1.0a) verbunden. Aktualisiere die Verbindung einmalig mit einem Klick, damit neue Einheiten zuverlässig synchronisiert werden.',
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.4,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                key: const Key(
                                  'garmin_legacy_oauth1_upgrade_button',
                                ),
                                onPressed: _isLoading
                                    ? null
                                    : () => _connectGarmin(isEn: isEn),
                                icon: const Icon(Icons.sync, size: 18),
                                label: Text(
                                  isEn
                                      ? 'Upgrade to OAuth 2.0 now'
                                      : 'Jetzt auf OAuth 2.0 aktualisieren',
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor:
                                      AppColors.primaryAccent(isDark: isDark),
                                  foregroundColor:
                                      isDark ? AppColors.navy : AppColors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    // Kompakte Info-Karte im verbundenen Zustand
                    Container(
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        children: [
                          ListTile(
                            leading: Icon(Icons.sync, color: successColor),
                            title: Text(
                              isEn
                                  ? 'Automatic OAuth 2.0 sync active'
                                  : 'Automatische Synchronisation aktiv',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            subtitle: Text(
                              status.garminUserId != null
                                  ? 'Garmin ID: ${status.garminUserId}'
                                  : (isEn
                                      ? 'New workouts are imported automatically'
                                      : 'Neue Aktivitäten werden automatisch importiert'),
                              style: TextStyle(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (status.isBackfillInProgress) ...[
                            const Divider(height: 1),
                            ListTile(
                              leading: const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                              title: Text(
                                isEn
                                    ? 'Historical import running...'
                                    : 'Import historischer Daten läuft...',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                              subtitle: Text(
                                isEn
                                    ? '${status.receivedActivities} workouts received'
                                    : '${status.receivedActivities} Einheiten empfangen',
                                style: TextStyle(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Option-A+ History-Fill Zeitraumwahl (7 / 14 / 30 / 90 Tage; Standard: 7 Tage)
                    Container(
                      key: const Key('garmin_history_fill_card'),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isEn
                                ? 'Historical import window'
                                : 'Zeitraum für Rückwärts-Abruf',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            isEn
                                ? 'Shorter windows respect Garmin rate limits. New workouts always sync automatically after saving on your watch.'
                                : 'Kürzere Zeiträume schonen das Garmin-Ratenlimit. Neue Einheiten werden nach dem Speichern auf der Uhr automatisch übertragen.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final days in const [7, 14, 30, 90])
                                ChoiceChip(
                                  key: Key('garmin_window_${days}d'),
                                  label: Text(
                                    isEn ? '$days days' : '$days Tage',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: _selectedBackfillDays == days
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: _selectedBackfillDays == days
                                          ? accentForeground
                                          : theme.colorScheme.onSurface,
                                    ),
                                  ),
                                  selected: _selectedBackfillDays == days,
                                  selectedColor: accentColor,
                                  backgroundColor:
                                      AppColors.subtleSurface(isDark: isDark),
                                  showCheckmark: false,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    side: BorderSide(
                                      color: _selectedBackfillDays == days
                                          ? accentColor
                                          : borderColor,
                                    ),
                                  ),
                                  onSelected: _isLoading
                                      ? null
                                      : (_) => setState(
                                            () => _selectedBackfillDays = days,
                                          ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              key: const Key('garmin_sync_now_button'),
                              onPressed: _isLoading
                                  ? null
                                  : () => _syncGarminNow(isEn: isEn),
                              icon: _isLoading
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.sync),
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              label: Text(
                                isEn
                                    ? 'Sync now ($_selectedBackfillDays days)'
                                    : 'Jetzt synchronisieren ($_selectedBackfillDays Tage)',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Primärer Button im verbundenen Zustand: Garmin trennen
                    ElevatedButton.icon(
                      key: const Key('garmin_disconnect_button'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: errorColor,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: _isLoading
                          ? null
                          : () => _disconnectGarmin(isEn: isEn),
                      icon: const Icon(Icons.link_off),
                      label: Text(
                        isEn ? 'Disconnect Garmin' : 'Garmin trennen',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ] else ...[
                    Text(
                      isEn
                          ? 'Connect your Garmin Connect™ account via OAuth 2.0 to automatically sync workouts and health metrics into ORBIT. Your Garmin password is never stored.'
                          : 'Verbinde dein Garmin Connect™ Konto per OAuth 2.0, um Aktivitäten und Gesundheitsdaten automatisch mit ORBIT zu synchronisieren. Dein Garmin-Passwort wird niemals gespeichert.',
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 14.5,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Ein einziger klarer primärer Button im nicht verbundenen Zustand
                    ElevatedButton.icon(
                      key: const Key('garmin_connect_button'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accentColor,
                        foregroundColor: accentForeground,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _isLoading
                          ? null
                          : () => _connectGarmin(isEn: isEn),
                      icon: _isLoading
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: accentForeground,
                              ),
                            )
                          : const Icon(Icons.link),
                      label: Text(
                        _isLoading
                            ? (isEn ? 'Connecting...' : 'Wird verbunden...')
                            : (isEn
                                ? 'Connect with Garmin'
                                : 'Mit Garmin verbinden'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],

                  const SizedBox(height: 24),
                  Text(
                    isEn
                        ? 'Garmin Connect™ is a trademark of Garmin Ltd. or its subsidiaries. ORBIT is an independent platform.'
                        : 'Garmin Connect™ ist eine Marke der Garmin Ltd. oder ihrer Tochtergesellschaften. ORBIT ist eine eigenständige Plattform.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
