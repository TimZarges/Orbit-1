/// Datei-Header: `lib/features/analysis/widgets/weekly_load_card.dart`
/// Zweck: Karte für den Soll-Ist-Abgleich der Wochenbelastung (ORBIT Load)
/// mit strikter `COLOR_SYSTEM_V1.md`-Konformität für Light & Dark Mode (kein Volt auf Hell).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/analysis/widgets/`).
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/metrics/term_resolver.dart';
import '../models/weekly_load_summary.dart';
import 'analysis_info_sheet.dart';

/// Karte für den Soll-Ist-Abgleich der Wochenbelastung.
///
/// Was: Stellt erreichten Wochen-Load gegenüber geplantem Load als Wert, Badge und Fortschrittsbalken dar.
/// Warum: Vermeidet jegliches `AppColors.volt` im Light Mode und nutzt stattdessen
/// semantische Status- und Akzentfarben passend zum aktiven Theme.
class WeeklyLoadCard extends StatelessWidget {
  /// Soll-Ist-Zusammenfassung der aktuellen Trainingswoche.
  final WeeklyLoadSummary summary;

  /// Erfahrungsstufe des Nutzers für verständliche Begriffswahl.
  final ExperienceLevel experienceLevel;

  /// Erstellt eine [WeeklyLoadCard].
  const WeeklyLoadCard({
    super.key,
    required this.summary,
    this.experienceLevel = ExperienceLevel.beginner,
  });

  /// Ermittelt die Theme-konforme Statusfarbe ohne `AppColors.volt` im Light Mode.
  Color _resolveStatusColor(
    LoadComparisonStatus status, {
    required bool isDark,
  }) {
    switch (status) {
      case LoadComparisonStatus.onTrack:
        return AppColors.statusSuccess(isDark: isDark);
      case LoadComparisonStatus.overPlan:
        return AppColors.statusWarning(isDark: isDark);
      case LoadComparisonStatus.underPlan:
        return isDark
            ? AppColors.sportTriathlonDark
            : AppColors.sportTriathlonLight;
      case LoadComparisonStatus.noPlan:
        return AppColors.secondaryText(isDark: isDark);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final statusColor =
        _resolveStatusColor(summary.status, isDark: isDark);
    final barColor = summary.status == LoadComparisonStatus.onTrack
        ? accent
        : statusColor;
    final termTitle = TermResolver.resolve(MetricTerm.tss, experienceLevel);

    return Semantics(
      container: true,
      label:
          'Wochenbelastung: ${summary.actualLoad.round()} von ${summary.hasPlan ? summary.plannedLoad.round() : 'kein Plan'} Punkten. ${summary.statusTextDe}.',
      child: Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Kopfzeile
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.assessment_outlined,
                      size: 20,
                      color: accent,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Wochenbelastung',
                      style: AppTypography.title.copyWith(color: primaryText),
                    ),
                  ],
                ),
                Semantics(
                  button: true,
                  label: 'Information zur Trainingsbelastung',
                  child: IconButton(
                    icon: Icon(
                      Icons.info_outline,
                      size: 20,
                      color: secondaryText,
                    ),
                    constraints:
                        const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: () => AnalysisInfoSheet.showTerm(
                      context,
                      term: MetricTerm.tss,
                      level: experienceLevel,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Werte-Zeile mit Status-Badge
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          summary.actualLoad.round().toString(),
                          style: AppTypography.display.copyWith(
                            fontSize: 32,
                            color: primaryText,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (summary.hasPlan) ...[
                          Text(
                            ' / ${summary.plannedLoad.round()}',
                            style: AppTypography.title.copyWith(
                              color: secondaryText,
                            ),
                          ),
                        ],
                        const SizedBox(width: 4),
                        Text(
                          experienceLevel == ExperienceLevel.expert
                              ? 'Load'
                              : 'Punkte',
                          style: AppTypography.bodySmall.copyWith(
                            color: secondaryText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                // Status-Badge (garantiert ohne Volt im Light Mode)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: statusColor.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    summary.statusTextDe,
                    style: AppTypography.label.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Fortschrittsbalken
            LayoutBuilder(
              builder: (context, constraints) {
                final maxWidth = constraints.maxWidth;
                final ratio = (summary.hasPlan && summary.plannedLoad > 0)
                    ? (summary.actualLoad / (summary.plannedLoad * 1.3))
                        .clamp(0.0, 1.0)
                    : (summary.actualLoad > 0 ? 1.0 : 0.0);
                final fillWidth = summary.actualLoad > 0
                    ? (maxWidth * ratio).clamp(4.0, maxWidth)
                    : 0.0;

                return Stack(
                  children: [
                    // Hintergrund
                    Container(
                      height: 12,
                      width: maxWidth,
                      decoration: BoxDecoration(
                        color: subtleBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),

                    // Ist-Balken
                    if (fillWidth > 0)
                      Container(
                        height: 12,
                        width: fillWidth,
                        decoration: BoxDecoration(
                          color: barColor,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),

                    // Soll-Markierungslinie (bei 100 %), wenn ein Wochenplan existiert
                    if (summary.hasPlan && summary.plannedLoad > 0)
                      Positioned(
                        left: (maxWidth * (1.0 / 1.3)) - 1,
                        top: 0,
                        bottom: 0,
                        child: Container(
                          width: 2,
                          color: primaryText.withValues(alpha: 0.45),
                        ),
                      ),
                  ],
                );
              },
            ),

            const SizedBox(height: 8),

            // Erläuterungstext
            Text(
              summary.hasPlan
                  ? 'Ziel: ${summary.plannedLoad.round()} $termTitle (${summary.completionPercent} % erreicht).'
                  : 'Trage geplante Workouts ein, um einen automatischen Soll-Ist-Vergleich zu sehen.',
              style: AppTypography.label.copyWith(
                color: secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
