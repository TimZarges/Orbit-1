/// Datei-Header: `lib/features/workout_builder/widgets/workout_block_list_row.dart`
/// Zweck: Kompakte, durchnummerierte Baustein-Zeile für die linke Spalte (~60 %)
/// des ORBIT Desktop-Studio-Workout-Builders. Zeigt farbige Zonen-Kante links,
/// Typ-Icon, fette Dauer/Distanz, klare Ziel-Angabe (`Zone`, `% FTP`, `% vVO2max`,
/// `% HFmax` inkl. optionaler Live-Vorschau) und kompakte 1-Klick-Aktionen ohne
/// aufgeklappte Inline-Formulare.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/workout_builder/widgets/`),
/// strikt nach `docs/design/COLOR_SYSTEM_V1.md` (Light & Dark Mode).
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../domain/workout_calculator.dart';
import '../models/workout_builder_models.dart';

/// Kompakte Baustein-Zeile in der strukturierten Workout-Builder-Liste.
///
/// Was: Stellt einen Top-Level-[StepBlock] oder [RepeatBlock] als ruhige,
/// durchnummerierte Karte dar. Ein Klick selektiert den Baustein für den
/// festen rechten Inspektor.
/// Warum: Vermeidet visuelles Chaos durch aufgeklappte Inline-Formulare und
/// ermöglicht schnelle Orientierung auch bei komplexen Intervall-Einheiten.
class WorkoutBlockListRow extends StatelessWidget {
  /// Der darzustellende Top-Level-Baustein (`StepBlock` oder `RepeatBlock`).
  final WorkoutBlock block;

  /// 0-basierter Index in `structure.blocks`.
  final int index;

  /// Gesamtanzahl der Top-Level-Bausteine (für Hoch-/Runter-Deaktivierung).
  final int totalBlocks;

  /// Markiert diesen Baustein als aktiv im rechten Inspektor.
  final bool isSelected;

  /// Aktive Sportart (`BIKE`, `RUN`, `SWIM`, `TRIATHLON`, `STRENGTH`).
  final String sport;

  /// Englische (`true`) oder deutsche (`false`) Beschriftung.
  final bool isEn;

  /// Optionale Athleten-Schwellenwerte für kompakte Ziel-Vorschau.
  final AthleteThresholds thresholds;

  /// Optionale Maximal-Herzfrequenz für `% HFmax`-Vorschau.
  final int? maxHrBpm;

  /// Callback beim Auswählen der Zeile.
  final VoidCallback onSelect;

  /// Callback zum Verschieben nach oben.
  final VoidCallback? onMoveUp;

  /// Callback zum Verschieben nach unten.
  final VoidCallback? onMoveDown;

  /// Callback zum Duplizieren dieses Bausteins.
  final VoidCallback onDuplicate;

  /// Callback zum Löschen dieses Bausteins.
  final VoidCallback onDelete;

  /// Erstellt eine [WorkoutBlockListRow].
  const WorkoutBlockListRow({
    super.key,
    required this.block,
    required this.index,
    required this.totalBlocks,
    required this.isSelected,
    required this.sport,
    required this.isEn,
    this.thresholds = AthleteThresholds.empty,
    this.maxHrBpm,
    required this.onSelect,
    this.onMoveUp,
    this.onMoveDown,
    required this.onDuplicate,
    required this.onDelete,
  });

  /// Ermittelt die repräsentative Zone (`1–7`) für die linke Farbkante.
  static int resolveZone(WorkoutIntensity intensity) {
    switch (intensity) {
      case final ZoneIntensity z:
        return z.high.clamp(1, 7);
      case final PctFtpIntensity f:
        final avg = (f.low + f.high) / 2.0;
        if (avg < 55) return 1;
        if (avg <= 75) return 2;
        if (avg <= 90) return 3;
        if (avg <= 105) return 4;
        if (avg <= 120) return 5;
        if (avg <= 150) return 6;
        return 7;
      case final PctVvo2maxIntensity v:
        final avg = (v.low + v.high) / 2.0;
        if (avg <= 60) return 2;
        if (avg <= 78) return 3;
        if (avg <= 90) return 4;
        if (avg <= 102) return 5;
        if (avg <= 115) return 6;
        return 7;
      case final PctHrMaxIntensity h:
        final avg = (h.low + h.high) / 2.0;
        if (avg < 65) return 1;
        if (avg <= 75) return 2;
        if (avg <= 84) return 3;
        if (avg <= 92) return 4;
        return 5;
      case final PctLthrIntensity l:
        final avg = (l.low + l.high) / 2.0;
        if (avg < 68) return 1;
        if (avg <= 83) return 2;
        if (avg <= 94) return 3;
        if (avg <= 105) return 4;
        return 5;
      case final CssOffsetIntensity c:
        if (c.offsetSecPer100m > 5) return 2;
        if (c.offsetSecPer100m > 0) return 3;
        if (c.offsetSecPer100m == 0) return 4;
        return 5;
      default:
        return 2;
    }
  }

  /// Formatiert eine Intensität inkl. Zonen-Prefix und optionaler physiologischer Vorschau.
  static String formatTargetSummary(
    WorkoutIntensity intensity, {
    required bool isEn,
    AthleteThresholds thresholds = AthleteThresholds.empty,
    int? maxHrBpm,
  }) {
    final z = resolveZone(intensity);
    switch (intensity) {
      case final ZoneIntensity zi:
        final tier = z <= 2 ? 'LIT' : (z <= 4 ? 'MIT' : 'HIT');
        return '${zi.formattedDisplay} • $tier';
      case final PctFtpIntensity f:
        final base = f.low == f.high
            ? 'Z$z • ${f.low} % FTP'
            : 'Z$z • ${f.low}–${f.high} % FTP';
        if (thresholds.ftp != null && thresholds.ftp! > 50) {
          final wLow = (thresholds.ftp! * f.low / 100.0).round();
          final wHigh = (thresholds.ftp! * f.high / 100.0).round();
          return f.low == f.high
              ? '$base ($wLow W)'
              : '$base ($wLow–$wHigh W)';
        }
        return base;
      case final PctVvo2maxIntensity v:
        final base = v.low == v.high
            ? 'Z$z • ${v.low} % vVO2max'
            : 'Z$z • ${v.low}–${v.high} % vVO2max';
        if (thresholds.runThresholdPaceSecPerKm != null &&
            thresholds.runThresholdPaceSecPerKm! > 120) {
          final pLow = _vvo2Pace(thresholds.runThresholdPaceSecPerKm!, v.high);
          final pHigh = _vvo2Pace(thresholds.runThresholdPaceSecPerKm!, v.low);
          return v.low == v.high ? '$base ($pLow)' : '$base ($pLow–$pHigh)';
        }
        return base;
      case final PctHrMaxIntensity h:
        final unit = isEn ? '% HRmax' : '% HFmax';
        final base = h.low == h.high
            ? 'Z$z • ${h.low} $unit'
            : 'Z$z • ${h.low}–${h.high} $unit';
        if (maxHrBpm != null && maxHrBpm > 120) {
          final bLow = (maxHrBpm * h.low / 100.0).round();
          final bHigh = (maxHrBpm * h.high / 100.0).round();
          return h.low == h.high
              ? '$base ($bLow bpm)'
              : '$base ($bLow–$bHigh bpm)';
        }
        return base;
      default:
        return 'Z$z • ${intensity.formattedDisplay}';
    }
  }

  /// Schätzt die Lauf-Pace (min/km) bei `% vVO2max` ausgehend von der Schwellen-Pace (~88 % vVO2max).
  static String _vvo2Pace(int thresholdSecPerKm, int pctVvo2max) {
    final safePct = pctVvo2max.clamp(45, 135);
    final secPerKm = (thresholdSecPerKm * (88.0 / safePct)).round();
    final m = secPerKm ~/ 60;
    final s = secPerKm % 60;
    return '$m:${s.toString().padLeft(2, '0')}/km';
  }

  /// Liefert Icon & lokalisierte Bezeichnung für eine [WorkoutRole].
  (IconData, String) _roleVisual(WorkoutRole role) {
    switch (role) {
      case WorkoutRole.warmup:
        return (Icons.wb_sunny_outlined, isEn ? 'Warm-up' : 'Aufwärmen');
      case WorkoutRole.rest:
        return (Icons.pause_circle_outline, isEn ? 'Recovery' : 'Erholung');
      case WorkoutRole.cooldown:
        return (Icons.ac_unit_rounded, isEn ? 'Cool-down' : 'Ausrollen');
      case WorkoutRole.work:
      case WorkoutRole.main:
        return (Icons.bolt_rounded, isEn ? 'Interval' : 'Intervall');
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

    // Primäre Zonenfarbe, Icon, Haupt-Dauer und Zieltext bestimmen
    late final Color zoneColor;
    late final IconData typeIcon;
    late final String titleText;
    late final String durationText;
    late final String targetText;
    String? noteText;

    if (block is StepBlock) {
      final step = block as StepBlock;
      final z = resolveZone(step.intensity);
      zoneColor = AppColors.zoneColor(z, isDark: isDark);
      final rv = _roleVisual(step.role);
      typeIcon = rv.$1;
      titleText = rv.$2;
      durationText = step.target.formattedDisplay;
      targetText = formatTargetSummary(
        step.intensity,
        isEn: isEn,
        thresholds: thresholds,
        maxHrBpm: maxHrBpm,
      );
      noteText = step.note;
    } else {
      final repeat = block as RepeatBlock;
      final firstStep = repeat.blocks.whereType<StepBlock>().firstOrNull;
      final z = firstStep != null ? resolveZone(firstStep.intensity) : 4;
      zoneColor = AppColors.zoneColor(z, isDark: isDark);
      typeIcon = Icons.repeat_rounded;
      titleText = '${repeat.count}× ${isEn ? 'Series' : 'Serie'}';
      final parts = repeat.blocks.whereType<StepBlock>().map((s) {
        return '${s.target.formattedDisplay} ${s.intensity.formattedDisplay}';
      }).join(' / ');
      durationText =
          '${repeat.count}× (${repeat.blocks.whereType<StepBlock>().map((s) => s.target.formattedDisplay).join(' / ')})';
      targetText = parts.isNotEmpty
          ? parts
          : (isEn ? 'Empty series' : 'Leere Wiederholung');
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('builder_block_row_$index'),
        onTap: onSelect,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          decoration: BoxDecoration(
            color: isSelected
                ? accent.withValues(alpha: isDark ? 0.14 : 0.07)
                : cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? accent : borderColor,
              width: isSelected ? 1.8 : 1.0,
            ),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Farbige Zonen-Kante links
                Container(
                  width: 6,
                  decoration: BoxDecoration(
                    color: zoneColor,
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(11),
                    ),
                  ),
                ),
                // Hauptinhalt
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        // Nummerierung + Typ-Icon
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: zoneColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${index + 1}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: zoneColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Icon(typeIcon, size: 18, color: zoneColor),
                        const SizedBox(width: 10),

                        // Dauer/Distanz, Titel & Ziel-Intensität
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    durationText,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: primaryText,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: subtleBg,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: borderColor),
                                    ),
                                    child: Text(
                                      titleText,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: secondaryText,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                targetText,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: secondaryText,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (noteText != null &&
                                  noteText.trim().isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  noteText.trim(),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontStyle: FontStyle.italic,
                                    color: secondaryText,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),

                        // Kompakte 1-Klick-Aktionen (Hoch, Runter, Duplizieren, Löschen)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: Key('builder_block_up_$index'),
                              icon: const Icon(
                                Icons.arrow_upward_rounded,
                                size: 16,
                              ),
                              tooltip: isEn ? 'Move up' : 'Nach oben',
                              color: secondaryText,
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                minWidth: 30,
                                minHeight: 30,
                              ),
                              onPressed: index > 0 ? onMoveUp : null,
                            ),
                            IconButton(
                              key: Key('builder_block_down_$index'),
                              icon: const Icon(
                                Icons.arrow_downward_rounded,
                                size: 16,
                              ),
                              tooltip: isEn ? 'Move down' : 'Nach unten',
                              color: secondaryText,
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                minWidth: 30,
                                minHeight: 30,
                              ),
                              onPressed:
                                  index < totalBlocks - 1 ? onMoveDown : null,
                            ),
                            IconButton(
                              key: Key('builder_block_dup_$index'),
                              icon: const Icon(
                                Icons.copy_outlined,
                                size: 16,
                              ),
                              tooltip: isEn ? 'Duplicate' : 'Duplizieren',
                              color: secondaryText,
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                minWidth: 30,
                                minHeight: 30,
                              ),
                              onPressed: onDuplicate,
                            ),
                            IconButton(
                              key: Key('builder_block_del_$index'),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 16,
                              ),
                              tooltip: isEn ? 'Delete' : 'Löschen',
                              color: AppColors.statusError(isDark: isDark),
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                minWidth: 30,
                                minHeight: 30,
                              ),
                              onPressed: onDelete,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
