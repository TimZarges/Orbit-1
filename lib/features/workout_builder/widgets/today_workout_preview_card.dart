/// Datei-Header: `lib/features/workout_builder/widgets/today_workout_preview_card.dart`
/// Zweck: Visuelle Block-Vorschau-Karte für geplante Trainings auf dem V2-„Heute“-Tab
/// mit proportionalen Z1–Z7-Zonenbalken, Schwellen-Zielbereich, Verpflegungshinweis
/// und Soll-/Ist-Ampel — strikt gemäß `docs/design/COLOR_SYSTEM_V1.md` (Light & Dark).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/workout_builder/widgets/`).
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../calendar/domain/workout_block_extractor.dart';
import '../../calendar/domain/workout_compliance_evaluator.dart';
import '../../calendar/models/planned_workout.dart';
import '../domain/workout_calculator.dart';

/// Visuelle Block-Vorschau-Karte für das heutige geplante Training auf dem V2-„Heute“-Tab.
///
/// Was: Zeigt Titel, Sportart, geplante Dauer, Belastung, optionale Zielwerte,
/// Ernährungs-/Verpflegungshinweise und das proportionale Z1–Z7-Balkenprofil
/// (klar unterscheidbar von absolvierten Trainingseinheiten).
/// Warum: Nutzt durchgängig die Brightness-abhängigen Tokens aus [AppColors], sodass
/// im Light Mode Logo-Navy (`#001F47`) und im Dark Mode Logo-Volt (`#CDFB17`) als
/// Akzent wirken, während Sportarten & Z1–Z7 markenunabhängig bleiben.
class TodayWorkoutPreviewCard extends StatelessWidget {
  /// Die darzustellende geplante Trainingseinheit.
  final PlannedWorkout workout;

  /// Optionale FTP in Watt für Rad-Zielwerte.
  final num? ftpWatts;

  /// Optionale LTHR/FTHR in bpm für Lauf-Zielwerte.
  final num? fthrBpm;

  /// Optionale tatsächliche Dauer in Sekunden für den Soll-/Ist-Abgleich.
  final int? actualDurationSec;

  /// Optionale tatsächliche Belastung für den Soll-/Ist-Abgleich.
  final double? actualLoad;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Optionaler Tipp-Handler zum Öffnen der Detailansicht.
  final VoidCallback? onTap;

  /// Erstellt eine [TodayWorkoutPreviewCard].
  const TodayWorkoutPreviewCard({
    super.key,
    required this.workout,
    this.ftpWatts,
    this.fthrBpm,
    this.actualDurationSec,
    this.actualLoad,
    this.languageCode = 'de',
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = languageCode == 'en';
    final accent = AppColors.primaryAccent(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final sportColor =
        AppColors.resolveSportColor(workout.sport, isDark: isDark);

    final blocks = _extractBlocks(isDark: isDark);
    final targetLabel = _formatTargetIntensity(workout, ftpWatts, fthrBpm);

    // Soll-/Ist-Ampel evaluieren falls abgeschlossen oder Ist-Werte vorhanden
    WorkoutComplianceResult? compliance;
    if (workout.isCompleted ||
        (actualDurationSec != null && actualDurationSec! > 0)) {
      compliance = WorkoutComplianceEvaluator.evaluate(
        plannedDurationSec: workout.plannedDurationSec,
        plannedLoad: workout.plannedLoad,
        actualDurationSec: actualDurationSec ?? workout.plannedDurationSec,
        actualLoad: actualLoad ?? workout.plannedLoad,
        isCompleted: true,
      );
    }

    return Container(
      key: Key('today_planned_workout_card_${workout.id}'),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: compliance != null
              ? compliance.statusColor.withValues(alpha: 0.55)
              : borderColor,
          width: compliance != null ? 1.5 : 1.0,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Kopfzeile: Sportart-Icon, Titel & Geplant/Ampel-Badge
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: sportColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        _getSportIcon(workout.sport),
                        color: sportColor,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            workout.title,
                            style: TextStyle(
                              color: primaryText,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${workout.formattedDuration}'
                            '${workout.plannedLoad != null ? " · ${workout.plannedLoad!.round()} Load" : ""}',
                            style: TextStyle(
                              color: secondaryText,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (compliance != null)
                      _buildComplianceBadge(compliance)
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: isDark ? 0.16 : 0.10),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          isEn ? 'PLANNED' : 'GEPLANT',
                          style: TextStyle(
                            color: accent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 12),

                // Konkrete Zielwert-Berechnung (z. B. 95-105% FTP)
                if (targetLabel.isNotEmpty) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: subtleBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.speed, size: 14, color: accent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            targetLabel,
                            style: TextStyle(
                              color: primaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // Visuelles Stufen-Balkendiagramm der Trainingsblöcke (Z1–Z7)
                _buildBlockProfileBar(
                  blocks,
                  isDark: isDark,
                  subtleBg: subtleBg,
                  borderColor: borderColor,
                ),

                // Optionaler kompakter Verpflegungshinweis
                if (workout.nutrition != null &&
                    workout.nutrition!.hasContent) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        Icons.local_drink_outlined,
                        size: 14,
                        color: secondaryText,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          workout.nutrition!.formattedSummary(isEn: isEn),
                          style: TextStyle(
                            color: secondaryText,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],

                // Detaillierter Erfüllungs-Hinweis bei Abschluss
                if (compliance != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        compliance.isGreen
                            ? Icons.check_circle_outline
                            : (compliance.isYellow
                                ? Icons.info_outline
                                : Icons.warning_amber),
                        size: 14,
                        color: compliance.statusColor,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          compliance.statusDetail,
                          style: TextStyle(
                            color: compliance.statusColor,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Rendert das Soll-/Ist-Ampel-Badge bei abgeschlossener Einheit.
  Widget _buildComplianceBadge(WorkoutComplianceResult compliance) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: compliance.statusColor.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: compliance.statusColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: compliance.statusColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            compliance.statusLabel.toUpperCase(),
            style: TextStyle(
              color: compliance.statusColor,
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  /// Rendert die proportionale Z1–Z7 Block-Vorschau ohne Markenfarben.
  Widget _buildBlockProfileBar(
    List<_PreviewBlock> blocks, {
    required bool isDark,
    required Color subtleBg,
    required Color borderColor,
  }) {
    if (blocks.isEmpty) {
      return Container(
        height: 28,
        decoration: BoxDecoration(
          color: subtleBg,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Text(
          'Grundlageneinheit (GA1)',
          style: TextStyle(
            color: AppColors.secondaryText(isDark: isDark),
            fontSize: 11.5,
          ),
        ),
      );
    }

    final totalDuration = blocks.fold<int>(0, (sum, b) => sum + b.durationSec);

    return RepaintBoundary(
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        decoration: BoxDecoration(
          color: subtleBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: blocks.map((b) {
            final flex = totalDuration > 0
                ? ((b.durationSec / totalDuration) * 100).round().clamp(1, 100)
                : 1;
            final heightFraction = (b.zone / 7.0).clamp(0.28, 1.0);

            return Expanded(
              flex: flex,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 1),
                height: 38 * heightFraction,
                decoration: BoxDecoration(
                  color: b.color,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(3)),
                ),
                alignment: Alignment.center,
                child: flex > 10
                    ? Text(
                        'Z${b.zone}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      )
                    : null,
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  /// Extrahiert alle Workout-Blöcke mit exakten Light-/Dark-Zonenfarben.
  List<_PreviewBlock> _extractBlocks({required bool isDark}) {
    final extracted = WorkoutBlockExtractor.extractSteps(
      workout,
      thresholds: AthleteThresholds(
        ftp: ftpWatts?.toDouble(),
        lthr: fthrBpm?.toInt(),
      ),
    );

    if (extracted.isEmpty) {
      final duration =
          workout.plannedDurationSec > 0 ? workout.plannedDurationSec : 3600;
      final warmup = (duration * 0.15).round();
      final cooldown = (duration * 0.15).round();
      final main = duration - warmup - cooldown;

      return [
        _PreviewBlock(
          durationSec: warmup,
          zone: 1,
          color: AppColors.zoneColor(1, isDark: isDark),
        ),
        _PreviewBlock(
          durationSec: main,
          zone: 2,
          color: AppColors.zoneColor(2, isDark: isDark),
        ),
        _PreviewBlock(
          durationSec: cooldown,
          zone: 1,
          color: AppColors.zoneColor(1, isDark: isDark),
        ),
      ];
    }

    return extracted
        .map(
          (s) => _PreviewBlock(
            durationSec: s.durationSec,
            zone: s.zone,
            color: AppColors.zoneColor(s.zone, isDark: isDark),
          ),
        )
        .toList();
  }

  /// Formatiert den Ziel-Intensitätsbereich anhand der hinterlegten FTP/LTHR.
  String _formatTargetIntensity(PlannedWorkout workout, num? ftp, num? fthr) {
    if (workout.sport == 'BIKE' && ftp != null && ftp > 0) {
      if (workout.title.toLowerCase().contains('intervall') ||
          workout.title.toLowerCase().contains('vo2') ||
          workout.title.toLowerCase().contains('schwell')) {
        final lowW = (ftp * 0.95).round();
        final highW = (ftp * 1.05).round();
        return 'Ziel: 95–105 % FTP = $lowW–$highW W (FTP: ${ftp.round()} W)';
      } else {
        final lowW = (ftp * 0.65).round();
        final highW = (ftp * 0.75).round();
        return 'Ziel: 65–75 % FTP = $lowW–$highW W (Grundlage GA1)';
      }
    } else if (workout.sport == 'RUN' && fthr != null && fthr > 0) {
      final lowHr = (fthr * 0.75).round();
      final highHr = (fthr * 0.85).round();
      return 'Ziel: 75–85 % FTHR = $lowHr–$highHr bpm (Lauf-Grundlage)';
    }
    return '';
  }

  /// Liefert das Disziplin-Icon.
  IconData _getSportIcon(String sport) {
    switch (sport.toUpperCase()) {
      case 'BIKE':
        return Icons.directions_bike;
      case 'RUN':
        return Icons.directions_run;
      case 'SWIM':
        return Icons.pool;
      case 'STRENGTH':
        return Icons.fitness_center;
      case 'TRIATHLON':
        return Icons.sports_score;
      default:
        return Icons.sports;
    }
  }
}

/// Internes Datenobjekt für einen proportionalen Vorschaublock.
class _PreviewBlock {
  final int durationSec;
  final int zone;
  final Color color;

  const _PreviewBlock({
    required this.durationSec,
    required this.zone,
    required this.color,
  });
}
