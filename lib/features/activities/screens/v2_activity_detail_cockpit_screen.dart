/// Datei-Header: `lib/features/activities/screens/v2_activity_detail_cockpit_screen.dart`
/// Zweck: ORBIT Version 2.0.0 — Phase 2.4 Trainingsdetails & 1-Hz-Analyse-Cockpit
/// für Athleten und verbundene Trainer (`ReleaseConfig.isV2Enabled`).
///
/// Funktionsumfang:
/// 1. Ehrliche Belastung (`TRIMPexp` auf 1-Hz-HF-Rohdaten, 95.-Perzentil-Anker >= 40,
///    ungekappt > 100, `NO_HR` -> „ohne Puls“ statt `0`) & `GAP` nach Minetti 2002
///    (bei fehlendem Höhen-Stream bewusst weggelassen).
/// 2. „Keine Blackbox“: Jede Kern-Kennzahl klappt per Tipp direkt inline auf (kein Modal)
///    und zeigt Formel, konkrete Eingabewerte, Quelle (`Gerät` vs. `ORBIT berechnet`)
///    sowie eine kurze Klartext-Erklärung (DE & EN).
/// 3. 1-Hz-Telemetrie-Charts (`RepaintBoundary`), GPX-Spur strikt in Logo-Volt (`#CDFB17`),
///    interaktiver 2D-RPE-Quadrant (Firestore-Persistierung für Athlet, Leseansicht für Coach)
///    und automatische Sliding-Window-PR-Erkennung (`400m` bis `Marathon`).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/activities/screens/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/view_level/view_level_config.dart';
import '../../../core/widgets/term_info_icon.dart';
import '../../chat/models/chat_message.dart';
import '../../chat/widgets/v2_training_comments_section.dart';
import '../../home/providers/home_dashboard_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../domain/stream_decoder.dart';
import '../domain/v2_activity_analytics.dart';
import '../models/activity.dart';
import '../models/activity_stream.dart';
import '../providers/activities_provider.dart';
import '../providers/activity_actions_provider.dart';
import '../services/fit_download_service.dart';
import '../widgets/v2_gpx_track_card.dart';
import '../widgets/v2_lap_blocks_card.dart';
import '../widgets/v2_one_hz_charts_widget.dart';
import '../widgets/v2_rpe_quadrant_widget.dart';

/// Vollständige V2.0.0-Detailansicht & 1-Hz-Analyse-Cockpit einer Trainingseinheit.
///
/// Was: Stellt alle Kennzahlen, aufklappbaren Inline-Rechenwege, GPX-Strecke,
/// 1-Hz-Kurven, 2D-RPE-Quadrant und automatischen Bestzeit-Abgleich im verankerten
/// Light/Dark-Farbsystem (`docs/design/COLOR_SYSTEM_V1.md`) bereit.
/// Warum: Schafft volle wissenschaftliche Transparenz („Keine Blackbox“) ohne
/// störende Popups und trennt sauber zwischen Geräte- und ORBIT-Werten.
class V2ActivityDetailCockpitScreen extends ConsumerStatefulWidget {
  /// Die darzustellende Aktivität.
  final Activity activity;

  /// Optionaler vorab geladener 1-Hz-Stream (z. B. für Tests oder direkte Übergabe).
  final ActivityStream? initialStream;

  /// Optionale Überschreibung der Ruhe-HF (bpm) für Tests.
  final double? restingHrOverride;

  /// Optionale Überschreibung der Max-HF (bpm) für Tests.
  final double? maxHrOverride;

  /// Optionale Überschreibung der LTHR (bpm) für Tests.
  final double? lthrOverride;

  /// Optionale Überschreibung des Geschlechts für TRIMPexp.
  final TrimpGender? genderOverride;

  /// Optionale Überschreibung des persönlichen 95.-Perzentil-TRIMP-Ankers.
  final double? personalTrimpAnchorOverride;

  /// Optionale hinterlegte Geräte-PRs (`key -> seconds`) zum ehrlichen Vergleich.
  final Map<String, double>? deviceRecordsOverride;

  /// Optionale Überschreibung der Rollenansicht (`true` = Coach-Leseansicht).
  final bool? isCoachViewOverride;

  /// Optionaler Speicher-Callback für den 2D-RPE-Quadranten (z. B. für Tests).
  final Future<void> Function(ActivityRpe2d value)? onSaveRpe2dOverride;

  /// Optionale Überschreibung der zentralen [ViewLevelConfig] (z. B. für Widget-Tests).
  final ViewLevelConfig? viewLevelConfigOverride;

  /// Optionaler injizierter [FitDownloadService] für den `.FIT`-Datei-Download in Tests.
  final FitDownloadService? fitDownloadServiceOverride;

  /// Optionaler injizierter Loader für den initialen 1-Hz-Stream in Widget-Tests.
  final Future<ActivityStream?> Function()? onLoadStreamOverride;

  /// Optionaler injizierter Selbstheilungs-Callback (`reprocessGarminFitStreams`) für Tests.
  final Future<ActivityStream?> Function(String activityId)?
      onAutoHealStreamOverride;

  /// Setzt den Session-Idempotenz-Guard für Unit-/Widget-Tests zurück.
  @visibleForTesting
  static void resetAutoHealGuardForTesting() {
    _V2ActivityDetailCockpitScreenState._autoHealedActivityIds.clear();
  }

  /// Erstellt das [V2ActivityDetailCockpitScreen].
  const V2ActivityDetailCockpitScreen({
    super.key,
    required this.activity,
    this.initialStream,
    this.restingHrOverride,
    this.maxHrOverride,
    this.lthrOverride,
    this.genderOverride,
    this.personalTrimpAnchorOverride,
    this.deviceRecordsOverride,
    this.isCoachViewOverride,
    this.onSaveRpe2dOverride,
    this.viewLevelConfigOverride,
    this.fitDownloadServiceOverride,
    this.onLoadStreamOverride,
    this.onAutoHealStreamOverride,
  });

  @override
  ConsumerState<V2ActivityDetailCockpitScreen> createState() =>
      _V2ActivityDetailCockpitScreenState();
}

/// Zustandsklasse für das Laden des 1-Hz-Streams, Inline-Aufklappzustände & 2D-RPE.
class _V2ActivityDetailCockpitScreenState
    extends ConsumerState<V2ActivityDetailCockpitScreen> {
  /// Session-weiter Idempotenz-Guard: verhindert mehrfache automatische Heilungs-Calls
  /// für dieselbe Aktivitäts-ID (auch bei Aktivitäten ohne echte GPS-/1-Hz-Sensoren).
  static final Set<String> _autoHealedActivityIds = <String>{};

  bool _isLoading = true;
  ActivityStream? _stream;
  double _restingHrBpm = 50.0;
  double _maxHrBpm = 190.0;
  double? _lthrBpm;
  TrimpGender _gender = TrimpGender.other;
  double? _ftpWatts;
  double? _thresholdPaceSecPerKm;
  double? _personalTrimpAnchor;
  Map<String, double> _deviceRecordsSec = const {};
  ActivityRpe2d? _rpe2d;
  String? _expandedMetricKey;
  ActivityStreamPoint? _scrubbedPoint;
  bool _isDownloadingFit = false;
  String? _streamLoadErrorCode;

  // Zwischengespeicherte 1-Hz-Analyse-Ergebnisse (verhindert teure O(N)-Neuberechnung bei jedem build())
  V2TrimpExpResult? _cachedTrimp;
  V2GapMinettiResult? _cachedGap;
  List<V2ZoneTimeBucket> _cachedHrZones = const [];
  List<V2SlidingWindowPr> _cachedSlidingPrs = const [];
  bool? _cachedIsEn;
  bool _isDeleting = false;

  /// Berechnet alle 1-Hz-Kennzahlen einmalig bei Stream-, Schwellen- oder Sprachänderung neu.
  void _recomputeCachedAnalytics({required bool isEn}) {
    final stream = _stream ?? const ActivityStream(lengthSec: 0, points: []);
    final hrStream = stream.points.map((p) => p.hr).toList(growable: false);
    final speedStream =
        stream.points.map((p) => p.speedMps).toList(growable: false);
    final altStream =
        stream.points.map((p) => p.altitudeM).toList(growable: false);
    final isRun = widget.activity.sport.toUpperCase() == 'RUN';

    _cachedTrimp = V2ActivityAnalytics.calculateTrimpExpFrom1Hz(
      heartRateStream: hrStream,
      restingHrBpm: _restingHrBpm,
      maxHrBpm: _maxHrBpm,
      gender: _gender,
      sampleRateSec: stream.sampleRateSec,
      personalAnchorOverride: _personalTrimpAnchor,
    );
    _cachedGap = isRun
        ? V2ActivityAnalytics.calculateGapMinetti2002(
            speedStreamMps: speedStream,
            altitudeStreamM: altStream,
            sampleRateSec: stream.sampleRateSec,
          )
        : null;
    _cachedHrZones = V2ActivityAnalytics.calculateHrZonesFrom1Hz(
      heartRateStream: hrStream,
      maxHrBpm: _maxHrBpm,
      lthrBpm: _lthrBpm,
      isEn: isEn,
    );
    _cachedSlidingPrs = isRun
        ? V2ActivityAnalytics.detectSlidingWindowPrs(
            points: stream.points,
            deviceRecordsSec: _deviceRecordsSec,
          )
        : const <V2SlidingWindowPr>[];
    _cachedIsEn = isEn;
  }

  @override
  void initState() {
    super.initState();
    _rpe2d = widget.activity.rpe2d;
    _restingHrBpm = widget.restingHrOverride ?? 50.0;
    _maxHrBpm = widget.maxHrOverride ?? 190.0;
    _lthrBpm = widget.lthrOverride;
    _gender = widget.genderOverride ?? TrimpGender.other;
    _personalTrimpAnchor = widget.personalTrimpAnchorOverride ??
        widget.activity.metrics?.trimpAnchor;
    _deviceRecordsSec = widget.deviceRecordsOverride ?? const {};

    if (widget.initialStream != null) {
      _stream = widget.initialStream;
      _isLoading = false;
      _recomputeCachedAnalytics(isEn: false);
    } else {
      _loadAnalyticsContext();
    }
  }

  /// Lädt 1-Hz-Stream aus Cloud Storage sowie Athleten-Schwellenwerte & Geräte-PRs aus Firestore.
  Future<void> _loadAnalyticsContext() async {
    ActivityStream? loadedStream;
    double restingHr = _restingHrBpm;
    double maxHr = _maxHrBpm;
    double? lthr = _lthrBpm;
    double? ftpW = _ftpWatts;
    double? thresholdPace = _thresholdPaceSecPerKm;
    TrimpGender gender = _gender;
    final deviceRecords = <String, double>{..._deviceRecordsSec};

    final athleteId = widget.activity.athleteId;
    final activityId = widget.activity.id;

    // 1. Athletenprofil (Ruhe-HF, Max-HF, LTHR, Geschlecht, Geräte-Bestzeiten) laden
    if (athleteId.isNotEmpty) {
      try {
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(athleteId)
            .get();
        final data = userDoc.data();
        if (data != null) {
          final thresholds = data['thresholds'] is Map
              ? Map<String, dynamic>.from(data['thresholds'] as Map)
              : const <String, dynamic>{};
          final profile = data['profile'] is Map
              ? Map<String, dynamic>.from(data['profile'] as Map)
              : const <String, dynamic>{};

          final rHr = (thresholds['restingHrBpm'] as num? ??
                  profile['restingHrBpm'] as num?)
              ?.toDouble();
          final mHr =
              (thresholds['maxHrBpm'] as num? ?? profile['maxHrBpm'] as num?)
                  ?.toDouble();
          final lHr = (thresholds['lthrBpm'] as num?)?.toDouble();
          final rawFtp = (thresholds['ftpW'] as num? ??
                  thresholds['ftpWatts'] as num? ??
                  profile['ftpW'] as num? ??
                  profile['ftpWatts'] as num?)
              ?.toDouble();
          final rawTPace = (thresholds['runThresholdPaceSecPerKm'] as num? ??
                  thresholds['thresholdPaceSecPerKm'] as num? ??
                  profile['runThresholdPaceSecPerKm'] as num?)
              ?.toDouble();

          if (rHr != null && rHr > 25 && rHr < 110) restingHr = rHr;
          if (mHr != null && mHr > 120 && mHr < 230) maxHr = mHr;
          if (lHr != null && lHr > 100 && lHr < 220) lthr = lHr;
          if (rawFtp != null && rawFtp > 50) ftpW = rawFtp;
          if (rawTPace != null && rawTPace > 120) thresholdPace = rawTPace;

          final gStr = profile['gender'] as String?;
          if (gStr == 'male') {
            gender = TrimpGender.male;
          } else if (gStr == 'female') {
            gender = TrimpGender.female;
          }

          if (data['personalBests'] is Map) {
            final pbMap =
                Map<String, dynamic>.from(data['personalBests'] as Map);
            for (final entry in pbMap.entries) {
              if (entry.value is Map) {
                final valMap = Map<String, dynamic>.from(entry.value as Map);
                final sec = (valMap['timeSec'] as num?)?.toDouble();
                if (sec != null && sec > 0) {
                  deviceRecords[entry.key] = sec;
                }
              }
            }
          }
        }
      } catch (e) {
        debugPrint(
          '[Phase 2.4] Athleten-Profil für Analyse-Kontext nicht geladen: $e',
        );
      }
    }

    // 2. Echten 1-Hz-Stream aus Cloud Storage laden (inkl. Legacy-Pfad- & Format-Fallbacks)
    String? lastStreamErrorCode;
    if (widget.onLoadStreamOverride != null) {
      try {
        loadedStream = await widget.onLoadStreamOverride!();
      } catch (e) {
        lastStreamErrorCode = 'download-error';
        debugPrint('[V2ActivityCockpit] Test-Stream-Loader fehlgeschlagen: $e');
      }
    } else if (athleteId.isNotEmpty && activityId.isNotEmpty) {
      final candidatePaths = ActivityStreamPathResolver.buildCandidatePaths(
        athleteId: athleteId,
        activityId: activityId,
        streamsPath: widget.activity.streamsPath,
        rawFilePath: widget.activity.rawFilePath,
      );
      for (final streamPath in candidatePaths) {
        try {
          final bytes = await FirebaseStorage.instance
              .ref(streamPath)
              .getData(15 * 1024 * 1024);
          if (bytes != null && bytes.isNotEmpty) {
            final decoded = await StreamDecoder.decodeBytes(bytes);
            if (decoded.points.isNotEmpty) {
              loadedStream = decoded;
              lastStreamErrorCode = null;
              break;
            }
            lastStreamErrorCode = 'empty-or-invalid-stream';
            debugPrint(
              '[V2ActivityCockpit] Stream leer/nicht dekodierbar (path=$streamPath)',
            );
          }
        } on FirebaseException catch (e) {
          lastStreamErrorCode = e.code;
          debugPrint(
            '[V2ActivityCockpit] Stream-Abruf fehlgeschlagen (path=$streamPath, code=${e.code})',
          );
        } catch (e) {
          lastStreamErrorCode = 'download-error';
          debugPrint(
            '[V2ActivityCockpit] Stream-Abruf fehlgeschlagen (path=$streamPath, error=$e)',
          );
        }
      }
    }

    // 2b. Transparente, einmalige serverseitige Selbstheilung für eigene Aktivitäten mit
    // fehlendem 1-Hz-Stream oder fehlendem GPS (ohne UI-Button, mit Client- & Server-Guard).
    if (_shouldAutoHealFitStream(loadedStream)) {
      _autoHealedActivityIds.add(activityId);
      final healed = await _tryAutoHealFitStream(
        athleteId: athleteId,
        activityId: activityId,
      );
      if (healed != null && healed.points.isNotEmpty) {
        loadedStream = healed;
        lastStreamErrorCode = null;
      }
    }

    if (mounted) {
      setState(() {
        _stream =
            loadedStream ?? const ActivityStream(lengthSec: 0, points: []);
        _streamLoadErrorCode =
            (loadedStream == null || loadedStream.points.isEmpty)
                ? (lastStreamErrorCode ?? 'object-not-found')
                : null;
        _restingHrBpm = widget.restingHrOverride ?? restingHr;
        _maxHrBpm = widget.maxHrOverride ?? maxHr;
        _lthrBpm = widget.lthrOverride ?? lthr;
        _ftpWatts = ftpW;
        _thresholdPaceSecPerKm = thresholdPace;
        _gender = widget.genderOverride ?? gender;
        _deviceRecordsSec = widget.deviceRecordsOverride ?? deviceRecords;
        _isLoading = false;
        _cachedIsEn = null; // Neuberechnung mit aktualisiertem Stream anstoßen
      });
    }
  }

  /// Prüft, ob für diese eigene Aktivität einmalig eine leise serverseitige
  /// `.fit`-Stream-Heilung angestoßen werden soll.
  ///
  /// Warum: Bestandsaktivitäten mit früher überschriebener `streams/{id}.json.gz`
  /// erhalten automatisch ihre vollständigen 1-Hz- und GPS-Daten zurück, ohne UI-Button
  /// und ohne Endlosschleife bei Aktivitäten ohne echte GPS-/1-Hz-Sensoren.
  bool _shouldAutoHealFitStream(ActivityStream? loadedStream) {
    final activityId = widget.activity.id;
    final athleteId = widget.activity.athleteId;
    if (activityId.isEmpty || athleteId.isEmpty) return false;
    if (_isCoachReadOnly()) return false;
    if (_autoHealedActivityIds.contains(activityId)) return false;

    final rawPath = (widget.activity.rawFilePath ?? '').toLowerCase();
    final isGarminOrFitCandidate = activityId.startsWith('garmin_') ||
        rawPath.endsWith('.fit') ||
        rawPath.endsWith('.fit.gz') ||
        rawPath.endsWith('.json');
    if (!isGarminOrFitCandidate) return false;

    final hasNoStream = loadedStream == null || loadedStream.points.isEmpty;
    final missingOutdoorGps = loadedStream != null &&
        !loadedStream.hasGps &&
        widget.activity.distanceM > 0;
    return hasNoStream || missingOutdoorGps;
  }

  /// Löst einmalig `reprocessGarminFitStreams` (`onlyIfNeeded: true`) in `europe-west3`
  /// aus und lädt den frisch erzeugten 1-Hz-Stream aus Cloud Storage nach.
  Future<ActivityStream?> _tryAutoHealFitStream({
    required String athleteId,
    required String activityId,
  }) async {
    if (widget.onAutoHealStreamOverride != null) {
      try {
        return await widget.onAutoHealStreamOverride!(activityId);
      } catch (e) {
        debugPrint('[V2ActivityCockpit] Auto-Heal-Override fehlgeschlagen: $e');
        return null;
      }
    }

    try {
      final callable = FirebaseFunctions.instanceFor(region: 'europe-west3')
          .httpsCallable('reprocessGarminFitStreams');
      final response = await callable.call<Map<String, dynamic>>({
        'activityIds': [activityId],
        'onlyIfNeeded': true,
      });
      final data = response.data;
      final restoredStreams = (data['restoredStreams'] as num?)?.toInt() ?? 0;
      final restoredGps = (data['restoredGps'] as num?)?.toInt() ?? 0;
      if (restoredStreams <= 0 && restoredGps <= 0) {
        return null;
      }

      // Frisch wiederhergestellten Stream direkt aus dem kanonischen Pfad laden
      final canonicalPath = 'users/$athleteId/streams/$activityId.json.gz';
      final bytes = await FirebaseStorage.instance
          .ref(canonicalPath)
          .getData(15 * 1024 * 1024);
      if (bytes != null && bytes.isNotEmpty) {
        final decoded = await StreamDecoder.decodeBytes(bytes);
        if (decoded.points.isNotEmpty) {
          return decoded;
        }
      }
    } catch (e) {
      debugPrint(
        '[V2ActivityCockpit] Stille .fit-Stream-Heilung übersprungen ($activityId): $e',
      );
    }
    return null;
  }

  /// Ermittelt, ob aktuell ein verbundener Trainer (Leseansicht) oder der Athlet selbst aktiv ist.
  bool _isCoachReadOnly() {
    if (widget.isCoachViewOverride != null) {
      return widget.isCoachViewOverride!;
    }
    try {
      final currentUid = FirebaseAuth.instance.currentUser?.uid;
      if (currentUid == null || currentUid.isEmpty) return false;
      return widget.activity.athleteId.isNotEmpty &&
          currentUid != widget.activity.athleteId;
    } catch (e) {
      debugPrint('[Phase 2.4] Rollenprüfung im Cockpit übersprungen: $e');
      return false;
    }
  }

  /// Öffnet den Bestätigungsdialog und löscht die absolvierte Einheit dauerhaft
  /// über `deleteActivity` (nur für den Eigentümer-Athleten).
  Future<void> _confirmAndDeleteActivity({required bool isEn}) async {
    if (_isDeleting || _isCoachReadOnly()) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final errorColor = AppColors.statusError(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark
            ? AppColors.darkElevatedSurface
            : AppColors.lightCardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: AppColors.cardBorderFor(isDark: isDark)),
        ),
        title: Text(
          isEn ? 'Delete workout?' : 'Einheit dauerhaft löschen?',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: primaryText,
          ),
        ),
        content: Text(
          isEn
              ? 'This workout, its comments, and all associated time-series data will be permanently removed. This cannot be undone.'
              : 'Diese Einheit, alle Kommentare und die zugehörigen Verlaufsdaten werden dauerhaft entfernt. Dies kann nicht rückgängig gemacht werden.',
          style: TextStyle(fontSize: 13.5, height: 1.45, color: secondaryText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isEn ? 'Cancel' : 'Abbrechen'),
          ),
          ElevatedButton(
            key: const Key('v2_activity_delete_confirm_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: errorColor,
              foregroundColor: AppColors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isEn ? 'Delete permanently' : 'Endgültig löschen'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isDeleting = true);
    try {
      await ref
          .read(activityActionsProvider)
          .deleteActivity(widget.activity.id);
      ref.invalidate(activitiesProvider);
      if (widget.activity.athleteId.isNotEmpty) {
        ref.invalidate(homeDashboardProvider(widget.activity.athleteId));
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn ? 'Workout deleted.' : 'Einheit wurde gelöscht.',
          ),
        ),
      );
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        try {
          GoRouter.of(context).go('/calendar');
        } catch (_) {
          // Isolierter Widget-Test ohne GoRouter
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: errorColor,
          content: Text(
            isEn
                ? 'Could not delete workout. Please try again.'
                : 'Einheit konnte nicht gelöscht werden. Bitte erneut versuchen.',
          ),
        ),
      );
    }
  }

  /// Speichert die 2D-RPE-Bewertung des Athleten direkt im Firestore-Dokument `activities/{id}`.
  Future<void> _saveRpe2d(ActivityRpe2d value, {required bool isEn}) async {
    if (widget.onSaveRpe2dOverride != null) {
      await widget.onSaveRpe2dOverride!(value);
      if (mounted) setState(() => _rpe2d = value);
      return;
    }

    try {
      await FirebaseFirestore.instance
          .collection('activities')
          .doc(widget.activity.id)
          .update({'rpe2d': value.toMap()});
      if (mounted) {
        setState(() => _rpe2d = value);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? '2D-RPE saved (${value.effort}/10 · ${value.feeling}/10).'
                  : '2D-RPE gespeichert (${value.effort}/10 · ${value.feeling}/10).',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Failed to save 2D-RPE: $e'
                  : 'Speichern fehlgeschlagen: $e',
            ),
          ),
        );
      }
    }
  }

  /// Lädt die Originaldatei (`.FIT` / `.TCX`) sicher über [FitDownloadService]
  /// (nutzt bei Coach-Zugriffen die gehärtete Cloud Function `downloadActivityFit`).
  Future<void> _downloadFitFile({required bool isEn}) async {
    if (_isDownloadingFit) return;
    setState(() => _isDownloadingFit = true);
    try {
      final service = widget.fitDownloadServiceOverride ?? FitDownloadService();
      final result = await service.downloadFitFile(
        widget.activity,
        lang: isEn ? 'en' : 'de',
      );
      if (!mounted) return;
      final msg = switch (result.status) {
        FitDownloadStatus.success => isEn
            ? 'File saved: ${result.fileName ?? 'activity.fit'}'
            : 'Datei gespeichert: ${result.fileName ?? 'activity.fit'}',
        FitDownloadStatus.notFound => isEn
            ? 'No original .FIT file stored for this session.'
            : 'Für diese Einheit ist keine Originaldatei (.FIT) hinterlegt.',
        FitDownloadStatus.cancelled =>
          isEn ? 'Download cancelled.' : 'Download abgebrochen.',
        FitDownloadStatus.error => isEn
            ? 'Download failed: ${result.errorMessage ?? ''}'
            : 'Download fehlgeschlagen: ${result.errorMessage ?? ''}',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) {
        setState(() => _isDownloadingFit = false);
      }
    }
  }

  /// Formatiert Datum & Uhrzeit strikt im ORBIT-Format `dd.mm.yy • HH:mm`.
  String _formatDateTimeDdMmYy24h(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = (dt.year % 100).toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$d.$m.$y · $hh:$mm';
  }

  /// Erzeugt alle „Keine Blackbox“-Rechenwege für die Kern-Kennzahlen dieser Aktivität.
  List<V2MetricCalculationBreakdown> _buildBreakdowns({
    required V2TrimpExpResult trimpResult,
    required V2GapMinettiResult? gapResult,
    required List<V2ZoneTimeBucket> hrZones,
    required bool isEn,
  }) {
    final act = widget.activity;
    final sources = act.dataQuality?.metricSources ?? const {};
    final avgHrOrigin = sources['avgHr'] == 'DEVICE'
        ? MetricOrigin.device
        : MetricOrigin.orbitCalculated;
    final paceOrigin = sources['avgPaceSecPerKm'] == 'DEVICE'
        ? MetricOrigin.device
        : MetricOrigin.orbitCalculated;

    // 1. Belastung (TRIMPexp) — strikt ehrlich bei NO_HR & ungedeckelt > 100
    final isNoHr = trimpResult.hrStatus == TrimpHrStatus.noHr ||
        act.dataQuality?.isWithoutHeartRate == true;

    final trimpBreakdown = V2MetricCalculationBreakdown(
      metricKey: 'trimp',
      title: isEn ? 'Load (TRIMPexp)' : 'Belastung (TRIMPexp)',
      displayValue: isNoHr
          ? (isEn ? 'Without HR' : 'ohne Puls')
          : '${trimpResult.normalizedLoad!.round()}',
      subtitle: isNoHr
          ? (isEn ? 'No load calculated' : 'Keine Belastung berechnet')
          : '${isEn ? 'Raw' : 'Roh'} ${trimpResult.rawTrimp!.toStringAsFixed(1)} · '
              '${isEn ? 'Anchor' : 'Anker'} ${trimpResult.personalAnchor.round()}',
      origin: MetricOrigin.orbitCalculated,
      formula: 'TRIMPexp = Σ (Δt/60) · HRr · 0.64 · e^(k · HRr)  |  '
          'Score = (TRIMP / max(40, P95)) · 100',
      inputs: {
        isEn ? 'Valid 1-Hz HR samples' : 'Gültige 1-Hz-Puls-Samples':
            '${trimpResult.validHrSamples} / ${trimpResult.totalSamples}',
        isEn ? 'HR rest / HR max' : 'Ruhepuls / Max-Puls':
            '${_restingHrBpm.round()} / ${_maxHrBpm.round()} bpm',
        isEn ? 'Exponent k' : 'Banister-Exponent k':
            trimpResult.exponentK.toStringAsFixed(2),
        isEn ? 'Personal P95 anchor' : 'Persönlicher 95%-Anker':
            '${trimpResult.personalAnchor.toStringAsFixed(1)} (min. 40)',
        if (!isNoHr)
          isEn ? 'Raw TRIMPexp' : 'Roh-TRIMPexp':
              trimpResult.rawTrimp!.toStringAsFixed(2),
      },
      plainExplanation: isNoHr
          ? (isEn
              ? 'Because this session has no heart-rate stream, ORBIT intentionally does not fabricate a 0 load.'
              : 'Da diese Einheit keine Pulsdaten enthält, berechnet ORBIT ehrlich keine Belastung statt künstlich 0 anzuzeigen.')
          : (isEn
              ? 'Every individual 1-Hz heart-rate second is exponentially weighted and scaled against your personal 95th-percentile anchor (values above 100 represent exceptionally hard days).'
              : 'Jede einzelne 1-Hz-Pulssekunde wird exponentiell gewichtet und auf deinen persönlichen 95.-Perzentil-Anker skaliert — Werte über 100 zeigen ehrlich harte Belastungstage.'),
    );

    // 2. Pace & GAP (Minetti 2002)
    final rawPaceSec = act.summary?.avgPaceSecPerKm ??
        (act.distanceM > 0 && act.durationSec > 0
            ? (act.durationSec / (act.distanceM / 1000.0))
            : null);
    final isRun = act.sport.toUpperCase() == 'RUN';
    final gapAvailable = isRun && gapResult != null;
    final paceBreakdown = V2MetricCalculationBreakdown(
      metricKey: 'pace_gap',
      title: gapAvailable
          ? (isEn ? 'Pace / GAP (Minetti)' : 'Pace / GAP (Minetti)')
          : (isEn ? 'Average Pace' : 'Ø Pace'),
      displayValue: gapAvailable
          ? V2ActivityAnalytics.formatPace(gapResult.avgGapSecPerKm)
          : V2ActivityAnalytics.formatPace(rawPaceSec),
      subtitle: gapAvailable
          ? '${isEn ? 'Actual' : 'Real'}: ${V2ActivityAnalytics.formatPace(gapResult.avgRawPaceSecPerKm)} · '
              '${gapResult.avgGradePercent >= 0 ? '+' : ''}${gapResult.avgGradePercent.toStringAsFixed(1)} %'
          : (isRun
              ? (isEn ? 'GAP omitted (no altitude)' : 'Ohne Höhe kein GAP')
              : '${(act.distanceM / 1000).toStringAsFixed(2)} km'),
      origin: gapAvailable ? MetricOrigin.orbitCalculated : paceOrigin,
      formula: gapAvailable
          ? 'C(i) = 155.4i⁵ − 30.4i⁴ − 43.3i³ + 46.3i² + 19.5i + 3.6  |  '
              'v_GAP = v · C(i) / 3.6'
          : 'Pace = Bewegungszeit / Distanz (km)',
      inputs: {
        isEn ? 'Distance' : 'Distanz':
            '${(act.distanceM / 1000).toStringAsFixed(2)} km',
        isEn ? 'Actual avg pace' : 'Reale Ø Pace':
            V2ActivityAnalytics.formatPace(rawPaceSec),
        if (gapAvailable) ...{
          isEn ? 'GAP (Minetti 2002)' : 'GAP (Minetti 2002)':
              V2ActivityAnalytics.formatPace(gapResult.avgGapSecPerKm),
          isEn ? 'Average grade' : 'Mittlere Steigung':
              '${gapResult.avgGradePercent.toStringAsFixed(2)} %',
          isEn ? '1-Hz samples used' : '1-Hz-Messpunkte':
              '${gapResult.validSamples}',
        } else if (isRun)
          isEn ? 'Altitude stream' : 'Höhen-Stream': isEn
              ? 'Missing (GAP not estimated)'
              : 'Fehlt (GAP nicht geschätzt)',
      },
      plainExplanation: gapAvailable
          ? (isEn
              ? 'GAP converts uphill and downhill running into the equivalent flat-ground pace using the Minetti (2002) energy cost curve on 1-Hz altitude and speed data.'
              : 'GAP rechnet Anstiege und Gefälle über die Minetti-Energieformel (2002) auf die entsprechende Flachlauf-Pace aus deinen 1-Hz-Höhen- und Geschwindigkeitsdaten um.')
          : (isRun
              ? (isEn
                  ? 'Without an altitude stream, ORBIT never substitutes normal pace as GAP.'
                  : 'Ohne echte 1-Hz-Höhendaten wird GAP bewusst weggelassen und niemals durch die normale Pace ersetzt.')
              : (isEn
                  ? 'Average speed converted into minutes per kilometer over the moving duration.'
                  : 'Durchschnittliches Tempo bezogen auf Distanz und reine Bewegungszeit.')),
    );

    // 3. Herzfrequenz
    final avgHr = act.summary?.avgHr;
    final maxHr = act.summary?.maxHr;
    final hrBreakdown = V2MetricCalculationBreakdown(
      metricKey: 'heart_rate',
      title: isEn ? 'Heart Rate' : 'Herzfrequenz',
      displayValue: isNoHr || avgHr == null
          ? (isEn ? 'Without HR' : 'ohne Puls')
          : '${avgHr.round()} bpm',
      subtitle: (!isNoHr && maxHr != null)
          ? 'Max ${maxHr.round()} bpm · ${trimpResult.hrMissingPercent.toStringAsFixed(1)} % ${isEn ? 'gaps' : 'Lücken'}'
          : (isEn ? 'No sensor signal' : 'Kein Pulssignal'),
      origin: avgHrOrigin,
      formula:
          'Ø HF = (1 / N) · Σ HR_i  |  Lücken % = (N_fehlend / N_gesamt) · 100',
      inputs: {
        isEn ? 'Average HR' : 'Ø Herzfrequenz':
            avgHr != null && !isNoHr ? '${avgHr.round()} bpm' : '–',
        isEn ? 'Maximum HR' : 'Max. Herzfrequenz':
            maxHr != null && !isNoHr ? '${maxHr.round()} bpm' : '–',
        isEn ? 'Valid 1-Hz HR points' : 'Gültige 1-Hz-Punkte':
            '${trimpResult.validHrSamples} / ${trimpResult.totalSamples}',
        isEn ? 'Missing ratio' : 'Lücken-Anteil':
            '${trimpResult.hrMissingPercent.toStringAsFixed(1)} %',
      },
      plainExplanation: isNoHr
          ? (isEn
              ? 'No heart-rate sensor samples were recorded in this file.'
              : 'In dieser Aktivität wurden keine Herzfrequenzdaten aufgezeichnet.')
          : (trimpResult.hasHrDropoutWarning
              ? (isEn
                  ? 'More than 5 % of 1-Hz heart-rate values are missing, so HR metrics and load should be read with care.'
                  : 'Mehr als 5 % der 1-Hz-Pulswerte fehlen (z. B. Sensor-Aussetzer), daher ist die Puls-Auswertung eingeschränkt belastbar.')
              : (isEn
                  ? 'Heart rate was captured reliably across the session and matches the 1-Hz telemetry stream.'
                  : 'Die Herzfrequenz wurde lückenarm im 1-Hz-Takt aufgezeichnet und bildet die Grundlage für Zonen und TRIMPexp.')),
    );

    // 4. Zonenverteilung (Z1–Z5)
    final dominantZone = hrZones.isNotEmpty
        ? hrZones.reduce((a, b) => a.seconds >= b.seconds ? a : b)
        : null;
    final zonesBreakdown = V2MetricCalculationBreakdown(
      metricKey: 'zones',
      title: isEn ? 'Zone Focus (1 Hz)' : 'Zonen-Schwerpunkt',
      displayValue: dominantZone != null
          ? 'Z${dominantZone.zone} (${dominantZone.percent.round()} %)'
          : (isEn ? 'Without HR' : 'ohne Puls'),
      subtitle: dominantZone != null
          ? dominantZone.label
          : (isEn ? 'No HR zones available' : 'Keine HF-Zonen berechenbar'),
      origin: MetricOrigin.orbitCalculated,
      formula: _lthrBpm != null
          ? 'Z1 < 81 % · Z2 81–89 % · Z3 89–94 % · Z4 94–100 % · Z5 > 100 % LTHR'
          : 'Z1 < 60 % · Z2 60–70 % · Z3 70–80 % · Z4 80–90 % · Z5 ≥ 90 % HFmax',
      inputs: {
        isEn ? 'Zone anchor' : 'Zonen-Anker': _lthrBpm != null
            ? 'LTHR ${_lthrBpm!.round()} bpm'
            : 'HFmax ${_maxHrBpm.round()} bpm',
        for (final z in hrZones)
          'Z${z.zone} (${z.minBpm}–${z.maxBpm} bpm)':
              '${V2ActivityAnalytics.formatDuration(z.seconds.toDouble())} (${z.percent.toStringAsFixed(1)} %)',
      },
      plainExplanation: dominantZone != null
          ? (isEn
              ? 'Each 1-Hz heart-rate second is assigned directly to your active training zones so you see where the physiological stimulus landed.'
              : 'Jede gültige 1-Hz-Sekunde wird direkt deinen aktiven Trainingszonen zugeordnet — so siehst du exakt, wo der Trainingsreiz lag.')
          : (isEn
              ? 'Without heart-rate samples, ORBIT does not invent an estimated zone breakdown.'
              : 'Ohne Herzfrequenzdaten erfindet ORBIT keine geschätzte Zonenverteilung.'),
    );

    return [trimpBreakdown, paceBreakdown, hrBreakdown, zonesBreakdown];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';
    final isCoachReadOnly = _isCoachReadOnly();

    final scaffoldBg = AppColors.scaffoldBg(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final sportColor = AppColors.resolveSportColor(
      widget.activity.sport,
      isDark: isDark,
    );

    final stream = _stream ?? const ActivityStream(lengthSec: 0, points: []);
    if (_cachedTrimp == null || _cachedIsEn != isEn) {
      _recomputeCachedAnalytics(isEn: isEn);
    }
    final trimpResult = _cachedTrimp!;
    final isRun = widget.activity.sport.toUpperCase() == 'RUN';
    final gapResult = _cachedGap;
    final hrZones = _cachedHrZones;
    final slidingPrs = _cachedSlidingPrs;

    final breakdowns = _buildBreakdowns(
      trimpResult: trimpResult,
      gapResult: gapResult,
      hrZones: hrZones,
      isEn: isEn,
    );

    final movingSec =
        widget.activity.movingTimeSec ?? widget.activity.durationSec;
    final elapsedSec = widget.activity.elapsedTimeSec ?? movingSec;
    final localDt = widget.activity.startTimeUtc.toLocal();

    // Wenn kein 1-Hz-Stream aus Storage geladen werden konnte, aber Firestore reale
    // Herzfrequenzdaten enthält, niemals fälschlich als „ohne Puls“ (NO_HR) einstufen.
    final hasFirestoreHr = (widget.activity.summary?.avgHr ?? 0) > 0 &&
        widget.activity.dataQuality?.isWithoutHeartRate != true;
    final hasNoHr = widget.activity.dataQuality?.isWithoutHeartRate == true ||
        (trimpResult.hrStatus == TrimpHrStatus.noHr &&
            (stream.points.isNotEmpty || !hasFirestoreHr));
    final hasDropout = !hasNoHr &&
        (trimpResult.hasHrDropoutWarning ||
            widget.activity.dataQuality?.hasHrDropoutWarning == true);

    final ViewLevelConfig viewConfig = widget.viewLevelConfigOverride ??
        ref.watch(activeViewLevelConfigProvider);
    final rawPath = widget.activity.rawFilePath?.trim() ?? '';
    // Auch ältere Garmin-Aktivitäten freigeben, deren rawFilePath früher auf .json
    // überschrieben wurde: downloadActivityFit löst sicher auf users/{uid}/rawActivities/{id}.fit auf.
    final hasDownloadableRawFile =
        (rawPath.isNotEmpty && !rawPath.toLowerCase().endsWith('.json')) ||
            widget.activity.id.startsWith('garmin_');

    return Scaffold(
      key: const Key('v2_activity_detail_cockpit_screen'),
      backgroundColor: scaffoldBg,
      appBar: AppBar(
        backgroundColor: cardBg,
        foregroundColor: primaryText,
        title: Text(
          isEn ? 'Training Details' : 'Trainingsdetails',
          style: TextStyle(color: primaryText),
        ),
        actions: [
          if (viewConfig.showFitDownloadProminent &&
              !viewConfig.isCoachBasicDownloadMode &&
              hasDownloadableRawFile)
            IconButton(
              key: const Key('v2_activity_header_fit_download_btn'),
              tooltip: isEn ? 'Download .FIT file' : '.FIT-Datei herunterladen',
              icon: _isDownloadingFit
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                      ),
                    )
                  : Icon(Icons.download_rounded, color: accent),
              onPressed:
                  _isDownloadingFit ? null : () => _downloadFitFile(isEn: isEn),
            ),
        ],
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: accent))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: double.infinity),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. Header-Karte (Sportart, Titel, dd.mm.yy · 24h, Moving vs. Elapsed)
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: sportColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    _sportIcon(widget.activity.sport),
                                    color: sportColor,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.activity.title.isNotEmpty
                                            ? widget.activity.title
                                            : widget.activity.sport,
                                        style: AppTypography.headline.copyWith(
                                          fontSize: 19,
                                          color: primaryText,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${widget.activity.sport} · ${_formatDateTimeDdMmYy24h(localDt)}',
                                        style: AppTypography.bodySmall.copyWith(
                                          color: secondaryText,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (isCoachReadOnly)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      isEn ? 'Coach View' : 'Coach-Ansicht',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: accent,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _CompactMetaChip(
                                  label: isEn ? 'Moving' : 'Bewegung',
                                  value: V2ActivityAnalytics.formatDuration(
                                    movingSec,
                                  ),
                                  isDark: isDark,
                                ),
                                _CompactMetaChip(
                                  label: isEn ? 'Elapsed' : 'Gesamtzeit',
                                  value: V2ActivityAnalytics.formatDuration(
                                    elapsedSec,
                                  ),
                                  isDark: isDark,
                                ),
                                if (widget.activity.distanceM > 0)
                                  _CompactMetaChip(
                                    label: isEn ? 'Distance' : 'Distanz',
                                    value:
                                        '${(widget.activity.distanceM / 1000).toStringAsFixed(2)} km',
                                    isDark: isDark,
                                  ),
                                if (widget.activity.summary?.elevationGainM !=
                                    null)
                                  _CompactMetaChip(
                                    label: isEn ? 'Elevation' : 'Höhenmeter',
                                    value:
                                        '+${widget.activity.summary!.elevationGainM!.round()} m',
                                    isDark: isDark,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 2. COACH-BASIS-MODUS: Kompakte Einheitsübersicht + direkter .FIT-Download
                      if (viewConfig.isCoachBasicDownloadMode) ...[
                        _CoachBasicDownloadCard(
                          key: const Key('coach_basic_download_card'),
                          activity: widget.activity,
                          hasDownloadableRawFile: hasDownloadableRawFile,
                          isDownloading: _isDownloadingFit,
                          isDark: isDark,
                          isEn: isEn,
                          onDownload: () => _downloadFitFile(isEn: isEn),
                        ),
                        const SizedBox(height: 14),
                      ] else ...[
                        // 2a. Ehrlicher Datenqualitäts-Hinweis (`NO_HR` oder > 5 % Puls-Lücken)
                        if ((hasNoHr || hasDropout) &&
                            viewConfig.showDataQualityTechnicalBanner) ...[
                          _DataQualityNoticeBanner(
                            isNoHr: hasNoHr,
                            missingPercent: trimpResult.hrMissingPercent > 0
                                ? trimpResult.hrMissingPercent
                                : (widget.activity.dataQuality
                                        ?.hrMissingPercent ??
                                    0.0),
                            isDark: isDark,
                            isEn: isEn,
                          ),
                          const SizedBox(height: 12),
                        ],

                        // 3. Kern-Kennzahlen (Basis: ruhige Alltagswerte; Fortgeschritten/Experte: aufklappbare Formeln)
                        if (viewConfig.showFormulaBreakdowns) ...[
                          Text(
                            isEn
                                ? 'Key Metrics — Tap any card for formula & data source'
                                : 'Kern-Kennzahlen — Tippe für Formel & Rechenweg (Keine Blackbox)',
                            style: AppTypography.label.copyWith(
                              color: secondaryText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...breakdowns.map((b) {
                            final isExpanded =
                                _expandedMetricKey == b.metricKey;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _ExpandableMetricCard(
                                breakdown: b,
                                isExpanded: isExpanded,
                                isDark: isDark,
                                isEn: isEn,
                                onTap: () {
                                  setState(() {
                                    _expandedMetricKey =
                                        isExpanded ? null : b.metricKey;
                                  });
                                },
                              ),
                            );
                          }),
                        ] else ...[
                          _BasicMetricsSummaryCard(
                            key: const Key('athlete_basic_metrics_card'),
                            activity: widget.activity,
                            movingSec: movingSec,
                            isDark: isDark,
                            isEn: isEn,
                          ),
                          const SizedBox(height: 12),
                        ],

                        // 4. Visueller Zonen-Balken (grober Balken bereits ab Basis-Level)
                        if (hrZones.isNotEmpty &&
                            viewConfig.showCoarseZoneBar) ...[
                          const SizedBox(height: 4),
                          _HrZoneDistributionCard(
                            zones: hrZones,
                            isDark: isDark,
                            isEn: isEn,
                          ),
                          const SizedBox(height: 14),
                        ],

                        // 5. GPX-Spur (strikt Logo-Volt #CDFB17 mit synchronem 1-Hz-Scrubbing;
                        // Fallback auf Firestore-`gpxPreviewPoints`, falls Storage-Stream ohne GPS)
                        if (viewConfig.showGpxPreview) ...[
                          V2GpxTrackCard(
                            points: _resolveGpxTrackPoints(stream),
                            distanceM: widget.activity.distanceM,
                            languageCode: lang,
                            scrubbedPoint: _scrubbedPoint,
                          ),
                          const SizedBox(height: 14),
                        ],

                        // Ehrlicher Hinweis bei älteren Aktivitäten ohne 1-Hz-Rohdaten in Storage
                        if (stream.points.isEmpty &&
                            (viewConfig.showOneHzCharts ||
                                viewConfig.showGpxPreview) &&
                            _resolveGpxTrackPoints(stream).isEmpty) ...[
                          Container(
                            key: const Key('v2_legacy_no_stream_notice'),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: subtleBg,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: AppColors.cardBorderFor(isDark: isDark),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  size: 18,
                                  color: secondaryText,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _streamLoadErrorCode == 'unauthorized' ||
                                            _streamLoadErrorCode ==
                                                'permission-denied'
                                        ? (isEn
                                            ? 'No permission to load 1-Hz telemetry files for this activity.'
                                            : 'Keine Berechtigung zum Laden der 1-Hz-Rohdaten dieser Aktivität.')
                                        : (isEn
                                            ? 'No 1-Hz telemetry or GPS track file is stored for this older activity. Saved summary metrics and laps remain available.'
                                            : 'Für diese ältere Aktivität liegen keine 1-Hz-Rohdaten oder GPS-Spuren in der Datenbank vor. Gespeicherte Kennzahlen und Runden bleiben vollständig erhalten.'),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.4,
                                      color: secondaryText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        // 6. 1-Hz-Telemetrie-Charts (Experte & Coach-Vollanalyse)
                        if (viewConfig.showOneHzCharts) ...[
                          V2OneHzChartsWidget(
                            stream: stream,
                            gapResult: gapResult,
                            sport: widget.activity.sport,
                            languageCode: lang,
                            onScrubPointChanged: (pt) {
                              if (mounted && _scrubbedPoint != pt) {
                                setState(() => _scrubbedPoint = pt);
                              }
                            },
                          ),
                          const SizedBox(height: 14),
                        ],

                        // 6b. Abgedrückte Runden (Laps) als proportionale Blöcke (ab Fortgeschritten)
                        if (viewConfig.showLapBlocks &&
                            (widget.activity.laps ?? const []).isNotEmpty) ...[
                          V2LapBlocksCard(
                            laps: widget.activity.laps!,
                            sport: widget.activity.sport,
                            ftpWatts: _ftpWatts,
                            lthrBpm: _lthrBpm,
                            maxHrBpm: _maxHrBpm,
                            thresholdPaceSecPerKm: _thresholdPaceSecPerKm,
                            languageCode: lang,
                          ),
                          const SizedBox(height: 14),
                        ],

                        // 7. Interaktiver 2D-RPE-Quadrant (Athlet speichert, Coach liest)
                        if (viewConfig.showRpeQuadrant) ...[
                          V2RpeQuadrantWidget(
                            initialValue: _rpe2d,
                            isReadOnly: isCoachReadOnly,
                            languageCode: lang,
                            onSave: (val) => _saveRpe2d(val, isEn: isEn),
                          ),
                          const SizedBox(height: 14),
                        ],

                        // 8. Automatische PR-Erkennung im gleitenden Distanzfenster (ab Fortgeschritten)
                        if (isRun && viewConfig.showSlidingWindowPrs) ...[
                          _SlidingWindowPrsCard(
                            prs: slidingPrs,
                            isDark: isDark,
                            isEn: isEn,
                            subtleBg: subtleBg,
                          ),
                          const SizedBox(height: 14),
                        ],
                      ],

                      // 9. Einheits-Kommentare inkl. „Im Chat teilen“ (Phase 2.6)
                      V2TrainingCommentsSection(
                        parentCollection: 'activities',
                        parentId: widget.activity.id,
                        athleteId: widget.activity.athleteId,
                        languageCode: lang,
                        activitySnapshot: ActivityShareSnapshot(
                          activityId: widget.activity.id,
                          title: widget.activity.title.isNotEmpty
                              ? widget.activity.title
                              : widget.activity.sport,
                          sport: widget.activity.sport,
                          date: widget.activity.localDate,
                          durationSec: widget.activity.durationSec.round(),
                          distanceM: widget.activity.distanceM,
                          avgPowerW: widget.activity.summary?.avgPowerW,
                          avgHr: widget.activity.summary?.avgHr,
                          gpxPreviewPoints: widget.activity.gpxPreviewPoints ??
                              _extractStreamGpxPreview(stream.points),
                        ),
                      ),
                      // 10. Einheit löschen (ausschließlich für den Eigentümer-Athleten, nicht für Coaches)
                      if (!isCoachReadOnly) ...[
                        const SizedBox(height: 20),
                        OutlinedButton.icon(
                          key: const Key('v2_activity_delete_button'),
                          onPressed: _isDeleting
                              ? null
                              : () => _confirmAndDeleteActivity(isEn: isEn),
                          icon: _isDeleting
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.statusError(isDark: isDark),
                                  ),
                                )
                              : Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                  color: AppColors.statusError(isDark: isDark),
                                ),
                          label: Text(
                            isEn ? 'Delete workout' : 'Einheit löschen',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.statusError(isDark: isDark),
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            side: BorderSide(
                              color: AppColors.statusError(isDark: isDark)
                                  .withValues(alpha: 0.55),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  /// Liefert die GPS-Punkte für [V2GpxTrackCard]: bevorzugt zwingend den
  /// hochauflösenden 1-Hz-Stream (sobald mindestens 2 gültige Koordinaten vorhanden sind)
  /// und nutzt die 48 `gpxPreviewPoints` ausschließlich als Vorab-Vorschau oder für
  /// Alt-Einheiten ohne geladenen Stream.
  List<ActivityStreamPoint> _resolveGpxTrackPoints(ActivityStream stream) {
    final streamGpsPoints = stream.points
        .where(
          (p) =>
              p.lat != null &&
              p.lng != null &&
              p.lat!.isFinite &&
              p.lng!.isFinite,
        )
        .toList(growable: false);
    if (streamGpsPoints.length >= 2) {
      return streamGpsPoints;
    }
    final preview = widget.activity.gpxPreviewPoints;
    if (preview == null || preview.length < 2) return stream.points;
    return [
      for (int i = 0; i < preview.length; i++)
        ActivityStreamPoint(
          timeSec: i,
          lat: preview[i].lat,
          lng: preview[i].lng,
        ),
    ];
  }

  /// Extrahiert eine kompakte GPX-Vorschau (max. 48 Punkte) aus dem 1-Hz-Stream.
  List<GpxPreviewPoint>? _extractStreamGpxPreview(
    List<ActivityStreamPoint> points,
  ) {
    final gps = points
        .where((p) => p.lat != null && p.lng != null)
        .map((p) => GpxPreviewPoint(lat: p.lat!, lng: p.lng!))
        .toList(growable: false);
    if (gps.length < 2) return null;
    return GpxPreviewPoint.downsample(gps, maxPoints: 48);
  }

  /// Liefert das passende Sportart-Icon.
  IconData _sportIcon(String sport) {
    switch (sport.toUpperCase()) {
      case 'BIKE':
        return Icons.directions_bike_rounded;
      case 'RUN':
        return Icons.directions_run_rounded;
      case 'SWIM':
        return Icons.pool_rounded;
      case 'TRIATHLON':
      case 'MULTISPORT':
        return Icons.sports_score_rounded;
      default:
        return Icons.fitness_center_rounded;
    }
  }
}

/// Kompaktes Metadaten-Badge für Bewegungszeit, Gesamtzeit, Distanz und Höhenmeter.
class _CompactMetaChip extends StatelessWidget {
  final String label;
  final String value;
  final bool isDark;

  const _CompactMetaChip({
    required this.label,
    required this.value,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.subtleSurface(isDark: isDark),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 11.5,
              color: AppColors.secondaryText(isDark: isDark),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryText(isDark: isDark),
            ),
          ),
        ],
      ),
    );
  }
}

/// Datenqualitäts-Hinweis für fehlende Herzfrequenz (`NO_HR`) oder > 5 % Puls-Lücken.
class _DataQualityNoticeBanner extends StatelessWidget {
  final bool isNoHr;
  final double missingPercent;
  final bool isDark;
  final bool isEn;

  const _DataQualityNoticeBanner({
    required this.isNoHr,
    required this.missingPercent,
    required this.isDark,
    required this.isEn,
  });

  @override
  Widget build(BuildContext context) {
    final tone = AppColors.statusWarning(isDark: isDark);
    return Container(
      key: Key(isNoHr ? 'v2_no_hr_banner' : 'v2_hr_dropout_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tone.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(
            isNoHr ? Icons.heart_broken_outlined : Icons.warning_amber_rounded,
            color: tone,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isNoHr
                  ? (isEn
                      ? 'Without HR: No heart-rate data recorded — load and HR zones are intentionally not calculated.'
                      : 'Ohne Puls: Keine Herzfrequenzdaten aufgezeichnet — Belastung (TRIMPexp) und HF-Zonen werden bewusst nicht berechnet.')
                  : (isEn
                      ? 'HR data quality notice: ${missingPercent.toStringAsFixed(1)} % missing 1-Hz heart-rate samples (> 5 %).'
                      : 'Datenqualitäts-Hinweis: ${missingPercent.toStringAsFixed(1)} % Lücken im 1-Hz-Puls-Stream (> 5 %).'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryText(isDark: isDark),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Antippbare Kennzahlen-Karte mit direkt darunter aufklappendem Inline-Rechenweg („Keine Blackbox“).
class _ExpandableMetricCard extends StatelessWidget {
  final V2MetricCalculationBreakdown breakdown;
  final bool isExpanded;
  final bool isDark;
  final bool isEn;
  final VoidCallback onTap;

  const _ExpandableMetricCard({
    required this.breakdown,
    required this.isExpanded,
    required this.isDark,
    required this.isEn,
    required this.onTap,
  });

  /// Ordnet den internen Metrik-Schlüssel dem passenden Fachbegriff für das `ⓘ`-Info-Icon zu.
  OrbitTermKey? _termKeyForMetric(String metricKey) {
    switch (metricKey) {
      case 'trimp_exp':
        return OrbitTermKey.trimpExp;
      case 'pace_gap':
        return OrbitTermKey.gap;
      case 'heart_rate':
        return OrbitTermKey.maxHr;
      case 'zones':
        return OrbitTermKey.litMitHit;
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.primaryAccent(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);

    final originLabel = breakdown.origin == MetricOrigin.device
        ? (isEn ? 'Device' : 'Gerät')
        : (isEn ? 'ORBIT calculated' : 'ORBIT berechnet');
    final originColor = breakdown.origin == MetricOrigin.device
        ? (isDark ? AppColors.z2Dark : AppColors.z2Light)
        : accent;

    return Container(
      key: Key('v2_metric_card_${breakdown.metricKey}'),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isExpanded ? accent : borderColor,
          width: isExpanded ? 1.4 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: Key('v2_metric_toggle_${breakdown.metricKey}'),
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                breakdown.title,
                                style: AppTypography.label.copyWith(
                                  fontSize: 12,
                                  color: secondaryText,
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (_termKeyForMetric(breakdown.metricKey) !=
                                null) ...[
                              const SizedBox(width: 4),
                              TermInfoIcon(
                                term: _termKeyForMetric(breakdown.metricKey)!,
                                size: 15,
                              ),
                            ],
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: originColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                originLabel,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: originColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              breakdown.displayValue,
                              key:
                                  Key('v2_metric_value_${breakdown.metricKey}'),
                              style: AppTypography.headline.copyWith(
                                fontSize: 20,
                                color: primaryText,
                              ),
                            ),
                            if (breakdown.subtitle != null) ...[
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  breakdown.subtitle!,
                                  style: AppTypography.label.copyWith(
                                    fontSize: 11.5,
                                    color: secondaryText,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    isExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: secondaryText,
                  ),
                ],
              ),
            ),
          ),

          // Inline-Rechenweg direkt unterhalb der Kennzahl (KEIN Modal-Popup!)
          if (isExpanded)
            Container(
              key: Key('v2_metric_breakdown_${breakdown.metricKey}'),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(13),
                ),
                border: Border(top: BorderSide(color: borderColor)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isEn ? 'Formula' : 'Formel',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: secondaryText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderColor),
                    ),
                    child: Text(
                      breakdown.formula,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: primaryText,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isEn
                        ? 'Inputs for this session'
                        : 'Eingabewerte dieser Einheit',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: secondaryText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ...breakdown.inputs.entries.map(
                    (entry) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            entry.key,
                            style: TextStyle(
                              fontSize: 12,
                              color: secondaryText,
                            ),
                          ),
                          Text(
                            entry.value,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: primaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    breakdown.plainExplanation,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: primaryText,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 1-Hz-Herzfrequenz-Zonenverteilung mit markenunabhängigen Z1–Z5-Farbtokens.
class _HrZoneDistributionCard extends StatelessWidget {
  final List<V2ZoneTimeBucket> zones;
  final bool isDark;
  final bool isEn;

  const _HrZoneDistributionCard({
    required this.zones,
    required this.isDark,
    required this.isEn,
  });

  @override
  Widget build(BuildContext context) {
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    return Container(
      key: const Key('v2_hr_zones_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardBg(isDark: isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isEn ? 'Time in HR Zones (1 Hz)' : 'Zeit in HF-Zonen (1 Hz)',
            style: AppTypography.title.copyWith(
              fontSize: 15,
              color: primaryText,
            ),
          ),
          const SizedBox(height: 12),
          ...zones.map((z) {
            final zoneColor = AppColors.zoneColor(z.zone, isDark: isDark);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 112,
                    child: Text(
                      z.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: primaryText,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(
                        value: (z.percent / 100.0).clamp(0.0, 1.0),
                        minHeight: 10,
                        backgroundColor:
                            AppColors.subtleSurface(isDark: isDark),
                        color: zoneColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 78,
                    child: Text(
                      '${V2ActivityAnalytics.formatDuration(z.seconds.toDouble())} · ${z.percent.round()}%',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

/// Karte für die automatische PR-Erkennung per gleitendem Distanzfenster (Elapsed Time).
class _SlidingWindowPrsCard extends StatelessWidget {
  final List<V2SlidingWindowPr> prs;
  final bool isDark;
  final bool isEn;
  final Color subtleBg;

  const _SlidingWindowPrsCard({
    required this.prs,
    required this.isDark,
    required this.isEn,
    required this.subtleBg,
  });

  @override
  Widget build(BuildContext context) {
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final successColor = AppColors.statusSuccess(isDark: isDark);

    return Container(
      key: const Key('v2_sliding_prs_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardBg(isDark: isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isEn
                ? 'Best Efforts (Sliding Distance Window · Elapsed Time)'
                : 'Beste Abschnitte (Gleitendes Distanzfenster · Gesamtzeit)',
            style: AppTypography.title.copyWith(
              fontSize: 15,
              color: primaryText,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isEn
                ? 'ORBIT calculated vs. stored Device PRs'
                : 'Ehrlicher Vergleich: ORBIT berechnet vs. hinterlegte Geräte-Bestzeiten',
            style: AppTypography.label.copyWith(
              fontSize: 11.5,
              color: secondaryText,
            ),
          ),
          const SizedBox(height: 12),
          if (prs.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Text(
                isEn
                    ? 'Distance too short for standard benchmarks (starting at 400 m).'
                    : 'Distanz zu kurz für Standard-Benchmarks (ab 400 m).',
                style: TextStyle(fontSize: 12, color: secondaryText),
              ),
            )
          else
            ...prs.map((pr) {
              final label = isEn ? pr.labelEn : pr.labelDe;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: pr.isFasterThanDevice ? successColor : borderColor,
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 92,
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: primaryText,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${V2ActivityAnalytics.formatDuration(pr.elapsedTimeSec)} '
                            '(${V2ActivityAnalytics.formatPace(pr.paceSecPerKm)})',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: primaryText,
                            ),
                          ),
                          Text(
                            pr.deviceRecordSec != null
                                ? '${isEn ? 'Device PR' : 'Gerät-PR'}: '
                                    '${V2ActivityAnalytics.formatDuration(pr.deviceRecordSec!)} '
                                    '(${pr.deltaVsDeviceSec! <= 0 ? '' : '+'}${pr.deltaVsDeviceSec!.toStringAsFixed(1)} s)'
                                : (isEn
                                    ? 'ORBIT calculated (no Device PR stored)'
                                    : 'ORBIT berechnet (kein Gerät-PR hinterlegt)'),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: pr.isFasterThanDevice
                                  ? successColor
                                  : secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (pr.isFasterThanDevice)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: successColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          isEn ? 'New PR' : 'Neuer PR',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: successColor,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

/// Kompakte Einheits-Übersichtskarte für den **Coach-Basis-Modus** (`simpleDownload`).
///
/// Was: Zeigt ausschließlich Kernfakten (Dauer, Distanz, Ø Puls, Ø Watt, Ø Tempo)
/// sowie einen prominenten Direkt-Download-Button für die `.FIT`-Originaldatei
/// (oder einen klaren Hinweis bei fehlender Rohdatei) — ohne überladene Analyse-Charts.
/// Warum: Ermöglicht Trainern, die extern analysieren (WKO5, GoldenCheetah),
/// eine ruhige, schnelle Dateibeschaffung bei vollem Schutz über `downloadActivityFit`.
class _CoachBasicDownloadCard extends StatelessWidget {
  final Activity activity;
  final bool hasDownloadableRawFile;
  final bool isDownloading;
  final bool isDark;
  final bool isEn;
  final VoidCallback onDownload;

  const _CoachBasicDownloadCard({
    super.key,
    required this.activity,
    required this.hasDownloadableRawFile,
    required this.isDownloading,
    required this.isDark,
    required this.isEn,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = AppColors.onPrimaryAccent(isDark: isDark);
    final summary = activity.summary;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isEn
                ? 'Compact Session Overview (Coach Basic Mode)'
                : 'Kompakte Einheitsübersicht (Coach-Basis-Modus)',
            style: AppTypography.title.copyWith(
              color: primaryText,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _CompactMetaChip(
                label: isEn ? 'Duration' : 'Dauer',
                value: V2ActivityAnalytics.formatDuration(activity.durationSec),
                isDark: isDark,
              ),
              if (activity.distanceM > 0)
                _CompactMetaChip(
                  label: isEn ? 'Distance' : 'Distanz',
                  value: '${(activity.distanceM / 1000).toStringAsFixed(2)} km',
                  isDark: isDark,
                ),
              if ((summary?.avgHr ?? 0) > 0)
                _CompactMetaChip(
                  label: isEn ? 'Avg HR' : 'Ø Puls',
                  value: '${summary!.avgHr!.round()} bpm',
                  isDark: isDark,
                ),
              if ((summary?.avgPowerW ?? 0) > 0)
                _CompactMetaChip(
                  label: isEn ? 'Avg Power' : 'Ø Leistung',
                  value: '${summary!.avgPowerW!.round()} W',
                  isDark: isDark,
                ),
              if ((summary?.avgPaceSecPerKm ?? 0) > 0)
                _CompactMetaChip(
                  label: isEn ? 'Avg Pace' : 'Ø Tempo',
                  value: V2ActivityAnalytics.formatPace(
                    summary!.avgPaceSecPerKm!,
                  ),
                  isDark: isDark,
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (hasDownloadableRawFile)
            FilledButton.icon(
              key: const Key('coach_basic_fit_download_btn'),
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: onAccent,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: isDownloading ? null : onDownload,
              icon: isDownloading
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: onAccent,
                      ),
                    )
                  : const Icon(Icons.download_rounded, size: 18),
              label: Text(
                isEn
                    ? 'Download Original File (.FIT)'
                    : 'Originaldatei (.FIT) herunterladen',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          else
            Container(
              key: const Key('coach_basic_no_raw_file_hint'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.subtleSurface(isDark: isDark),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 18, color: secondaryText),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isEn
                          ? 'No original .FIT file available for this session.'
                          : 'Für diese Einheit ist keine Originaldatei (.FIT) vorhanden.',
                      style: AppTypography.bodySmall.copyWith(
                        color: secondaryText,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Ruhige Basis-Kennzahlenkarte für Athleten im Basis-Level (`ExperienceLevel.beginner`).
///
/// Was: Stellt ausschließlich verständliche Alltagswerte (Bewegungszeit, Distanz,
/// Ø Tempo, Ø Puls) ohne Formel- oder Abkürzungs-Jargon dar.
class _BasicMetricsSummaryCard extends StatelessWidget {
  final Activity activity;
  final double movingSec;
  final bool isDark;
  final bool isEn;

  const _BasicMetricsSummaryCard({
    super.key,
    required this.activity,
    required this.movingSec,
    required this.isDark,
    required this.isEn,
  });

  @override
  Widget build(BuildContext context) {
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final summary = activity.summary;
    final avgPace = summary?.avgPaceSecPerKm ??
        (activity.distanceM > 0 && movingSec > 0
            ? movingSec / (activity.distanceM / 1000.0)
            : null);

    return Container(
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
            isEn ? 'Key Summary' : 'Überblick',
            style: AppTypography.title.copyWith(
              color: primaryText,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _CompactMetaChip(
                label: isEn ? 'Duration' : 'Dauer',
                value: V2ActivityAnalytics.formatDuration(movingSec),
                isDark: isDark,
              ),
              if (activity.distanceM > 0)
                _CompactMetaChip(
                  label: isEn ? 'Distance' : 'Distanz',
                  value: '${(activity.distanceM / 1000).toStringAsFixed(2)} km',
                  isDark: isDark,
                ),
              if (avgPace != null && avgPace > 0)
                _CompactMetaChip(
                  label: isEn ? 'Avg Pace' : 'Ø Tempo',
                  value: V2ActivityAnalytics.formatPace(avgPace),
                  isDark: isDark,
                ),
              if ((summary?.avgHr ?? 0) > 0)
                _CompactMetaChip(
                  label: isEn ? 'Avg Heart Rate' : 'Ø Puls',
                  value: '${summary!.avgHr!.round()} bpm',
                  isDark: isDark,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
