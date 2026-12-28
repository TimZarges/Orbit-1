/// Datei-Header: `lib/features/activities/widgets/v2_lap_blocks_card.dart`
/// Zweck: Proportionale, gemittelte Block-Grafik für abgedrückte Runden (Laps)
/// aus `.FIT`-Dateien, optisch angelehnt an die Balkengrafik im Workout Builder:
/// - Breite proportional zur Rundendauer (oder Distanz)
/// - Höhe & Zonenfarbe (`Z1–Z7` nach `COLOR_SYSTEM_V1.md`) nach gemittelter Intensität
/// - Tipp auf einen Block zeigt alle gemittelten Rundenwerte (Dauer, Distanz,
///   Ø Puls, Ø Tempo, Ø Watt, Ø Kadenz).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/activities/widgets/`),
/// nutzt `RepaintBoundary` & `const`-Widgets (`AGENTS.md` Regel 10).
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../domain/v2_activity_analytics.dart';
import '../models/activity.dart';

/// Visualisiert abgedrückte Runden (`Activity.laps`) als proportionale, antippbare
/// gemittelte Intensitätsblöcke inkl. Runden-Detailanzeige.
class V2LapBlocksCard extends StatefulWidget {
  /// Liste der aufgezeichneten Runden / Laps aus der `.FIT`-Datei.
  final List<ActivityLapData> laps;

  /// Sportart (`RUN`, `BIKE`, `SWIM`, …) für passende Tempo- und Kadenz-Einheiten.
  final String sport;

  /// Optionale FTP in Watt zur präzisen Z1–Z7-Zuordnung bei Rad-Laps.
  final double? ftpWatts;

  /// Optionale LTHR in bpm zur präzisen Z1–Z5-Zuordnung bei HF-Laps.
  final double? lthrBpm;

  /// Optionale maximale Herzfrequenz in bpm als Fallback.
  final double? maxHrBpm;

  /// Optionale Schwellen-Pace beim Laufen in Sekunden pro Kilometer (s/km).
  final double? thresholdPaceSecPerKm;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Erstellt die [V2LapBlocksCard].
  const V2LapBlocksCard({
    super.key,
    required this.laps,
    required this.sport,
    this.ftpWatts,
    this.lthrBpm,
    this.maxHrBpm,
    this.thresholdPaceSecPerKm,
    this.languageCode = 'de',
  });

  @override
  State<V2LapBlocksCard> createState() => _V2LapBlocksCardState();
}

class _V2LapBlocksCardState extends State<V2LapBlocksCard> {
  int _selectedIndex = 0;

  bool get _isSwim =>
      widget.sport.toUpperCase() == 'SWIM' ||
      widget.sport.toUpperCase() == 'SWIMMING';

  /// Bestimmt die gemittelte Trainingszone (`1..7` oder `null` bei fehlenden Schwellenwerten)
  /// sowie die relative Balkenhöhe (`0.24..1.0`) einer einzelnen Runde.
  ///
  /// Fachliche Regel (Phase 03 Block 3.4):
  /// - Zonenfärbung erfolgt ausschließlich gegen echte Schwellenwerte (FTP, LTHR/%HFmax, Schwellen-Pace).
  /// - Fehlen passende Schwellenwerte, wird `zone: null` geliefert (neutrale Darstellung ohne geratene Zonen).
  ({int? zone, double heightFactor}) _resolveZoneAndHeight(
    ActivityLapData lap, {
    required double maxWatts,
    required double maxHr,
    required double fastestPace,
    required double slowestPace,
  }) {
    // 1. Leistung (ausschließlich mit echter FTP nach Coggan Z1–Z7)
    if (lap.avgWatts != null &&
        lap.avgWatts! > 0 &&
        widget.ftpWatts != null &&
        widget.ftpWatts! > 50) {
      final pct = lap.avgWatts! / widget.ftpWatts!;
      final zone = pct < 0.56
          ? 1
          : pct < 0.76
              ? 2
              : pct < 0.91
                  ? 3
                  : pct < 1.06
                      ? 4
                      : pct < 1.21
                          ? 5
                          : pct < 1.51
                              ? 6
                              : 7;
      return (zone: zone, heightFactor: (pct / 1.35).clamp(0.24, 1.0));
    }

    // 2. Herzfrequenz nach kanonischer ORBIT-Zonentabelle (`functions/src/metrics/zones.ts`):
    //    - LTHR: Z1 <85%, Z2 85–89%, Z3 90–94%, Z4 95–99%, Z5 ≥100%
    //    - %HFmax: Z1 <60%, Z2 60–69%, Z3 70–79%, Z4 80–89%, Z5 ≥90%
    if (lap.avgHr != null && lap.avgHr! > 0) {
      if (widget.lthrBpm != null && widget.lthrBpm! > 80) {
        final pct = lap.avgHr! / widget.lthrBpm!;
        final zone = pct < 0.85
            ? 1
            : pct < 0.90
                ? 2
                : pct < 0.95
                    ? 3
                    : pct < 1.00
                        ? 4
                        : 5;
        return (
          zone: zone,
          heightFactor: ((pct - 0.55) / 0.55).clamp(0.24, 1.0),
        );
      }
      if (widget.maxHrBpm != null && widget.maxHrBpm! > 100) {
        final pct = lap.avgHr! / widget.maxHrBpm!;
        final zone = pct < 0.60
            ? 1
            : pct < 0.70
                ? 2
                : pct < 0.80
                    ? 3
                    : pct < 0.90
                        ? 4
                        : 5;
        return (
          zone: zone,
          heightFactor: ((pct - 0.45) / 0.55).clamp(0.24, 1.0),
        );
      }
    }

    // 3. Lauf-Pace gegen echte Schwellen-Pace (lückenlose ORBIT-Bänder: <84%, 84–94%, 94–102%, 102–112%, ≥112%)
    if (lap.avgPaceSecPerKm != null &&
        lap.avgPaceSecPerKm! > 0 &&
        widget.thresholdPaceSecPerKm != null &&
        widget.thresholdPaceSecPerKm! > 0) {
      final speedRatio = widget.thresholdPaceSecPerKm! / lap.avgPaceSecPerKm!;
      final zone = speedRatio < 0.84
          ? 1
          : speedRatio < 0.94
              ? 2
              : speedRatio < 1.02
                  ? 3
                  : speedRatio < 1.12
                      ? 4
                      : 5;
      return (
        zone: zone,
        heightFactor: ((speedRatio - 0.60) / 0.65).clamp(0.24, 1.0),
      );
    }

    // 4. Keine passenden Schwellenwerte hinterlegt -> ehrliche neutrale Darstellung (`zone: null`)
    //    Höhe bildet nur die relative Ausprägung innerhalb der Einheit ab, ohne falsche Z1–Z5-Farben.
    if (lap.avgWatts != null && lap.avgWatts! > 0 && maxWatts > 0) {
      return (
        zone: null,
        heightFactor: (lap.avgWatts! / maxWatts).clamp(0.24, 1.0),
      );
    }
    if (lap.avgHr != null && lap.avgHr! > 0 && maxHr > 0) {
      return (
        zone: null,
        heightFactor: (lap.avgHr! / maxHr).clamp(0.24, 1.0),
      );
    }
    if (lap.avgPaceSecPerKm != null &&
        lap.avgPaceSecPerKm! > 0 &&
        slowestPace > fastestPace) {
      final norm = (slowestPace - lap.avgPaceSecPerKm!) /
          (slowestPace - fastestPace);
      return (zone: null, heightFactor: (0.28 + norm * 0.72).clamp(0.24, 1.0));
    }

    return (zone: null, heightFactor: 0.45);
  }

  /// Formatiert Sekunden pro km (oder pro 100 m beim Schwimmen) als `mm:ss`.
  String _formatPace(double? paceSecPerKm) {
    if (paceSecPerKm == null || paceSecPerKm <= 0) return '–';
    final effective = _isSwim ? paceSecPerKm / 10.0 : paceSecPerKm;
    final totalSec = effective.round();
    final min = totalSec ~/ 60;
    final sec = totalSec % 60;
    return '$min:${sec.toString().padLeft(2, '0')} ${_isSwim ? 'min/100m' : 'min/km'}';
  }

  @override
  Widget build(BuildContext context) {
    if (widget.laps.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = widget.languageCode == 'en';
    final accent = AppColors.primaryAccent(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    final safeIndex = _selectedIndex.clamp(0, widget.laps.length - 1);
    final selectedLap = widget.laps[safeIndex];

    // Referenzwerte für Fallback-Skalierung berechnen
    double maxWatts = 0;
    double maxHr = 0;
    double fastestPace = double.infinity;
    double slowestPace = 0;
    double totalWeight = 0;
    for (final lap in widget.laps) {
      if ((lap.avgWatts ?? 0) > maxWatts) maxWatts = lap.avgWatts!;
      if ((lap.avgHr ?? 0) > maxHr) maxHr = lap.avgHr!;
      if (lap.avgPaceSecPerKm != null && lap.avgPaceSecPerKm! > 0) {
        if (lap.avgPaceSecPerKm! < fastestPace) {
          fastestPace = lap.avgPaceSecPerKm!;
        }
        if (lap.avgPaceSecPerKm! > slowestPace) {
          slowestPace = lap.avgPaceSecPerKm!;
        }
      }
      totalWeight += lap.durationSec > 0
          ? lap.durationSec.toDouble()
          : math.max(lap.distanceM, 1.0);
    }
    if (totalWeight <= 0) totalWeight = widget.laps.length.toDouble();

    final cadenceUnit = _isSwim
        ? 'spm'
        : (widget.sport.toUpperCase() == 'RUN' ? 'spm' : 'rpm');

    return Container(
      key: const Key('v2_lap_blocks_card'),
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
              Icon(Icons.bar_chart_rounded, size: 18, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isEn
                      ? 'Recorded Laps (${widget.laps.length})'
                      : 'Abgedrückte Runden (${widget.laps.length})',
                  style: AppTypography.title.copyWith(
                    fontSize: 15,
                    color: primaryText,
                  ),
                ),
              ),
              Text(
                isEn ? 'Tap block for details' : 'Block antippen',
                style: TextStyle(fontSize: 11.5, color: secondaryText),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Proportionale Runden-Balkengrafik (analog Workout Builder)
          RepaintBoundary(
            child: Container(
              key: const Key('v2_lap_blocks_chart'),
              height: 116,
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final totalW = constraints.maxWidth;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (int i = 0; i < widget.laps.length; i++)
                        Builder(
                          builder: (context) {
                            final lap = widget.laps[i];
                            final weight = lap.durationSec > 0
                                ? lap.durationSec.toDouble()
                                : math.max(lap.distanceM, 1.0);
                            final frac = (weight / totalWeight).clamp(0.03, 1.0);
                            final barW = math.max(10.0, totalW * frac - 2);
                            final resolved = _resolveZoneAndHeight(
                              lap,
                              maxWatts: maxWatts,
                              maxHr: maxHr,
                              fastestPace: fastestPace,
                              slowestPace: slowestPace,
                            );
                            final zoneColor = resolved.zone != null
                                ? AppColors.zoneColor(
                                    resolved.zone!,
                                    isDark: isDark,
                                  )
                                : secondaryText;
                            final isSelected = i == safeIndex;

                            return Expanded(
                              flex: math.max(1, weight.round()),
                              child: GestureDetector(
                                key: Key('v2_lap_block_$i'),
                                onTap: () => setState(() => _selectedIndex = i),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 1),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 160),
                                        height: 74 * resolved.heightFactor,
                                        decoration: BoxDecoration(
                                          color: zoneColor.withValues(
                                            alpha: isSelected ? 1.0 : 0.72,
                                          ),
                                          borderRadius:
                                              const BorderRadius.vertical(
                                            top: Radius.circular(5),
                                          ),
                                          border: isSelected
                                              ? Border.all(
                                                  color: accent,
                                                  width: 2,
                                                )
                                              : null,
                                        ),
                                        alignment: Alignment.topCenter,
                                        child: barW >= 24 && resolved.zone != null
                                            ? Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 3,
                                                ),
                                                child: Text(
                                                  'Z${resolved.zone}',
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              )
                                            : null,
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'L${lap.lapIndex}',
                                        maxLines: 1,
                                        overflow: TextOverflow.clip,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: isSelected
                                              ? FontWeight.w800
                                              : FontWeight.w500,
                                          color: isSelected
                                              ? accent
                                              : secondaryText,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  );
                },
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Gemittelte Rundenwerte der ausgewählten Runde
          Container(
            key: const Key('v2_lap_selected_details'),
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isEn
                      ? 'Lap ${selectedLap.lapIndex} — Averaged Metrics'
                      : 'Runde ${selectedLap.lapIndex} — Gemittelte Werte',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  children: [
                    _LapMetricChip(
                      label: isEn ? 'Duration' : 'Dauer',
                      value: V2ActivityAnalytics.formatDuration(
                        selectedLap.durationSec.toDouble(),
                      ),
                      primaryText: primaryText,
                      secondaryText: secondaryText,
                    ),
                    if (selectedLap.distanceM > 0)
                      _LapMetricChip(
                        label: isEn ? 'Distance' : 'Distanz',
                        value: selectedLap.distanceM >= 1000
                            ? '${(selectedLap.distanceM / 1000).toStringAsFixed(2)} km'
                            : '${selectedLap.distanceM.round()} m',
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                      ),
                    if (selectedLap.avgHr != null && selectedLap.avgHr! > 0)
                      _LapMetricChip(
                        label: isEn ? 'Avg HR' : 'Ø Puls',
                        value: '${selectedLap.avgHr!.round()} bpm',
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                      ),
                    if (selectedLap.avgPaceSecPerKm != null &&
                        selectedLap.avgPaceSecPerKm! > 0)
                      _LapMetricChip(
                        label: isEn ? 'Avg Pace' : 'Ø Tempo',
                        value: _formatPace(selectedLap.avgPaceSecPerKm),
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                      ),
                    if (selectedLap.avgWatts != null &&
                        selectedLap.avgWatts! > 0)
                      _LapMetricChip(
                        label: isEn ? 'Avg Power' : 'Ø Watt',
                        value: '${selectedLap.avgWatts!.round()} W',
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                      ),
                    if (selectedLap.avgCadence != null &&
                        selectedLap.avgCadence! > 0)
                      _LapMetricChip(
                        label: isEn ? 'Avg Cadence' : 'Ø Kadenz',
                        value:
                            '${selectedLap.avgCadence!.round()} $cadenceUnit',
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Kompaktes Kennzahl-Paar für die ausgewählte Runde.
class _LapMetricChip extends StatelessWidget {
  final String label;
  final String value;
  final Color primaryText;
  final Color secondaryText;

  const _LapMetricChip({
    required this.label,
    required this.value,
    required this.primaryText,
    required this.secondaryText,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11.5, color: secondaryText),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: primaryText,
          ),
        ),
      ],
    );
  }
}
