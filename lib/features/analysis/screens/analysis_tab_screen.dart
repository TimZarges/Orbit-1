import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/release_config.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/metrics/term_resolver.dart';
import '../../../core/view_level/view_level_config.dart';
import '../../activities/screens/v2_bulk_import_and_garmin_history_screen.dart';
import '../../coach_link/models/coach_global_mode.dart';
import '../../diagnostics/screens/v2_zones_diagnostics_screen.dart';
import '../../settings/providers/settings_provider.dart';
import '../providers/analysis_providers.dart';
import '../widgets/analysis_timeframe_selector.dart';
import '../widgets/form_traffic_light_card.dart';
import '../widgets/weekly_load_card.dart';
import '../widgets/consistency_card.dart';
import '../widgets/sport_distribution_card.dart';
import '../widgets/zone_distribution_card.dart';
import '../widgets/weekly_load_trend_chart.dart';
import '../widgets/fitness_fatigue_trend_chart.dart';
import '../widgets/performance_profile_card.dart';
import '../widgets/personal_records_card.dart';
import '../widgets/threshold_progress_card.dart';
import '../../health/screens/health_cockpit_screen.dart';
import '../../home/models/race_goal.dart';
import '../../races/providers/races_provider.dart';

/// Haupt-Screen des Tabs „Analyse".
///
/// Bietet eine hierarchisch wachsende Ansicht je nach Erfahrungsstufe:
/// - Einfach: Form-Ampel, Wochenbelastung vs. Plan, Konsistenz
/// - Fortgeschritten: zusätzlich Sportverteilung, Zonenverteilung, 8-Wochen-Trend
/// - Experte: zusätzlich CTL/ATL/TSB-Linienverlauf und Schwellenwerte
class AnalysisTabScreen extends ConsumerWidget {
  final String? athleteId;
  final String? athleteName;

  const AnalysisTabScreen({
    super.key,
    this.athleteId,
    this.athleteName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Wenn athleteId übergeben wurde, setzen wir den Override
    if (athleteId != null &&
        athleteId != ref.watch(analysisAthleteIdOverrideProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(analysisAthleteIdOverrideProvider.notifier).state = athleteId;
      });
    }

    // Zentrale Sichtbarkeits- & Rollen-Konfiguration (schützt Trainer vor Athleten-Level-Beschneidung)
    final viewConfig = ref.watch(activeViewLevelConfigProvider);
    final experienceLevel = viewConfig.termLevel;
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isV2Enabled = ref.watch(
      releaseConfigProvider.select((cfg) => cfg.isV2Enabled),
    );

    // Coach-Basis-Modus: Keine überladenen Analyse-Charts — ruhige Übersicht mit 1-Klick-Umschaltung
    if (viewConfig.isCoachBasicDownloadMode) {
      return Scaffold(
        backgroundColor: AppColors.scaffoldBg(isDark: isDark),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Container(
                key: const Key('analysis_coach_basic_mode_card'),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.cardBg(isDark: isDark),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.cardBorderFor(isDark: isDark),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.primaryAccent(isDark: isDark)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.download_for_offline_outlined,
                            color: AppColors.primaryAccent(isDark: isDark),
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            isEn
                                ? 'Coach Basic Mode active'
                                : 'Coach-Basis-Modus aktiv',
                            style: AppTypography.title.copyWith(
                              color: AppColors.primaryText(isDark: isDark),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isEn
                          ? 'In Basic & Download mode, ORBIT focuses on training planning, 1:1 chat, and direct .FIT file downloads on each completed session. Switch to Full Analysis anytime without losing data.'
                          : 'Im Modus „Basis & Download“ liegt der Fokus auf Trainingsplanung, 1:1-Chat und direktem .FIT-Datei-Download in jeder absolvierten Einheit. Du kannst jederzeit ohne Datenverlust zur Vollanalyse wechseln.',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.secondaryText(isDark: isDark),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      key: const Key('analysis_switch_to_full_coach_mode_btn'),
                      onPressed: () {
                        ref
                            .read(settingsControllerProvider.notifier)
                            .setCoachMode(CoachGlobalMode.fullAnalysis);
                      },
                      icon: const Icon(Icons.analytics_outlined, size: 18),
                      label: Text(
                        isEn
                            ? 'Switch to Full Analysis'
                            : 'Zur Vollanalyse wechseln',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final selectedTimeframe = ref.watch(selectedAnalysisTimeframeProvider);
    final analysisAsync = ref.watch(analysisStateProvider);

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg(isDark: isDark),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(analysisStateProvider);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Trainer-Kopfzeile wenn Athleten-Kontext aktiv
              if (athleteName != null && athleteName!.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryAccent(isDark: isDark)
                        .withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.primaryAccent(isDark: isDark)
                          .withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.person,
                        size: 18,
                        color: AppColors.primaryAccent(isDark: isDark),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Analysedaten von $athleteName',
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.primaryText(isDark: isDark),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // V2.0.0 Schnellzugriff: Leistungsdiagnostik & Zonen (ab Fortgeschritten / Coach Vollanalyse)
              if (isV2Enabled && viewConfig.showThresholdAndDiagnostics)
                InkWell(
                  key: const Key('analysis_open_v2_zones_card'),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => V2ZonesDiagnosticsScreen(
                          athleteId: athleteId,
                          athleteName: athleteName,
                        ),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.cardBg(isDark: isDark),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.cardBorderFor(isDark: isDark),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.primaryAccent(isDark: isDark)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.speed_rounded,
                            color: AppColors.primaryAccent(isDark: isDark),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isEn
                                    ? 'Diagnostics & Training Zones'
                                    : 'Leistungsdiagnostik & Zonen',
                                style: AppTypography.title.copyWith(
                                  color: AppColors.primaryText(isDark: isDark),
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isEn
                                    ? 'HR (LTHR/%HRmax), Run VDOT, Bike FTP & LIT/MIT/HIT'
                                    : 'Puls (LTHR/%HFmax), Lauf-VDOT, Rad-FTP & LIT/MIT/HIT',
                                style: AppTypography.label.copyWith(
                                  color:
                                      AppColors.secondaryText(isDark: isDark),
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_ios,
                          size: 14,
                          color: AppColors.primaryAccent(isDark: isDark),
                        ),
                      ],
                    ),
                  ),
                ),

              // V2.0.0 Schnellzugriff: Bulk-Upload (300+) & History Garmin Sync (Phase 2.3)
              if (isV2Enabled && athleteId == null)
                InkWell(
                  key: const Key('analysis_open_v2_bulk_import_card'),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const V2BulkImportAndGarminHistoryScreen(),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.cardBg(isDark: isDark),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.cardBorderFor(isDark: isDark),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.primaryAccent(isDark: isDark)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.upload_file_rounded,
                            color: AppColors.primaryAccent(isDark: isDark),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isEn
                                    ? 'Activity Import & History'
                                    : 'Trainings-Import & Verlauf',
                                style: AppTypography.title.copyWith(
                                  color: AppColors.primaryText(isDark: isDark),
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isEn
                                    ? 'Import .fit/.fit.gz files & historical Garmin activities'
                                    : '.fit/.fit.gz-Dateien importieren & Garmin-Verlauf abrufen',
                                style: AppTypography.label.copyWith(
                                  color:
                                      AppColors.secondaryText(isDark: isDark),
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_ios,
                          size: 14,
                          color: AppColors.primaryAccent(isDark: isDark),
                        ),
                      ],
                    ),
                  ),
                ),

              // Schnellzugriff: Health & Recovery Cockpit (strict COLOR_SYSTEM_V1)
              InkWell(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => HealthCockpitScreen(
                        athleteId: athleteId,
                        athleteName: athleteName,
                      ),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppColors.cardBg(isDark: isDark),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.cardBorderFor(isDark: isDark),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: (isDark
                                  ? AppColors.v2RecoveryDark
                                  : AppColors.v2RecoveryLight)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.favorite_rounded,
                          color: isDark
                              ? AppColors.v2RecoveryDark
                              : AppColors.v2RecoveryLight,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEn
                                  ? 'Health & Recovery'
                                  : 'Gesundheit & Erholung',
                              style: AppTypography.title.copyWith(
                                color: AppColors.primaryText(isDark: isDark),
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '3 Ringe, HRV-Baselines, Schlafschuld & Journal',
                              style: AppTypography.label.copyWith(
                                color: AppColors.secondaryText(isDark: isDark),
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_ios,
                        size: 14,
                        color: AppColors.primaryAccent(isDark: isDark),
                      ),
                    ],
                  ),
                ),
              ),

              // Zeitraum-Auswahl
              AnalysisTimeframeSelector(
                selected: selectedTimeframe,
                onSelected: (tf) {
                  ref.read(selectedAnalysisTimeframeProvider.notifier).state =
                      tf;
                },
              ),
              const SizedBox(height: 16),

              // Async State Handling
              analysisAsync.when(
                data: (data) {
                  final races =
                      ref.watch(racesStreamProvider).valueOrNull ?? [];
                  final raceGoals = races.map(RaceGoal.fromRace).toList();
                  return _buildContent(
                    context,
                    data,
                    experienceLevel,
                    viewConfig,
                    raceGoals,
                  );
                },
                loading: () => _buildLoadingSkeleton(isDark: isDark),
                error: (err, stack) =>
                    _buildErrorCard(context, ref, err.toString(), isDark: isDark),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    AnalysisViewState data,
    ExperienceLevel level,
    ViewLevelConfig viewConfig,
    List<RaceGoal> races,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (!data.hasData) {
      return _buildEmptyState(context, isDark: isDark);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Demo-Banner (Theme-konform ohne Volt im Light Mode)
        if (data.isDemo) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primaryAccent(isDark: isDark)
                  .withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.primaryAccent(isDark: isDark)
                    .withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: AppColors.primaryAccent(isDark: isDark),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Demomodus aktiv: Zeigt beispielhafte 12-Wochen-Trainingsdaten.',
                    style: AppTypography.label.copyWith(
                      color: AppColors.primaryText(isDark: isDark),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        // 1. Form-Ampel (immer sichtbar)
        FormTrafficLightCard(
          form: data.formTrafficLight,
          experienceLevel: level,
        ),
        const SizedBox(height: 16),

        // 2. Wochenbelastung vs. Plan (ab Fortgeschritten / Coach Vollanalyse)
        if (viewConfig.showLoadAndTrends) ...[
          WeeklyLoadCard(
            summary: data.weeklyLoad,
            experienceLevel: level,
          ),
          const SizedBox(height: 16),
        ],

        // 3. Konsistenz (immer sichtbar)
        ConsistencyCard(
          consistency: data.consistency,
        ),
        const SizedBox(height: 16),

        // 4. Sportverteilung, Zonenverteilung, 8-Wochen-Trend & PRs (ab Fortgeschritten)
        if (viewConfig.showZoneDistributionDetailed) ...[
          SportDistributionCard(
            summary: data.sportDistribution,
          ),
          const SizedBox(height: 16),

          // 5. Zonenverteilung (ab Fortgeschritten)
          ZoneDistributionCard(
            summary: data.zoneDistribution,
          ),
          const SizedBox(height: 16),

          // 6. 8-Wochen-Trend (ab Fortgeschritten)
          WeeklyLoadTrendChart(
            points: data.weeklyTrend,
            trendDescription: data.weeklyTrendDescription,
          ),
          const SizedBox(height: 16),

          // 6b. Persönliche Bestleistungen (PR-Datenbank für Rad, Lauf & Schwimmen)
          const PersonalRecordsCard(),
          const SizedBox(height: 16),
        ],

        // 7. CTL/ATL/TSB-Linienchart, MMP-Profil & Schwellenwerte (Experte / Coach Vollanalyse)
        if (viewConfig.showPmcDetailAndMmp) ...[
          FitnessFatigueTrendChart(
            points: data.fitnessFatiguePoints,
            races: races,
          ),
          const SizedBox(height: 16),
          // Ehrlicher Leerzustand ohne erfundene Default-CP/W'-Werte, solange keine echten MMP-Daten vorliegen
          const PerformanceProfileCard(
            recentMmp: {},
            seasonMmp: {},
            cpWatts: 0,
            wPrimeKj: 0,
            pMaxWatts: 0,
          ),
          const SizedBox(height: 16),
          ThresholdProgressCard(athleteId: athleteId),
          const SizedBox(height: 16),
        ],

        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildLoadingSkeleton({required bool isDark}) {
    return Column(
      children: List.generate(3, (index) {
        return Container(
          height: 120,
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: AppColors.cardBg(isDark: isDark),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
          ),
          child: Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primaryAccent(isDark: isDark),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildErrorCard(
    BuildContext context,
    WidgetRef ref,
    String error, {
    required bool isDark,
  }) {
    final accent = AppColors.primaryAccent(isDark: isDark);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.cardBg(isDark: isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
      ),
      child: Column(
        children: [
          Icon(
            Icons.error_outline,
            size: 40,
            color: AppColors.statusError(isDark: isDark),
          ),
          const SizedBox(height: 12),
          Text(
            'Fehler beim Laden der Analyse',
            style: AppTypography.title.copyWith(
              color: AppColors.primaryText(isDark: isDark),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            error,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.secondaryText(isDark: isDark),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: () => ref.invalidate(analysisStateProvider),
            icon: const Icon(Icons.refresh),
            label: const Text('Erneut versuchen'),
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: isDark ? AppColors.navy : AppColors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, {required bool isDark}) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.cardBg(isDark: isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorderFor(isDark: isDark)),
      ),
      child: Column(
        children: [
          Icon(
            Icons.query_stats,
            size: 48,
            color: AppColors.primaryAccent(isDark: isDark)
                .withValues(alpha: 0.45),
          ),
          const SizedBox(height: 16),
          Text(
            'Noch keine Trainingsdaten',
            style: AppTypography.title.copyWith(
              color: AppColors.primaryText(isDark: isDark),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Sobald du Aktivitäten importierst oder Garmin verbindest, werden hier deine Form-Ampel, Belastung und Trends berechnet.',
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.secondaryText(isDark: isDark),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
