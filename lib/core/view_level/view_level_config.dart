/// Datei-Header: `lib/core/view_level/view_level_config.dart`
/// Zweck: Zentrale Sichtbarkeits-, Beschriftungs- und Capability-Matrix für alle
/// Athleten-Ansichtslevel (`Einfach`, `Fortgeschritten`, `Experte`) sowie
/// Coach-Ansichtsmodi (`Basis & Download`, `Vollanalyse`).
/// Architektur-Einordnung: Zentrale Core-Domänenschicht (`lib/core/view_level/`),
/// ersetzt verstreute `if (experienceLevel == ...)`-Abfragen in Screens und
/// garantiert den Coach-Sicht-Schutz (ein niedriges Athleten-Level beschneidet
/// niemals die Trainer-Ansicht).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/providers/user_provider.dart';
import '../../features/coach_link/models/coach_global_mode.dart';
import '../../features/coach_link/providers/coach_global_mode_provider.dart';
import '../../features/settings/providers/settings_provider.dart';
import '../metrics/term_resolver.dart';

/// Zentrale, unveränderliche Sichtbarkeits- und Funktions-Konfiguration
/// für die aktive Rolle und Ansichts-Stufe.
///
/// Was: Steuert deterministisch, welche Daten, Charts, Formeln und Aktionen
/// in Heute, Aktivitätsdetails, Analyse, Profil und Coach-Ansichten sichtbar sind.
/// Warum: Vermeidet Inkonsistenzen zwischen Screens, schützt Trainer vor
/// unbeabsichtigter Beschneidung durch das Athleten-Level und trennt den
/// fokussierten Coach-Basis-Modus (Planung + Chat + .FIT-Download) sauber
/// von der Vollanalyse.
class ViewLevelConfig {
  /// `true`, wenn die aktuelle Sitzung eine Trainer-Ansicht ist.
  final bool isTrainer;

  /// Aktive Erfahrungsstufe für Athleten-Ansichten.
  final ExperienceLevel athleteLevel;

  /// Aktiver Coach-Modus (nur relevant bei `isTrainer == true`).
  final CoachGlobalMode coachMode;

  /// Effektive Terminologie-Stufe für [TermResolver] (ohne Fachjargon im Basis-Level).
  final ExperienceLevel termLevel;

  /// `true` im Coach-Basis-Modus (`CoachGlobalMode.simpleDownload`):
  /// Volle Planung & 1:1-Chat, aber kompakte Einheitsübersicht mit direktem
  /// `.FIT`/Originaldatei-Download statt überladener Analyse-Charts.
  final bool isCoachBasicDownloadMode;

  /// Zeigt den prominenten `.FIT`/Originaldatei-Download-Button in Einheitsdetails.
  final bool showFitDownloadProminent;

  /// Zeigt Alltags-Zusammenfassung, heutige Einheit & verständliche Form-Ampel.
  final bool showDailySummaryAndForm;

  /// Zeigt strukturierte Trainingsbelastung (Wochenbelastung, 8-Wochen-Trend, Fitness/Ermüdung/Form).
  final bool showLoadAndTrends;

  /// Zeigt grobe Zonenbalken in Aktivitätsdetails (auch für Basis-Athleten).
  final bool showCoarseZoneBar;

  /// Zeigt detaillierte Zonen- und Sportart-Verteilungen im Analyse-Tab.
  final bool showZoneDistributionDetailed;

  /// Zeigt proportionale Runden-/Intervall-Blöcke (`V2LapBlocksCard`).
  final bool showLapBlocks;

  /// Zeigt aufklappbare Formel- & Rechenweg-Karten („Keine Blackbox“).
  final bool showFormulaBreakdowns;

  /// Zeigt detaillierte Datenqualitäts-Banner (z. B. Puls-Lücken > 5 %).
  final bool showDataQualityTechnicalBanner;

  /// Zeigt die interaktive GPX-Streckenkarte in der Einheits-Detailansicht.
  final bool showGpxPreview;

  /// Zeigt die 1-Hz-Telemetrie-Charts (`V2OneHzChartsWidget`).
  final bool showOneHzCharts;

  /// Zeigt die 2D-RPE-Selbstbewertung in der Aktivitätsdetailansicht.
  final bool showRpeQuadrant;

  /// Zeigt automatische Bestzeiten im gleitenden Distanzfenster sowie die PR-Datenbank.
  final bool showSlidingWindowPrs;

  /// Zeigt Schwellenwerte, Leistungsdiagnostik & Zonen-Konfiguration.
  final bool showThresholdAndDiagnostics;

  /// Zeigt den detaillierten PMC-Verlauf (CTL/ATL/TSB-Linienchart) & MMP-Leistungsprofil.
  final bool showPmcDetailAndMmp;

  /// Zeigt volle Trainingsplanung (Kalender, Workout-Builder, Bibliothek) & 1:1-Chat.
  final bool showPlanningAndChat;

  /// Erstellt eine unveränderliche [ViewLevelConfig].
  const ViewLevelConfig({
    required this.isTrainer,
    required this.athleteLevel,
    required this.coachMode,
    required this.termLevel,
    required this.isCoachBasicDownloadMode,
    required this.showFitDownloadProminent,
    required this.showDailySummaryAndForm,
    required this.showLoadAndTrends,
    required this.showCoarseZoneBar,
    required this.showZoneDistributionDetailed,
    required this.showLapBlocks,
    required this.showFormulaBreakdowns,
    required this.showDataQualityTechnicalBanner,
    required this.showGpxPreview,
    required this.showOneHzCharts,
    required this.showRpeQuadrant,
    required this.showSlidingWindowPrs,
    required this.showThresholdAndDiagnostics,
    required this.showPmcDetailAndMmp,
    required this.showPlanningAndChat,
  });

  /// Ermittelt die verbindliche [ViewLevelConfig] anhand von Rolle, Athleten-Level
  /// und Coach-Modus.
  ///
  /// **Coach-Sicht-Schutz:** Bei `isTrainer == true` wird `athleteLevel` bewusst
  /// ignoriert — ein niedriges Athleten-Level schränkt niemals den Trainer ein.
  factory ViewLevelConfig.resolve({
    required bool isTrainer,
    required ExperienceLevel athleteLevel,
    required CoachGlobalMode coachMode,
  }) {
    if (isTrainer) {
      if (coachMode == CoachGlobalMode.simpleDownload) {
        // Coach-Basis-Modus: Volle Planung & Chat, kompakte Einheitsübersicht + .FIT-Download
        return ViewLevelConfig(
          isTrainer: true,
          athleteLevel: athleteLevel,
          coachMode: CoachGlobalMode.simpleDownload,
          termLevel: ExperienceLevel.beginner,
          isCoachBasicDownloadMode: true,
          showFitDownloadProminent: true,
          showDailySummaryAndForm: false,
          showLoadAndTrends: false,
          showCoarseZoneBar: false,
          showZoneDistributionDetailed: false,
          showLapBlocks: false,
          showFormulaBreakdowns: false,
          showDataQualityTechnicalBanner: false,
          showGpxPreview: false,
          showOneHzCharts: false,
          showRpeQuadrant: false,
          showSlidingWindowPrs: false,
          showThresholdAndDiagnostics: false,
          showPmcDetailAndMmp: false,
          showPlanningAndChat: true,
        );
      }

      // Coach-Voll-Modus: Volle Experten-Tiefe + Download-Option (unabhängig vom Athleten-Level)
      return ViewLevelConfig(
        isTrainer: true,
        athleteLevel: athleteLevel,
        coachMode: CoachGlobalMode.fullAnalysis,
        termLevel: ExperienceLevel.expert,
        isCoachBasicDownloadMode: false,
        showFitDownloadProminent: true,
        showDailySummaryAndForm: true,
        showLoadAndTrends: true,
        showCoarseZoneBar: true,
        showZoneDistributionDetailed: true,
        showLapBlocks: true,
        showFormulaBreakdowns: true,
        showDataQualityTechnicalBanner: true,
        showGpxPreview: true,
        showOneHzCharts: true,
        showRpeQuadrant: true,
        showSlidingWindowPrs: true,
        showThresholdAndDiagnostics: true,
        showPmcDetailAndMmp: true,
        showPlanningAndChat: true,
      );
    }

    // Athleten-Stufen (Progressive Disclosure ohne Funktionsverlust)
    switch (athleteLevel) {
      case ExperienceLevel.beginner:
        return ViewLevelConfig(
          isTrainer: false,
          athleteLevel: ExperienceLevel.beginner,
          coachMode: coachMode,
          termLevel: ExperienceLevel.beginner,
          isCoachBasicDownloadMode: false,
          showFitDownloadProminent: false,
          showDailySummaryAndForm: true,
          showLoadAndTrends: false,
          showCoarseZoneBar: true,
          showZoneDistributionDetailed: false,
          showLapBlocks: false,
          showFormulaBreakdowns: false,
          showDataQualityTechnicalBanner: false,
          showGpxPreview: true,
          showOneHzCharts: false,
          showRpeQuadrant: true,
          showSlidingWindowPrs: false,
          showThresholdAndDiagnostics: false,
          showPmcDetailAndMmp: false,
          showPlanningAndChat: true,
        );
      case ExperienceLevel.advanced:
        return ViewLevelConfig(
          isTrainer: false,
          athleteLevel: ExperienceLevel.advanced,
          coachMode: coachMode,
          termLevel: ExperienceLevel.advanced,
          isCoachBasicDownloadMode: false,
          showFitDownloadProminent: false,
          showDailySummaryAndForm: true,
          showLoadAndTrends: true,
          showCoarseZoneBar: true,
          showZoneDistributionDetailed: true,
          showLapBlocks: true,
          showFormulaBreakdowns: true,
          showDataQualityTechnicalBanner: true,
          showGpxPreview: true,
          showOneHzCharts: false,
          showRpeQuadrant: true,
          showSlidingWindowPrs: true,
          showThresholdAndDiagnostics: true,
          showPmcDetailAndMmp: false,
          showPlanningAndChat: true,
        );
      case ExperienceLevel.expert:
        return ViewLevelConfig(
          isTrainer: false,
          athleteLevel: ExperienceLevel.expert,
          coachMode: coachMode,
          termLevel: ExperienceLevel.expert,
          isCoachBasicDownloadMode: false,
          showFitDownloadProminent: false,
          showDailySummaryAndForm: true,
          showLoadAndTrends: true,
          showCoarseZoneBar: true,
          showZoneDistributionDetailed: true,
          showLapBlocks: true,
          showFormulaBreakdowns: true,
          showDataQualityTechnicalBanner: true,
          showGpxPreview: true,
          showOneHzCharts: true,
          showRpeQuadrant: true,
          showSlidingWindowPrs: true,
          showThresholdAndDiagnostics: true,
          showPmcDetailAndMmp: true,
          showPlanningAndChat: true,
        );
    }
  }
}

/// Reaktiver Provider für die aktuell wirksame [ViewLevelConfig].
///
/// Was: Kombiniert die Nutzerrolle (`TRAINER` vs. `ATHLETE`) mit dem
/// gespeicherten Athleten-Level und dem globalen Coach-Modus.
/// Warum: Jeder Screen liest konsistent dieselbe Konfiguration ohne redundante
/// Rollen- oder Level-Weichen.
final activeViewLevelConfigProvider = Provider<ViewLevelConfig>((ref) {
  final role = ref.watch(
    userDocumentProvider.select((asyncDoc) => asyncDoc.valueOrNull?['role']),
  );
  final isTrainer = role == 'TRAINER';
  final athleteLevel = ref.watch(
    settingsControllerProvider.select((s) => s.experienceLevel),
  );
  final settingsCoachMode = ref.watch(
    settingsControllerProvider.select((s) => s.coachMode),
  );
  final runtimeCoachMode = ref.watch(coachGlobalModeProvider);
  // Falls der Coach im Dashboard-Toggle oder in den Einstellungen umschaltet,
  // greift der aktuell gesetzte Modus konsistent.
  final effectiveCoachMode =
      runtimeCoachMode != CoachGlobalMode.fullAnalysis ||
              settingsCoachMode == CoachGlobalMode.fullAnalysis
          ? runtimeCoachMode
          : settingsCoachMode;

  return ViewLevelConfig.resolve(
    isTrainer: isTrainer,
    athleteLevel: athleteLevel,
    coachMode: effectiveCoachMode,
  );
});
