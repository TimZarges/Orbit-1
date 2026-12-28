/// Datei-Header: `lib/features/analysis/widgets/zone_distribution_card.dart`
/// Zweck: Karte für die Intensitätszonen-Verteilung (`Z1` bis `Z7`) im Analyse-Tab
/// mit dynamischen `COLOR_SYSTEM_V1.md`-Tokens für Light & Dark Mode.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/analysis/widgets/`).
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/zone_distribution.dart';

/// Karte für die Intensitätszonen-Verteilung (`Z1` bis `Z7`).
///
/// Was: Zeigt einen gestapelten Überblicksbalken sowie Dauer und Prozentanteil je Zone.
/// Warum: Verwendet `AppColors.zoneColor(zoneIndex, isDark: isDark)` und dynamische
/// Karten-/Text-Tokens, damit Kontrast und Farbharmonie im Light & Dark Mode gewahrt bleiben.
class ZoneDistributionCard extends StatelessWidget {
  /// Aggregierte Zonenverteilung für den gewählten Zeitraum.
  final ZoneDistributionSummary summary;

  /// Erstellt eine [ZoneDistributionCard].
  const ZoneDistributionCard({
    super.key,
    required this.summary,
  });

  @override
  Widget build(BuildContext context) {
    if (summary.zones.isEmpty || summary.totalDurationSec <= 0) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);

    return Semantics(
      container: true,
      label:
          'Zonenverteilung: ${summary.zones.map((z) => '${z.zoneLabel} ${z.nameDe}: ${z.percent.round()} %').join(', ')}',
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
                    Icon(Icons.bar_chart, size: 20, color: accent),
                    const SizedBox(width: 8),
                    Text(
                      'Zonenverteilung',
                      style: AppTypography.title.copyWith(color: primaryText),
                    ),
                  ],
                ),
                Text(
                  'Gesamt ${_formatTotal(summary.totalDurationSec)}',
                  style: AppTypography.label.copyWith(color: secondaryText),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Gestapelte Zonenübersicht oben
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                height: 12,
                child: Row(
                  children: summary.zones.map((zone) {
                    if (zone.percent <= 0) return const SizedBox.shrink();
                    final zColor =
                        AppColors.zoneColor(zone.zoneIndex, isDark: isDark);
                    return Flexible(
                      flex: (zone.percent * 10).round().clamp(1, 1000),
                      child: Container(
                        color: zColor,
                        margin: const EdgeInsets.symmetric(horizontal: 0.5),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Detailzeilen je Zone
            Column(
              children: summary.zones.map((zone) {
                final zColor =
                    AppColors.zoneColor(zone.zoneIndex, isDark: isDark);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      // Zonenkürzel (Z1..Z7) mit semantischer Zonenfarbe
                      Container(
                        width: 32,
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: zColor.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: zColor),
                        ),
                        child: Text(
                          zone.zoneLabel,
                          style: AppTypography.label.copyWith(
                            fontWeight: FontWeight.bold,
                            color: primaryText,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),

                      // Zonenname
                      SizedBox(
                        width: 90,
                        child: Text(
                          zone.nameDe,
                          style: AppTypography.label.copyWith(
                            color: primaryText,
                            fontWeight: FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),

                      // Prozent-Balken
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final w = constraints.maxWidth;
                            final barW =
                                (w * (zone.percent / 100)).clamp(0.0, w);
                            return Stack(
                              children: [
                                Container(
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: subtleBg,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                if (barW > 0)
                                  Container(
                                    height: 8,
                                    width: barW,
                                    decoration: BoxDecoration(
                                      color: zColor,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 12),

                      // Dauer & Prozent
                      SizedBox(
                        width: 74,
                        child: Text(
                          '${zone.formattedDuration} (${zone.percent.round()}%)',
                          textAlign: TextAlign.end,
                          style: AppTypography.label.copyWith(
                            color: secondaryText,
                            fontWeight: FontWeight.w600,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  /// Formatiert die Gesamtdauer in Sekunden kompakt als `Xh Ym` bzw. `Ym`.
  String _formatTotal(double sec) {
    final h = (sec / 3600).floor();
    final m = ((sec % 3600) / 60).round();
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }
}
