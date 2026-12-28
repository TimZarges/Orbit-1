/// Datei-Header: `lib/features/diagnostics/screens/v2_zones_diagnostics_screen.dart`
/// Zweck: V2.0.0 Bildschirm „Leistungsdiagnostik & Zonen“ (Phase 2.2) für Athleten
/// und aktiv verbundene Coaches. Visualisiert und pflegt Herzfrequenzzonen (Z1–Z5,
/// LTHR vs. %HFmax + 10s-Max-Plausibilität), Lauf-Tempozonen (VDOT / Schwelle inkl.
/// 18-Monate-Warnung), Rad-Leistungszonen (Coggan Z1–Z7) sowie das 3-Zonen-Modell
/// (LIT / MIT / HIT) inkl. Neuberechnung und manueller Feinjustierung.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/diagnostics/screens/`),
/// strikt nach `docs/design/COLOR_SYSTEM_V1.md` (Light: Navy `#001F47`, kein Volt
/// auf Hell; Dark: Volt `#CDFB17`; Zonen Z1–Z7 markenunabhängig), DE/EN, `dd.mm.yy`.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/utils/country_date_time_formatter.dart';
import '../../../core/widgets/term_info_icon.dart';
import '../../profile/models/advanced_profile_data.dart';
import '../../settings/providers/settings_provider.dart';
import '../domain/zone_calculator.dart';
import '../models/training_zones_config.dart';

/// V2.0.0 Leistungsdiagnostik- & Zonen-Bildschirm für Athlet und Coach.
///
/// Was:
/// - Lädt Schwellenwerte, Bestleistungen und gespeicherte Zonen des Athleten
///   (`users/{uid}` sowie `users/{uid}/diagnostics/zones`).
/// - Berechnet Puls- (Z1–Z5), Lauf- (VDOT/Schwelle), Rad- (FTP Z1–Z7) und
///   3-Zonen-Bereiche (LIT/MIT/HIT) transparent mit Quellen-Kennzeichnung.
/// - Ermöglicht Athlet und verbundenem Coach das Neuberechnen oder manuelle
///   Feinjustieren einzelner Zonen inkl. Hinweis „Manuell angepasst“ + Datum.
/// Warum: Trennt V2-Diagnostik sauber hinter `ReleaseConfig.isV2Enabled` und
/// erfüllt alle 4 Prüf-Perspektiven aus `AGENTS.md` Abschnitt 8.3.
class V2ZonesDiagnosticsScreen extends ConsumerStatefulWidget {
  /// Optionaler Ziel-Athlet (falls Coach die Diagnostik eines Athleten öffnet).
  final String? athleteId;

  /// Optionaler Anzeigename des betrachteten Athleten für die Coach-Ansicht.
  final String? athleteName;

  /// Optionale Test-Daten für `users/{uid}` (ohne Firestore).
  final Map<String, dynamic>? initialUserDocOverride;

  /// Optionale Test-Daten für `users/{uid}/diagnostics/zones` (ohne Firestore).
  final Map<String, dynamic>? initialDiagnosticsDocOverride;

  /// Optionales Rollen-Override für isolierte Widget-Tests (`'ATHLETE'` / `'TRAINER'`).
  final String? actorRoleOverride;

  /// Optionales Referenzdatum für deterministische VDOT-Alterstests.
  final DateTime? referenceDateOverride;

  /// Optionaler Speicher-Callback für isolierte Widget-Tests.
  final Future<void> Function(Map<String, dynamic> diagnosticsPayload)?
      onSaveOverride;

  /// Erstellt den [V2ZonesDiagnosticsScreen].
  const V2ZonesDiagnosticsScreen({
    super.key,
    this.athleteId,
    this.athleteName,
    this.initialUserDocOverride,
    this.initialDiagnosticsDocOverride,
    this.actorRoleOverride,
    this.referenceDateOverride,
    this.onSaveOverride,
  });

  @override
  ConsumerState<V2ZonesDiagnosticsScreen> createState() =>
      _V2ZonesDiagnosticsScreenState();
}

class _V2ZonesDiagnosticsScreenState
    extends ConsumerState<V2ZonesDiagnosticsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  bool _isLoading = false;
  bool _isSaving = false;

  // Eingabewerte für die Zonenberechnung
  int? _restingHrBpm;
  int? _profileMaxHrBpm;
  int? _measured10sMaxHrBpm;
  MaxHrSource _maxHrSource = MaxHrSource.profile;
  int? _lthrBpm;
  DateTime? _lthrMeasuredAt;
  int? _runThresholdPaceSecPerKm;
  DateTime? _runThresholdMeasuredAt;
  int? _ftpWatts;
  DateTime? _ftpMeasuredAt;
  Map<PrDistance, PersonalBestEntry> _personalBests = const {};

  // Aktiver Zonen-Zustand (berechnet oder manuell feinjustiert)
  late HeartRateZonesResult _hrResult;
  late RunPaceZonesResult _runResult;
  late PowerZonesResult _powerResult;
  late List<ThreeZoneBand> _threeZoneModel;
  bool _isManuallyAdjusted = false;
  DateTime? _manuallyAdjustedAt;
  String? _updatedByRole;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _recomputeZones(markManual: false);

    if (widget.initialUserDocOverride != null ||
        widget.initialDiagnosticsDocOverride != null) {
      _applyLoadedDocs(
        userDoc: widget.initialUserDocOverride ?? const {},
        diagDoc: widget.initialDiagnosticsDocOverride,
      );
    } else {
      _loadFromFirestore();
    }
  }

  @override
  void dispose() {
    // Konsequente Freigabe des TabControllers (AGENTS.md 8.3)
    _tabController.dispose();
    super.dispose();
  }

  /// Ermittelt die Ziel-Athleten-ID (entweder explizit übergeben oder eingeloggter Nutzer).
  String? _resolveTargetUid() {
    if (widget.athleteId != null && widget.athleteId!.trim().isNotEmpty) {
      return widget.athleteId!.trim();
    }
    try {
      if (Firebase.apps.isNotEmpty) {
        return FirebaseAuth.instance.currentUser?.uid;
      }
    } catch (e) {
      debugPrint('[V2ZonesDiagnostics] Auth-UID nicht verfügbar: $e');
    }
    return null;
  }

  /// Ermittelt, ob aktuell ein Coach das Profil eines anderen Athleten bearbeitet.
  bool _isCoachActor() {
    if (widget.actorRoleOverride != null) {
      return widget.actorRoleOverride!.toUpperCase() == 'TRAINER';
    }
    try {
      if (Firebase.apps.isNotEmpty) {
        final currentUid = FirebaseAuth.instance.currentUser?.uid;
        final targetUid = _resolveTargetUid();
        if (currentUid != null &&
            targetUid != null &&
            currentUid != targetUid) {
          return true;
        }
      }
    } catch (e) {
      debugPrint('[V2ZonesDiagnostics] Coach-Rollenprüfung fehlgeschlagen: $e');
    }
    return false;
  }

  /// Lädt Benutzerprofil (`users/{uid}`) und Zonen-Dokument (`users/{uid}/diagnostics/zones`).
  Future<void> _loadFromFirestore() async {
    final targetUid = _resolveTargetUid();
    if (targetUid == null) return;

    if (mounted) setState(() => _isLoading = true);
    try {
      final db = FirebaseFirestore.instance;
      final results = await Future.wait([
        db.collection('users').doc(targetUid).get(),
        db
            .collection('users')
            .doc(targetUid)
            .collection('diagnostics')
            .doc('zones')
            .get(),
      ]);

      if (!mounted) return;
      final userDoc = results[0].exists
          ? (results[0].data() ?? const {})
          : const <String, dynamic>{};
      final diagDoc = results[1].exists ? results[1].data() : null;
      _applyLoadedDocs(userDoc: userDoc, diagDoc: diagDoc);
    } catch (_) {
      // Offline/Test-Fallback ohne Absturz
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Übernimmt geladene Firestore-Dokumente in den lokalen Zustand und berechnet Zonen.
  void _applyLoadedDocs({
    required Map<String, dynamic> userDoc,
    Map<String, dynamic>? diagDoc,
  }) {
    final profileData = AdvancedProfileData.fromUserDoc(userDoc);
    final userThresholds =
        userDoc['thresholds'] as Map<String, dynamic>? ?? const {};
    final diagThresholds =
        diagDoc?['thresholds'] as Map<String, dynamic>? ?? const {};

    _restingHrBpm = (diagThresholds['restingHrBpm'] as num?)?.toInt() ??
        profileData.restingHrBpm;
    _profileMaxHrBpm =
        (diagThresholds['maxHrBpm'] as num?)?.toInt() ?? profileData.maxHrBpm;
    _measured10sMaxHrBpm =
        (diagThresholds['measured10sMaxHrBpm'] as num?)?.toInt() ??
            (userThresholds['measured10sMaxHrBpm'] as num?)?.toInt();
    _maxHrSource = profileData.maxHrSource;
    _lthrBpm =
        (diagThresholds['lthrBpm'] as num?)?.toInt() ?? profileData.lthrBpm;
    _lthrMeasuredAt = _parseDate(diagThresholds['lthrMeasuredAt']) ??
        profileData.lthrMeasuredAt;
    _runThresholdPaceSecPerKm =
        (diagThresholds['runThresholdPaceSecPerKm'] as num?)?.toInt() ??
            profileData.runThresholdPaceSecPerKm;
    _runThresholdMeasuredAt =
        _parseDate(diagThresholds['runThresholdMeasuredAt']) ??
            profileData.runThresholdMeasuredAt;
    _ftpWatts =
        (diagThresholds['ftpWatts'] as num?)?.toInt() ?? profileData.ftpWatts;
    _ftpMeasuredAt = _parseDate(diagThresholds['ftpMeasuredAt']) ??
        profileData.ftpMeasuredAt;
    _personalBests = profileData.personalBests;

    // Zonen zunächst frisch berechnen
    _recomputeZones(markManual: false);

    // Falls manuell angepasste Zonen im Diagnostik-Dokument gespeichert sind, übernehmen
    if (diagDoc != null) {
      _isManuallyAdjusted = diagDoc['isManuallyAdjusted'] == true;
      _manuallyAdjustedAt = _parseDate(diagDoc['manuallyAdjustedAt']);
      _updatedByRole = diagDoc['updatedByRole'] as String?;

      final savedHr = _parseZoneList(diagDoc['hrZones']);
      if (savedHr.length == 5) {
        _hrResult = HeartRateZonesResult(
          anchorSource: _hrResult.anchorSource,
          anchorValueBpm: _hrResult.anchorValueBpm,
          lthrMeasuredAt: _hrResult.lthrMeasuredAt,
          plausibility: _hrResult.plausibility,
          zones: savedHr,
        );
      }
      final savedRun = _parseZoneList(diagDoc['runPaceZones']);
      if (savedRun.length == 5) {
        _runResult = RunPaceZonesResult(
          source: _runResult.source,
          vdot: _runResult.vdot,
          bestDistanceKey: _runResult.bestDistanceKey,
          bestAchievedAt: _runResult.bestAchievedAt,
          bestAgeDays: _runResult.bestAgeDays,
          isBestOutdated: _runResult.isBestOutdated,
          thresholdPaceSecPerKm: _runResult.thresholdPaceSecPerKm,
          zones: savedRun,
        );
      }
      final savedPower = _parseZoneList(diagDoc['powerZones']);
      if (savedPower.length == 7) {
        _powerResult = PowerZonesResult(
          available: true,
          ftpWatts: _powerResult.ftpWatts,
          ftpMeasuredAt: _powerResult.ftpMeasuredAt,
          zones: savedPower,
        );
      }
      _threeZoneModel = OrbitZoneCalculator.deriveThreeZoneModel(
        hrZones: _hrResult.zones,
        runPaceZones: _runResult.zones,
        powerZones: _powerResult.zones,
      );
    }

    if (mounted) setState(() {});
  }

  /// Berechnet alle 4 Zonen-Systeme deterministisch aus den aktuellen Schwellenwerten neu.
  void _recomputeZones({required bool markManual}) {
    _hrResult = OrbitZoneCalculator.calculateHeartRateZones(
      lthrBpm: _lthrBpm,
      lthrMeasuredAt: _lthrMeasuredAt,
      profileMaxHrBpm: _profileMaxHrBpm,
      measured10sMaxHrBpm: _measured10sMaxHrBpm,
      maxHrSource: _maxHrSource,
    );
    _runResult = OrbitZoneCalculator.calculateRunPaceZones(
      personalBests: _personalBests,
      thresholdPaceSecPerKm: _runThresholdPaceSecPerKm,
      referenceDate: widget.referenceDateOverride,
    );
    _powerResult = OrbitZoneCalculator.calculatePowerZonesCoggan(
      ftpWatts: _ftpWatts,
      ftpMeasuredAt: _ftpMeasuredAt,
    );
    _threeZoneModel = OrbitZoneCalculator.deriveThreeZoneModel(
      hrZones: _hrResult.zones,
      runPaceZones: _runResult.zones,
      powerZones: _powerResult.zones,
    );
    if (!markManual) {
      _isManuallyAdjusted = false;
      _manuallyAdjustedAt = null;
    }
  }

  /// Öffnet den Dialog zum Bearbeiten der Schwellenwerte und sofortigen Neuberechnen.
  Future<void> _openRecalculateDialog(bool isEn) async {
    final result = await showDialog<_ThresholdInputsResult>(
      context: context,
      builder: (_) => _ThresholdsRecalculateDialog(
        isEn: isEn,
        lthrBpm: _lthrBpm,
        profileMaxHrBpm: _profileMaxHrBpm,
        measured10sMaxHrBpm: _measured10sMaxHrBpm,
        runThresholdPaceSecPerKm: _runThresholdPaceSecPerKm,
        ftpWatts: _ftpWatts,
      ),
    );
    if (result == null || !mounted) return;
    final now = DateTime.now();
    setState(() {
      if (result.lthrBpm != _lthrBpm) _lthrMeasuredAt = now;
      if (result.runThresholdPaceSecPerKm != _runThresholdPaceSecPerKm) {
        _runThresholdMeasuredAt = now;
      }
      if (result.ftpWatts != _ftpWatts) _ftpMeasuredAt = now;

      _lthrBpm = result.lthrBpm;
      _profileMaxHrBpm = result.profileMaxHrBpm;
      _measured10sMaxHrBpm = result.measured10sMaxHrBpm;
      _runThresholdPaceSecPerKm = result.runThresholdPaceSecPerKm;
      _ftpWatts = result.ftpWatts;
      _recomputeZones(markManual: false);
    });
  }

  /// Öffnet den Dialog zur manuellen Feinjustierung einer einzelnen Zone.
  Future<void> _editZoneBand({
    required String category,
    required int index,
    required CalculatedZoneBand band,
    required bool isEn,
  }) async {
    final updated = await showDialog<CalculatedZoneBand>(
      context: context,
      builder: (_) => _ManualZoneEditDialog(band: band, isEn: isEn),
    );
    if (updated == null || !mounted) return;

    setState(() {
      if (category == 'HR') {
        final list = List<CalculatedZoneBand>.from(_hrResult.zones);
        list[index] = updated;
        _hrResult = HeartRateZonesResult(
          anchorSource: _hrResult.anchorSource,
          anchorValueBpm: _hrResult.anchorValueBpm,
          lthrMeasuredAt: _hrResult.lthrMeasuredAt,
          plausibility: _hrResult.plausibility,
          zones: list,
        );
      } else if (category == 'RUN') {
        final list = List<CalculatedZoneBand>.from(_runResult.zones);
        list[index] = updated;
        _runResult = RunPaceZonesResult(
          source: _runResult.source,
          vdot: _runResult.vdot,
          bestDistanceKey: _runResult.bestDistanceKey,
          bestAchievedAt: _runResult.bestAchievedAt,
          bestAgeDays: _runResult.bestAgeDays,
          isBestOutdated: _runResult.isBestOutdated,
          thresholdPaceSecPerKm: _runResult.thresholdPaceSecPerKm,
          zones: list,
        );
      } else if (category == 'POWER') {
        final list = List<CalculatedZoneBand>.from(_powerResult.zones);
        list[index] = updated;
        _powerResult = PowerZonesResult(
          available: _powerResult.available,
          ftpWatts: _powerResult.ftpWatts,
          ftpMeasuredAt: _powerResult.ftpMeasuredAt,
          zones: list,
        );
      }

      // 3-Zonen-Modell sofort aus den angepassten Zonen neu ableiten
      _threeZoneModel = OrbitZoneCalculator.deriveThreeZoneModel(
        hrZones: _hrResult.zones,
        runPaceZones: _runResult.zones,
        powerZones: _powerResult.zones,
      );
      _isManuallyAdjusted = true;
      _manuallyAdjustedAt = widget.referenceDateOverride ?? DateTime.now();
      _updatedByRole = _isCoachActor() ? 'TRAINER' : 'ATHLETE';
    });
  }

  /// Speichert Schwellenwerte & Zonen in `users/{uid}/diagnostics/zones`
  /// (und synchronisiert im Athleten-Modus abwärtskompatibel `users/{uid}.thresholds`).
  Future<void> _saveZones(bool isEn) async {
    final targetUid = _resolveTargetUid();
    String? actorUid;
    try {
      if (Firebase.apps.isNotEmpty) {
        actorUid = FirebaseAuth.instance.currentUser?.uid;
      }
    } catch (e) {
      debugPrint('[V2ZonesDiagnostics] Bearbeiter-UID nicht verfügbar: $e');
    }

    if (targetUid == null && widget.onSaveOverride == null) return;
    final effectiveActorUid = actorUid ?? targetUid ?? 'test_actor';
    final actorRole = _isCoachActor() ? 'TRAINER' : 'ATHLETE';

    setState(() => _isSaving = true);
    try {
      final now = widget.referenceDateOverride ?? DateTime.now();
      final thresholdsMap = <String, dynamic>{
        'restingHrBpm': _restingHrBpm,
        'maxHrBpm': _profileMaxHrBpm,
        'measured10sMaxHrBpm': _measured10sMaxHrBpm,
        'maxHrSource': _maxHrSource.firestoreValue,
        'lthrBpm': _lthrBpm,
        'lthrMeasuredAt': _formatIsoDate(_lthrMeasuredAt),
        'runThresholdPaceSecPerKm': _runThresholdPaceSecPerKm,
        'runThresholdMeasuredAt': _formatIsoDate(_runThresholdMeasuredAt),
        'ftpWatts': _ftpWatts,
        'ftpMeasuredAt': _formatIsoDate(_ftpMeasuredAt),
      };

      final diagnosticsPayload = <String, dynamic>{
        'updatedByUid': effectiveActorUid,
        'updatedByRole': actorRole,
        'isManuallyAdjusted': _isManuallyAdjusted,
        'manuallyAdjustedAt': _isManuallyAdjusted
            ? _formatIsoDate(_manuallyAdjustedAt ?? now)
            : null,
        'hrAnchorSource': _hrResult.anchorSource.firestoreValue,
        'runPaceSource': _runResult.source.firestoreValue,
        'thresholds': thresholdsMap,
        'hrZones': _hrResult.zones.map((z) => z.toMap()).toList(),
        'runPaceZones': _runResult.zones.map((z) => z.toMap()).toList(),
        'powerZones': _powerResult.zones.map((z) => z.toMap()).toList(),
        'threeZoneModel': _threeZoneModel.map((z) => z.toMap()).toList(),
        'updatedAt': _formatIsoDate(now),
      };

      if (widget.onSaveOverride != null) {
        await widget.onSaveOverride!(diagnosticsPayload);
      } else {
        final db = FirebaseFirestore.instance;
        await db
            .collection('users')
            .doc(targetUid)
            .collection('diagnostics')
            .doc('zones')
            .set(diagnosticsPayload, SetOptions(merge: true));

        // Wenn der Athlet selbst speichert, Schwellenwerte auch abwärtskompatibel im User-Doc spiegeln
        if (!_isCoachActor() && targetUid == actorUid) {
          await db.collection('users').doc(targetUid).set(
            {'thresholds': thresholdsMap},
            SetOptions(merge: true),
          );
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Diagnostics & zones saved!'
                  : 'Leistungsdiagnostik & Zonen gespeichert!',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn ? 'Save failed: $e' : 'Fehler beim Speichern: $e',
            ),
            backgroundColor: AppColors.statusError(isDark: isDark),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Granulare Riverpod-Selektoren gemäß Effizienz-Gebot (AGENTS.md Regel 10)
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final countryCode = ref.watch(
      settingsControllerProvider.select((s) => s.countryCode),
    );

    final isEn = lang == 'en';
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // Strikt nach COLOR_SYSTEM_V1.md: Light = Navy #001F47, Dark = Volt #CDFB17
    final accentColor = AppColors.primaryAccent(isDark: isDark);
    final onAccentColor = isDark ? AppColors.navy : AppColors.white;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    final screenTitle =
        widget.athleteName != null && widget.athleteName!.trim().isNotEmpty
            ? (isEn
                ? '${widget.athleteName} • Zones & Diagnostics'
                : '${widget.athleteName} • Leistungsdiagnostik & Zonen')
            : (isEn ? 'Diagnostics & Zones' : 'Leistungsdiagnostik & Zonen');

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(screenTitle),
        actions: [
          IconButton(
            key: const Key('v2_zones_recalculate_button'),
            tooltip: isEn
                ? 'Edit thresholds & recalculate'
                : 'Schwellenwerte & neu berechnen',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => _openRecalculateDialog(isEn),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: accentColor,
          unselectedLabelColor: secondaryText,
          indicatorColor: accentColor,
          isScrollable: true,
          tabs: [
            Tab(
              key: const Key('v2_zones_tab_hr'),
              text: isEn ? 'Heart Rate' : 'Puls',
            ),
            Tab(
              key: const Key('v2_zones_tab_run'),
              text: isEn ? 'Run Pace' : 'Tempo (Lauf)',
            ),
            Tab(
              key: const Key('v2_zones_tab_power'),
              text: isEn ? 'Power (FTP)' : 'Watt (Rad)',
            ),
            const Tab(
              key: Key('v2_zones_tab_3zone'),
              text: 'LIT / MIT / HIT',
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: _isLoading
            ? Center(child: CircularProgressIndicator(color: accentColor))
            : Column(
                children: [
                  // Status-Leiste für manuelle Anpassung & Coach-Kontext
                  if (_isManuallyAdjusted)
                    Container(
                      key: const Key('v2_zones_manual_badge'),
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      color: AppColors.statusWarning(isDark: isDark)
                          .withValues(alpha: 0.14),
                      child: Row(
                        children: [
                          Icon(
                            Icons.edit_note_rounded,
                            size: 18,
                            color: AppColors.statusWarning(isDark: isDark),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _buildManualAdjustmentBanner(
                                isEn: isEn,
                                countryCode: countryCode,
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: primaryText,
                              ),
                            ),
                          ),
                          TextButton(
                            key: const Key('v2_zones_reset_auto_button'),
                            onPressed: () => setState(
                              () => _recomputeZones(markManual: false),
                            ),
                            child: Text(
                              isEn ? 'Recalculate' : 'Neu berechnen',
                              style: TextStyle(
                                fontSize: 12,
                                color: accentColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildHrTab(
                          isEn: isEn,
                          isDark: isDark,
                          countryCode: countryCode,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          primaryText: primaryText,
                          secondaryText: secondaryText,
                          accentColor: accentColor,
                        ),
                        _buildRunPaceTab(
                          isEn: isEn,
                          isDark: isDark,
                          countryCode: countryCode,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          primaryText: primaryText,
                          secondaryText: secondaryText,
                          accentColor: accentColor,
                        ),
                        _buildPowerTab(
                          isEn: isEn,
                          isDark: isDark,
                          countryCode: countryCode,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          primaryText: primaryText,
                          secondaryText: secondaryText,
                          accentColor: accentColor,
                        ),
                        _buildThreeZoneTab(
                          isEn: isEn,
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          primaryText: primaryText,
                          secondaryText: secondaryText,
                        ),
                      ],
                    ),
                  ),
                  // Untere Aktionsleiste: Neu berechnen + Speichern
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    decoration: BoxDecoration(
                      color: cardBg,
                      border: Border(top: BorderSide(color: borderColor)),
                    ),
                    child: LayoutBuilder(
                      builder: (context, btnConstraints) {
                        final isDesktopBar = btnConstraints.maxWidth >= 640;
                        final recalcBtn = OutlinedButton.icon(
                          key: const Key('v2_zones_bottom_recalc_btn'),
                          onPressed: () => _openRecalculateDialog(isEn),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: Text(
                            isEn ? 'Thresholds' : 'Schwellenwerte',
                          ),
                        );
                        final saveBtn = ElevatedButton.icon(
                          key: const Key('v2_zones_save_button'),
                          onPressed: _isSaving ? null : () => _saveZones(isEn),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accentColor,
                            foregroundColor: onAccentColor,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 14,
                            ),
                          ),
                          icon: _isSaving
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: onAccentColor,
                                  ),
                                )
                              : const Icon(Icons.save_outlined, size: 18),
                          label: Text(
                            isEn ? 'Save Zones' : 'Zonen speichern',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        );

                        // Auf Desktop rechtsbündig mit vernünftiger Breite statt 50/50-Monitor-Streckung
                        if (isDesktopBar) {
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              recalcBtn,
                              const SizedBox(width: 12),
                              saveBtn,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: recalcBtn),
                            const SizedBox(width: 12),
                            Expanded(child: saveBtn),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  /// Erstellt den lokalisierten Banner-Text für manuell angepasste Zonen.
  String _buildManualAdjustmentBanner({
    required bool isEn,
    required String countryCode,
  }) {
    final dateStr = _manuallyAdjustedAt != null
        ? CountryDateTimeFormatter.formatDate(
            _manuallyAdjustedAt!,
            countryCode: countryCode,
          )
        : '';
    final roleSuffix =
        _updatedByRole == 'TRAINER' ? (isEn ? ' (Coach)' : ' (Coach)') : '';
    if (isEn) {
      return dateStr.isNotEmpty
          ? 'Manually adjusted • $dateStr$roleSuffix'
          : 'Manually adjusted$roleSuffix';
    }
    return dateStr.isNotEmpty
        ? 'Manuell angepasst • $dateStr$roleSuffix'
        : 'Manuell angepasst$roleSuffix';
  }

  /// Baut Tab 1: Herzfrequenzzonen (Z1–Z5) inkl. Quellen-Badge und 10s-Max-Plausibilität.
  Widget _buildHrTab({
    required bool isEn,
    required bool isDark,
    required String countryCode,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accentColor,
  }) {
    final plausibility = _hrResult.plausibility;
    final anchorDate = _hrResult.lthrMeasuredAt != null
        ? CountryDateTimeFormatter.formatDate(
            _hrResult.lthrMeasuredAt!,
            countryCode: countryCode,
          )
        : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Quellen- & Anker-Karte
        _DiagnosticsHeaderCard(
          key: const Key('v2_hr_anchor_card'),
          title: isEn ? 'Heart Rate Anchor' : 'Herzfrequenz-Anker',
          termKey: OrbitTermKey.lthr,
          badgeLabel: _hrResult.anchorSource.label(isEn: isEn),
          badgeColor:
              _hrResult.anchorSource == HrZoneAnchorSource.measuredThreshold
                  ? AppColors.statusSuccess(isDark: isDark)
                  : AppColors.statusWarning(isDark: isDark),
          subtitle: _hrResult.anchorValueBpm != null
              ? (isEn
                  ? 'Basis: ${_hrResult.anchorValueBpm} bpm${anchorDate != null ? ' • Test date: $anchorDate' : ''}'
                  : 'Basis: ${_hrResult.anchorValueBpm} bpm${anchorDate != null ? ' • Messdatum: $anchorDate' : ''}')
              : (isEn
                  ? 'No LTHR or max HR entered yet (no blind 220 − age estimate).'
                  : 'Noch kein Schwellen- oder Maximalpuls hinterlegt (kein blindes 220 − Alter).'),
          cardBg: cardBg,
          borderColor: borderColor,
          primaryText: primaryText,
          secondaryText: secondaryText,
        ),
        const SizedBox(height: 12),

        // Plausibilitätsabgleich Profil-HFmax vs. gemessenes 10s-Maximum
        if (plausibility.status !=
            MaxHrPlausibilityStatus.insufficientData) ...[
          _PlausibilityCard(
            key: const Key('v2_hr_plausibility_card'),
            report: plausibility,
            isEn: isEn,
            isDark: isDark,
            cardBg: cardBg,
            borderColor: borderColor,
            primaryText: primaryText,
            secondaryText: secondaryText,
          ),
          const SizedBox(height: 12),
        ],

        // Zonenliste Z1–Z5
        if (_hrResult.zones.isEmpty)
          _EmptyZonesCard(
            message: isEn
                ? 'Enter LTHR or max HR to calculate heart rate zones.'
                : 'Hinterlege Schwellenpuls (LTHR) oder Maximalpuls, um Herzfrequenzzonen zu berechnen.',
            cardBg: cardBg,
            borderColor: borderColor,
            secondaryText: secondaryText,
          )
        else
          ..._hrResult.zones.asMap().entries.map(
                (entry) => _ZoneBandTile(
                  key: Key('v2_hr_zone_${entry.value.code}'),
                  band: entry.value,
                  zoneColor: AppColors.zoneColor(
                    entry.value.zone,
                    isDark: isDark,
                  ),
                  valueText: _formatZoneRange(entry.value),
                  isEn: isEn,
                  cardBg: cardBg,
                  borderColor: borderColor,
                  primaryText: primaryText,
                  secondaryText: secondaryText,
                  accentColor: accentColor,
                  onEdit: () => _editZoneBand(
                    category: 'HR',
                    index: entry.key,
                    band: entry.value,
                    isEn: isEn,
                  ),
                ),
              ),
      ],
    );
  }

  /// Baut Tab 2: Lauf-Tempozonen (VDOT / Schwelle inkl. 18-Monate-Warnung).
  Widget _buildRunPaceTab({
    required bool isEn,
    required bool isDark,
    required String countryCode,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accentColor,
  }) {
    final prDate = _runResult.bestAchievedAt != null
        ? CountryDateTimeFormatter.formatDate(
            _runResult.bestAchievedAt!,
            countryCode: countryCode,
          )
        : null;

    final subtitleParts = <String>[];
    if (_runResult.vdot != null) {
      subtitleParts.add('VDOT ${_runResult.vdot!.toStringAsFixed(1)}');
    }
    if (_runResult.bestDistanceKey != null) {
      final prLabel =
          PrDistance.fromKey(_runResult.bestDistanceKey!)?.label(isEn: isEn) ??
              _runResult.bestDistanceKey!;
      subtitleParts.add('PR $prLabel');
    }
    if (prDate != null) {
      subtitleParts.add(prDate);
    }
    if (_runResult.thresholdPaceSecPerKm != null && _runResult.vdot == null) {
      final p = AdvancedProfileValidator.formatPace(
        _runResult.thresholdPaceSecPerKm,
      );
      subtitleParts.add(isEn ? 'Threshold: $p /km' : 'Schwelle: $p /km');
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _DiagnosticsHeaderCard(
          key: const Key('v2_run_source_card'),
          title: isEn ? 'Running Pace Basis' : 'Lauf-Tempo-Grundlage',
          termKey: OrbitTermKey.vdot,
          badgeLabel: _runResult.source.label(isEn: isEn),
          badgeColor: _runResult.isBestOutdated
              ? AppColors.statusWarning(isDark: isDark)
              : AppColors.statusSuccess(isDark: isDark),
          subtitle: subtitleParts.isNotEmpty
              ? subtitleParts.join(' • ')
              : (isEn
                  ? 'Add a recent PR (≤ 18 months) or run threshold pace.'
                  : 'Hinterlege eine aktuelle Bestleistung (≤ 18 Monate) oder dein Lauf-Schwellentempo.'),
          cardBg: cardBg,
          borderColor: borderColor,
          primaryText: primaryText,
          secondaryText: secondaryText,
        ),
        if (_runResult.isBestOutdated) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('v2_run_vdot_outdated_warning'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.statusWarning(isDark: isDark)
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.statusWarning(isDark: isDark),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: AppColors.statusWarning(isDark: isDark),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isEn
                        ? 'Personal best is older than 18 months. Update your race PR or rely on your current threshold pace.'
                        : 'Hinweis: Die Bestleistung ist älter als 18 Monate. Bitte aktualisiere deine Bestzeit oder nutze dein aktuelles Schwellentempo.',
                    style: TextStyle(fontSize: 12, color: primaryText),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (_runResult.zones.isEmpty)
          _EmptyZonesCard(
            message: isEn
                ? 'No running pace zones available yet.'
                : 'Noch keine Lauf-Tempozonen berechnet.',
            cardBg: cardBg,
            borderColor: borderColor,
            secondaryText: secondaryText,
          )
        else
          ..._runResult.zones.asMap().entries.map(
                (entry) => _ZoneBandTile(
                  key: Key('v2_run_zone_${entry.value.code}'),
                  band: entry.value,
                  zoneColor: AppColors.zoneColor(
                    entry.value.zone,
                    isDark: isDark,
                  ),
                  valueText: _formatZoneRange(entry.value),
                  isEn: isEn,
                  cardBg: cardBg,
                  borderColor: borderColor,
                  primaryText: primaryText,
                  secondaryText: secondaryText,
                  accentColor: accentColor,
                  onEdit: () => _editZoneBand(
                    category: 'RUN',
                    index: entry.key,
                    band: entry.value,
                    isEn: isEn,
                  ),
                ),
              ),
      ],
    );
  }

  /// Baut Tab 3: Rad-Leistungszonen (Coggan Z1–Z7) aus FTP inkl. Messdatum.
  Widget _buildPowerTab({
    required bool isEn,
    required bool isDark,
    required String countryCode,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accentColor,
  }) {
    final ftpDate = _powerResult.ftpMeasuredAt != null
        ? CountryDateTimeFormatter.formatDate(
            _powerResult.ftpMeasuredAt!,
            countryCode: countryCode,
          )
        : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _DiagnosticsHeaderCard(
          key: const Key('v2_power_ftp_card'),
          title: isEn
              ? 'Cycling Power (Coggan Z1–Z7)'
              : 'Rad-Leistung (Coggan Z1–Z7)',
          termKey: OrbitTermKey.ftp,
          badgeLabel: _powerResult.available
              ? 'FTP ${_powerResult.ftpWatts} W'
              : (isEn ? 'No FTP set' : 'Keine FTP hinterlegt'),
          badgeColor: _powerResult.available
              ? AppColors.statusSuccess(isDark: isDark)
              : AppColors.statusWarning(isDark: isDark),
          subtitle: _powerResult.available
              ? (ftpDate != null
                  ? (isEn ? 'Test date: $ftpDate' : 'Messdatum: $ftpDate')
                  : (isEn
                      ? '7-zone model based on FTP.'
                      : '7-Zonen-Modell auf Basis deiner FTP.'))
              : (isEn
                  ? 'Enter your cycling FTP in watts to calculate Z1–Z7.'
                  : 'Hinterlege deine Rad-FTP in Watt, um die Zonen Z1–Z7 zu berechnen.'),
          cardBg: cardBg,
          borderColor: borderColor,
          primaryText: primaryText,
          secondaryText: secondaryText,
        ),
        const SizedBox(height: 12),
        if (_powerResult.zones.isEmpty)
          _EmptyZonesCard(
            message: isEn
                ? 'No cycling power zones available yet.'
                : 'Noch keine Rad-Leistungszonen berechnet.',
            cardBg: cardBg,
            borderColor: borderColor,
            secondaryText: secondaryText,
          )
        else
          ..._powerResult.zones.asMap().entries.map(
                (entry) => _ZoneBandTile(
                  key: Key('v2_power_zone_${entry.value.code}'),
                  band: entry.value,
                  zoneColor: AppColors.zoneColor(
                    entry.value.zone,
                    isDark: isDark,
                  ),
                  valueText: _formatZoneRange(entry.value),
                  isEn: isEn,
                  cardBg: cardBg,
                  borderColor: borderColor,
                  primaryText: primaryText,
                  secondaryText: secondaryText,
                  accentColor: accentColor,
                  onEdit: () => _editZoneBand(
                    category: 'POWER',
                    index: entry.key,
                    band: entry.value,
                    isEn: isEn,
                  ),
                ),
              ),
      ],
    );
  }

  /// Baut Tab 4: 3-Zonen-Modell (LIT / MIT / HIT).
  Widget _buildThreeZoneTab({
    required bool isEn,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
  }) {
    Color colorForCode(String code) {
      switch (code) {
        case 'LIT':
          return AppColors.zoneColor(2, isDark: isDark);
        case 'MIT':
          return AppColors.zoneColor(4, isDark: isDark);
        case 'HIT':
        default:
          return AppColors.zoneColor(5, isDark: isDark);
      }
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _DiagnosticsHeaderCard(
          title: isEn
              ? '3-Zone Polarized Model (LIT / MIT / HIT)'
              : '3-Zonen-Modell (LIT / MIT / HIT)',
          termKey: OrbitTermKey.litMitHit,
          badgeLabel: isEn ? 'Auto-derived' : 'Automatisch abgeleitet',
          badgeColor: isDark
              ? AppColors.v2IntensityZoneDark
              : AppColors.v2IntensityZoneLight,
          subtitle: isEn
              ? 'Derived directly from your heart rate, running pace, and cycling power thresholds.'
              : 'Automatisch aus deinen Herzfrequenz-, Lauf- und Leistungszonen abgeleitet.',
          cardBg: cardBg,
          borderColor: borderColor,
          primaryText: primaryText,
          secondaryText: secondaryText,
        ),
        const SizedBox(height: 12),
        ..._threeZoneModel.map((band) {
          final bandColor = colorForCode(band.code);
          final hrText = band.hrRangeBpm != null
              ? (band.hrRangeBpm!.max != null
                  ? '${band.hrRangeBpm!.min}–${band.hrRangeBpm!.max} bpm'
                  : '≥ ${band.hrRangeBpm!.min} bpm')
              : '—';
          final powerText = band.powerRangeW != null
              ? (band.powerRangeW!.max != null
                  ? '${band.powerRangeW!.min}–${band.powerRangeW!.max} W'
                  : '≥ ${band.powerRangeW!.min} W')
              : '—';
          final paceText = band.runPaceRangeSecPerKm != null
              ? '${AdvancedProfileValidator.formatPace(band.runPaceRangeSecPerKm!.fastSec)}–${AdvancedProfileValidator.formatPace(band.runPaceRangeSecPerKm!.slowSec)} /km'
              : '—';

          return Container(
            key: Key('v2_3zone_${band.code}'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: bandColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        band.code,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: bandColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        band.label(isEn: isEn),
                        style: AppTypography.body.copyWith(
                          fontWeight: FontWeight.w700,
                          color: primaryText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    Text(
                      '${isEn ? 'HR' : 'Puls'}: $hrText',
                      style: TextStyle(fontSize: 13, color: secondaryText),
                    ),
                    Text(
                      '${isEn ? 'Run' : 'Lauf'}: $paceText',
                      style: TextStyle(fontSize: 13, color: secondaryText),
                    ),
                    Text(
                      '${isEn ? 'Bike' : 'Rad'}: $powerText',
                      style: TextStyle(fontSize: 13, color: secondaryText),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  /// Formatiert den Wertebereich eines [CalculatedZoneBand] lesbar für die UI.
  String _formatZoneRange(CalculatedZoneBand band) {
    if (band.unit == 'secPerKm') {
      final fast = AdvancedProfileValidator.formatPace(band.minValue);
      final slow = AdvancedProfileValidator.formatPace(band.maxValue);
      return '$fast – $slow /km';
    }
    if (band.maxValue == null) {
      return '≥ ${band.minValue} ${band.unit}';
    }
    if (band.minValue == 0) {
      return '< ${band.maxValue! + 1} ${band.unit}';
    }
    return '${band.minValue}–${band.maxValue} ${band.unit}';
  }

  /// Parst ein optionales Datum aus String oder Firestore-Timestamp.
  DateTime? _parseDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim());
    }
    return null;
  }

  /// Parst eine Liste gespeicherter Zonenbänder aus Firestore.
  List<CalculatedZoneBand> _parseZoneList(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => CalculatedZoneBand.fromMap(Map<String, dynamic>.from(m)))
        .toList();
  }

  /// Formatiert ein [DateTime] als ISO-8601-Datum (`YYYY-MM-DD`).
  String? _formatIsoDate(DateTime? d) {
    if (d == null) return null;
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }
}

/// Kopf-Karte je Zonen-Tab mit Titel, optionalem Fachbegriff-Info-Icon, Quellen-Badge und Untertitel.
class _DiagnosticsHeaderCard extends StatelessWidget {
  final String title;
  final OrbitTermKey? termKey;
  final String badgeLabel;
  final Color badgeColor;
  final String subtitle;
  final Color cardBg;
  final Color borderColor;
  final Color primaryText;
  final Color secondaryText;

  const _DiagnosticsHeaderCard({
    super.key,
    required this.title,
    this.termKey,
    required this.badgeLabel,
    required this.badgeColor,
    required this.subtitle,
    required this.cardBg,
    required this.borderColor,
    required this.primaryText,
    required this.secondaryText,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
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
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: AppTypography.title.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: primaryText,
                        ),
                      ),
                    ),
                    if (termKey != null) ...[
                      const SizedBox(width: 6),
                      TermInfoIcon(term: termKey!, size: 16),
                    ],
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badgeLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: AppTypography.bodySmall.copyWith(color: secondaryText),
          ),
        ],
      ),
    );
  }
}

/// Karte für den Plausibilitätsabgleich zwischen Profil-HFmax und 10s-Maximum.
class _PlausibilityCard extends StatelessWidget {
  final MaxHrPlausibilityReport report;
  final bool isEn;
  final bool isDark;
  final Color cardBg;
  final Color borderColor;
  final Color primaryText;
  final Color secondaryText;

  const _PlausibilityCard({
    super.key,
    required this.report,
    required this.isEn,
    required this.isDark,
    required this.cardBg,
    required this.borderColor,
    required this.primaryText,
    required this.secondaryText,
  });

  @override
  Widget build(BuildContext context) {
    final diffBpm = report.diffBpm ?? 0;
    final diffPct = report.diffPercent ?? 0.0;
    final sign = diffBpm > 0 ? '+' : '';
    final isWarn =
        report.status == MaxHrPlausibilityStatus.measuredHigherThanProfile ||
            report.status == MaxHrPlausibilityStatus.significantlyBelowProfile;
    final statusColor = isWarn
        ? AppColors.statusWarning(isDark: isDark)
        : AppColors.statusSuccess(isDark: isDark);

    final String detailText;
    switch (report.status) {
      case MaxHrPlausibilityStatus.measuredHigherThanProfile:
        detailText = isEn
            ? 'Measured 10s peak (${report.measured10sMaxHrBpm} bpm) exceeds profile HRmax (${report.profileMaxHrBpm} bpm) by $sign$diffBpm bpm ($sign$diffPct %). Consider updating your profile HRmax.'
            : 'Gemessenes 10s-Maximum (${report.measured10sMaxHrBpm} bpm) liegt $sign$diffBpm bpm ($sign$diffPct %) über Profil-HFmax (${report.profileMaxHrBpm} bpm). Profilwert prüfen.';
        break;
      case MaxHrPlausibilityStatus.significantlyBelowProfile:
        detailText = isEn
            ? 'Measured 10s peak (${report.measured10sMaxHrBpm} bpm) is $diffBpm bpm ($diffPct %) below profile HRmax (${report.profileMaxHrBpm} bpm).'
            : 'Gemessenes 10s-Maximum (${report.measured10sMaxHrBpm} bpm) liegt $diffBpm bpm ($diffPct %) unter Profil-HFmax (${report.profileMaxHrBpm} bpm).';
        break;
      case MaxHrPlausibilityStatus.plausible:
      case MaxHrPlausibilityStatus.insufficientData:
        detailText = isEn
            ? 'Profile HRmax (${report.profileMaxHrBpm} bpm) and 10s peak (${report.measured10sMaxHrBpm} bpm) are consistent ($sign$diffBpm bpm / $sign$diffPct %).'
            : 'Profil-HFmax (${report.profileMaxHrBpm} bpm) und 10s-Maximum (${report.measured10sMaxHrBpm} bpm) sind plausibel ($sign$diffBpm bpm / $sign$diffPct %).';
        break;
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isWarn ? statusColor : borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isWarn ? Icons.analytics_outlined : Icons.verified_outlined,
            size: 18,
            color: statusColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isEn
                      ? 'HRmax Plausibility (Profile vs. 10s Peak)'
                      : 'Plausibilitätsabgleich (Profil-HFmax vs. 10s-Max)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detailText,
                  style: TextStyle(fontSize: 12, color: secondaryText),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Einzelne Zonen-Zeile mit Zonenfarbe (`COLOR_SYSTEM_V1`), Wertebereich und Bearbeiten-Button.
class _ZoneBandTile extends StatelessWidget {
  final CalculatedZoneBand band;
  final Color zoneColor;
  final String valueText;
  final bool isEn;
  final Color cardBg;
  final Color borderColor;
  final Color primaryText;
  final Color secondaryText;
  final Color accentColor;
  final VoidCallback onEdit;

  const _ZoneBandTile({
    super.key,
    required this.band,
    required this.zoneColor,
    required this.valueText,
    required this.isEn,
    required this.cardBg,
    required this.borderColor,
    required this.primaryText,
    required this.secondaryText,
    required this.accentColor,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final pctText = band.maxPercent != null
        ? '${band.minPercent}–${band.maxPercent} %'
        : '≥ ${band.minPercent} %';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: zoneColor.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              band.code,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: zoneColor,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  band.label(isEn: isEn),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: primaryText,
                  ),
                ),
                Text(
                  pctText,
                  style: TextStyle(fontSize: 12, color: secondaryText),
                ),
              ],
            ),
          ),
          Text(
            valueText,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: primaryText,
            ),
          ),
          IconButton(
            key: Key('v2_edit_zone_${band.unit}_${band.code}'),
            tooltip: isEn ? 'Adjust manually' : 'Manuell anpassen',
            icon: Icon(Icons.edit_outlined, size: 18, color: accentColor),
            onPressed: onEdit,
          ),
        ],
      ),
    );
  }
}

/// Hinweis-Karte für noch fehlende Schwellenwerte.
class _EmptyZonesCard extends StatelessWidget {
  final String message;
  final Color cardBg;
  final Color borderColor;
  final Color secondaryText;

  const _EmptyZonesCard({
    required this.message,
    required this.cardBg,
    required this.borderColor,
    required this.secondaryText,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(color: secondaryText),
      ),
    );
  }
}

/// Ergebnis-Objekt für den Schwellenwert-Neuberechnungs-Dialog.
class _ThresholdInputsResult {
  final int? lthrBpm;
  final int? profileMaxHrBpm;
  final int? measured10sMaxHrBpm;
  final int? runThresholdPaceSecPerKm;
  final int? ftpWatts;

  const _ThresholdInputsResult({
    this.lthrBpm,
    this.profileMaxHrBpm,
    this.measured10sMaxHrBpm,
    this.runThresholdPaceSecPerKm,
    this.ftpWatts,
  });
}

/// Dialog zur Bearbeitung der Schwellenwerte mit konsequentem `dispose()`.
class _ThresholdsRecalculateDialog extends StatefulWidget {
  final bool isEn;
  final int? lthrBpm;
  final int? profileMaxHrBpm;
  final int? measured10sMaxHrBpm;
  final int? runThresholdPaceSecPerKm;
  final int? ftpWatts;

  const _ThresholdsRecalculateDialog({
    required this.isEn,
    this.lthrBpm,
    this.profileMaxHrBpm,
    this.measured10sMaxHrBpm,
    this.runThresholdPaceSecPerKm,
    this.ftpWatts,
  });

  @override
  State<_ThresholdsRecalculateDialog> createState() =>
      _ThresholdsRecalculateDialogState();
}

class _ThresholdsRecalculateDialogState
    extends State<_ThresholdsRecalculateDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _lthrCtrl;
  late final TextEditingController _maxHrCtrl;
  late final TextEditingController _max10sCtrl;
  late final TextEditingController _runPaceCtrl;
  late final TextEditingController _ftpCtrl;

  @override
  void initState() {
    super.initState();
    _lthrCtrl = TextEditingController(text: widget.lthrBpm?.toString() ?? '');
    _maxHrCtrl =
        TextEditingController(text: widget.profileMaxHrBpm?.toString() ?? '');
    _max10sCtrl = TextEditingController(
      text: widget.measured10sMaxHrBpm?.toString() ?? '',
    );
    _runPaceCtrl = TextEditingController(
      text: AdvancedProfileValidator.formatPace(
        widget.runThresholdPaceSecPerKm,
      ),
    );
    _ftpCtrl = TextEditingController(text: widget.ftpWatts?.toString() ?? '');
  }

  @override
  void dispose() {
    _lthrCtrl.dispose();
    _maxHrCtrl.dispose();
    _max10sCtrl.dispose();
    _runPaceCtrl.dispose();
    _ftpCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEn = widget.isEn;
    return AlertDialog(
      title: Text(
        isEn ? 'Thresholds & Recalculate' : 'Schwellenwerte & neu berechnen',
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('v2_recalc_lthr_field'),
                controller: _lthrCtrl,
                keyboardType: TextInputType.number,
                validator: (v) => AdvancedProfileValidator.validateLthr(
                  v,
                  maxHrRaw: _maxHrCtrl.text,
                  isEn: isEn,
                ),
                decoration: InputDecoration(
                  labelText: isEn ? 'LTHR (bpm)' : 'Schwellenpuls / LTHR (bpm)',
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('v2_recalc_max_hr_field'),
                controller: _maxHrCtrl,
                keyboardType: TextInputType.number,
                validator: (v) =>
                    AdvancedProfileValidator.validateMaxHr(v, isEn: isEn),
                decoration: InputDecoration(
                  labelText:
                      isEn ? 'Profile HRmax (bpm)' : 'Profil-HFmax (bpm)',
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('v2_recalc_10s_hr_field'),
                controller: _max10sCtrl,
                keyboardType: TextInputType.number,
                validator: (v) =>
                    AdvancedProfileValidator.validateMaxHr(v, isEn: isEn),
                decoration: InputDecoration(
                  labelText: isEn
                      ? 'Measured 10s Peak HR (bpm)'
                      : 'Gemessenes 10s-Maximum (bpm)',
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('v2_recalc_run_pace_field'),
                controller: _runPaceCtrl,
                keyboardType: TextInputType.datetime,
                validator: (v) =>
                    AdvancedProfileValidator.validateRunThresholdPace(
                  v,
                  isEn: isEn,
                ),
                decoration: InputDecoration(
                  labelText: isEn
                      ? 'Run Threshold Pace (mm:ss)'
                      : 'Lauf-Schwellentempo (mm:ss)',
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('v2_recalc_ftp_field'),
                controller: _ftpCtrl,
                keyboardType: TextInputType.number,
                validator: (v) =>
                    AdvancedProfileValidator.validateFtpWatts(v, isEn: isEn),
                decoration: InputDecoration(
                  labelText: isEn ? 'Cycling FTP (W)' : 'Rad-FTP (Watt)',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(isEn ? 'Cancel' : 'Abbrechen'),
        ),
        FilledButton(
          key: const Key('v2_recalc_apply_button'),
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            Navigator.of(context).pop(
              _ThresholdInputsResult(
                lthrBpm: int.tryParse(_lthrCtrl.text.trim()),
                profileMaxHrBpm: int.tryParse(_maxHrCtrl.text.trim()),
                measured10sMaxHrBpm: int.tryParse(_max10sCtrl.text.trim()),
                runThresholdPaceSecPerKm:
                    AdvancedProfileValidator.parsePaceToSeconds(
                  _runPaceCtrl.text,
                ),
                ftpWatts: int.tryParse(_ftpCtrl.text.trim()),
              ),
            );
          },
          child: Text(isEn ? 'Recalculate' : 'Neu berechnen'),
        ),
      ],
    );
  }
}

/// Dialog zur manuellen Feinjustierung einer einzelnen Zone mit konsequentem `dispose()`.
class _ManualZoneEditDialog extends StatefulWidget {
  final CalculatedZoneBand band;
  final bool isEn;

  const _ManualZoneEditDialog({
    required this.band,
    required this.isEn,
  });

  @override
  State<_ManualZoneEditDialog> createState() => _ManualZoneEditDialogState();
}

class _ManualZoneEditDialogState extends State<_ManualZoneEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _minCtrl;
  late final TextEditingController _maxCtrl;

  bool get _isPace => widget.band.unit == 'secPerKm';

  @override
  void initState() {
    super.initState();
    _minCtrl = TextEditingController(
      text: _isPace
          ? AdvancedProfileValidator.formatPace(widget.band.minValue)
          : widget.band.minValue.toString(),
    );
    _maxCtrl = TextEditingController(
      text: widget.band.maxValue == null
          ? ''
          : (_isPace
              ? AdvancedProfileValidator.formatPace(widget.band.maxValue)
              : widget.band.maxValue.toString()),
    );
  }

  @override
  void dispose() {
    _minCtrl.dispose();
    _maxCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEn = widget.isEn;
    return AlertDialog(
      title: Text(
        '${widget.band.code} · ${widget.band.label(isEn: isEn)}',
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              key: const Key('v2_manual_zone_min_field'),
              controller: _minCtrl,
              keyboardType:
                  _isPace ? TextInputType.datetime : TextInputType.number,
              decoration: InputDecoration(
                labelText: _isPace
                    ? (isEn
                        ? 'Faster Pace (mm:ss)'
                        : 'Schnelleres Ende (mm:ss)')
                    : (isEn
                        ? 'Lower Bound (${widget.band.unit})'
                        : 'Untergrenze (${widget.band.unit})'),
              ),
              validator: (v) {
                final parsed = _isPace
                    ? AdvancedProfileValidator.parsePaceToSeconds(v ?? '')
                    : int.tryParse((v ?? '').trim());
                if (parsed == null || parsed < 0) {
                  return isEn ? 'Enter valid value' : 'Gültigen Wert eingeben';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('v2_manual_zone_max_field'),
              controller: _maxCtrl,
              keyboardType:
                  _isPace ? TextInputType.datetime : TextInputType.number,
              decoration: InputDecoration(
                labelText: _isPace
                    ? (isEn
                        ? 'Slower Pace (mm:ss)'
                        : 'Langsameres Ende (mm:ss)')
                    : (isEn
                        ? 'Upper Bound (optional, ${widget.band.unit})'
                        : 'Obergrenze (optional, ${widget.band.unit})'),
              ),
              validator: (v) {
                final trimmed = (v ?? '').trim();
                if (trimmed.isEmpty) return null;
                final parsed = _isPace
                    ? AdvancedProfileValidator.parsePaceToSeconds(trimmed)
                    : int.tryParse(trimmed);
                if (parsed == null || parsed < 0) {
                  return isEn ? 'Enter valid value' : 'Gültigen Wert eingeben';
                }
                final minParsed = _isPace
                    ? AdvancedProfileValidator.parsePaceToSeconds(_minCtrl.text)
                    : int.tryParse(_minCtrl.text.trim());
                if (minParsed != null && parsed < minParsed) {
                  return isEn
                      ? 'Must be >= lower bound'
                      : 'Muss ≥ Untergrenze sein';
                }
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(isEn ? 'Cancel' : 'Abbrechen'),
        ),
        FilledButton(
          key: const Key('v2_manual_zone_apply_button'),
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            final minVal = _isPace
                ? AdvancedProfileValidator.parsePaceToSeconds(_minCtrl.text)!
                : int.parse(_minCtrl.text.trim());
            final maxTrim = _maxCtrl.text.trim();
            final int? maxVal = maxTrim.isEmpty
                ? null
                : (_isPace
                    ? AdvancedProfileValidator.parsePaceToSeconds(maxTrim)
                    : int.tryParse(maxTrim));
            Navigator.of(context).pop(
              widget.band.copyWith(
                minValue: minVal,
                maxValue: maxVal,
                clearMaxValue: maxVal == null,
              ),
            );
          },
          child: Text(isEn ? 'Apply' : 'Übernehmen'),
        ),
      ],
    );
  }
}
