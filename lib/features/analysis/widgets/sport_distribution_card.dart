/// Datei-Header: `lib/features/analysis/widgets/sport_distribution_card.dart`
/// Zweck: Karte für die Sportarten-Verteilung (horizontaler Stapelbalken + Detailzeilen)
/// mit strikter `COLOR_SYSTEM_V1.md`-Farbtreue für Light & Dark Mode.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/analysis/widgets/`).
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/sport_distribution.dart';

/// Karte für die Sportarten-Verteilung (horizontaler Balken statt Torte).
///
/// Was: Visualisiert Zeitanteile und Prozentwerte aller trainierten Sportarten.
/// Warum: Verwendet `AppColors.resolveSportColor(sport, isDark: isDark)` für
/// markenunabhängige Sportarten-Tokens sowie dynamische Light-/Dark-Flächen.
class SportDistributionCard extends StatelessWidget {
  /// Aggregierte Sportartenverteilung für den aktuellen Analysezeitraum.
  final SportDistributionSummary summary;

  /// Erstellt eine [SportDistributionCard].
  const SportDistributionCard({
    super.key,
    required this.summary,
  });

  @override
  Widget build(BuildContext context) {
    if (summary.items.isEmpty) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);

    return Semantics(
      container: true,
      label:
          'Sportarten-Verteilung: ${summary.items.map((i) => '${i.labelDe}: ${i.formattedDuration} (${i.percent.round()} %)').join(', ')}',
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
              children: [
                Icon(Icons.pie_chart_outline, size: 20, color: accent),
                const SizedBox(width: 8),
                Text(
                  'Sportverteilung',
                  style: AppTypography.title.copyWith(color: primaryText),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Horizontaler Stapelbalken
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                height: 16,
                child: Row(
                  children: summary.items.map((item) {
                    final sColor =
                        AppColors.resolveSportColor(item.sport, isDark: isDark);
                    return Flexible(
                      flex: (item.percent * 10).round().clamp(1, 1000),
                      child: Container(
                        color: sColor,
                        margin: const EdgeInsets.symmetric(horizontal: 0.5),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Legende und Detail-Zeilen
            Column(
              children: summary.items.map((item) {
                final sColor =
                    AppColors.resolveSportColor(item.sport, isDark: isDark);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      // Icon mit Farbkreis
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: sColor.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(item.icon, size: 16, color: sColor),
                      ),
                      const SizedBox(width: 10),

                      // Sportart-Name
                      Expanded(
                        child: Text(
                          item.labelDe,
                          style: AppTypography.bodySmall.copyWith(
                            fontWeight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                      ),

                      // Dauer
                      Text(
                        item.formattedDuration,
                        style: AppTypography.bodySmall.copyWith(
                          color: secondaryText,
                        ),
                      ),
                      const SizedBox(width: 12),

                      // Prozent
                      SizedBox(
                        width: 44,
                        child: Text(
                          '${item.percent.round()} %',
                          textAlign: TextAlign.end,
                          style: AppTypography.bodySmall.copyWith(
                            fontWeight: FontWeight.bold,
                            color: primaryText,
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
}
