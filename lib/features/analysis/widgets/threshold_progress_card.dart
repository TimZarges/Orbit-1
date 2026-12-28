/// Datei-Header: `lib/features/analysis/widgets/threshold_progress_card.dart`
/// Zweck: Karte für reale Schwellenwerte & Diagnostik im Analyse-Tab ohne erfundene
/// Fallback-Zahlen (`260 W`, `168 bpm`, `105 s`) und mit strikter `COLOR_SYSTEM_V1.md`-Treue
/// für Light & Dark Mode (kein Volt im Light Mode).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/analysis/widgets/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../diagnostics/providers/diagnostics_providers.dart';

/// Karte für Schwellenwerte und Diagnostik im Analyse-Tab.
///
/// Was: Zeigt die hinterlegten Schwellenwerte (Rad-FTP, Schwellen-HF, Schwimm-CSS)
/// sowie offene automatische Schwellenwert-Vorschläge und navigiert zur Diagnostik.
/// Warum: Zeigt gemäß Zero-Fake-Policy (`AGENTS.md` Regel 0 & 8.3) niemals erfundene
/// Platzhalterwerte an, wenn der Athlet noch keine Schwellenwerte eingetragen hat.
class ThresholdProgressCard extends ConsumerWidget {
  /// Optionale UID des betrachteten Athleten.
  final String? athleteId;

  /// Optional direkt übergebener FTP-Wert in Watt.
  final double? ftpW;

  /// Optional direkt übergebene Schwellen-Herzfrequenz in bpm.
  final double? thresholdHrBpm;

  /// Optional direkt übergebene Schwimm-CSS in Sekunden pro 100 m.
  final double? cssSecPer100m;

  /// Erstellt eine [ThresholdProgressCard].
  const ThresholdProgressCard({
    super.key,
    this.athleteId,
    this.ftpW,
    this.thresholdHrBpm,
    this.cssSecPer100m,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);

    final hasAthleteId = athleteId != null && athleteId!.trim().isNotEmpty;
    final effectiveAthleteId = hasAthleteId ? athleteId!.trim() : '';

    final proposalsAsync = hasAthleteId
        ? ref.watch(pendingProposalsProvider(effectiveAthleteId))
        : null;
    final historyAsync = hasAthleteId
        ? ref.watch(thresholdHistoryProvider(effectiveAthleteId))
        : null;

    final pendingCount = proposalsAsync?.asData?.value.length ?? 0;
    final historyList = historyAsync?.asData?.value;
    final latestHistory =
        (historyList != null && historyList.isNotEmpty) ? historyList.last : null;

    // Ausschließlich echte, positive Schwellenwerte verwenden (keine erfundenen Fallbacks!)
    final realFtp = (latestHistory?.ftpW != null && latestHistory!.ftpW! > 0)
        ? latestHistory.ftpW
        : ((ftpW != null && ftpW! > 0) ? ftpW : null);
    final realHr = (latestHistory?.thresholdHrBpm != null &&
            latestHistory!.thresholdHrBpm! > 0)
        ? latestHistory.thresholdHrBpm
        : ((thresholdHrBpm != null && thresholdHrBpm! > 0)
            ? thresholdHrBpm
            : null);
    final realCss = (latestHistory?.swimCssSecPer100m != null &&
            latestHistory!.swimCssSecPer100m! > 0)
        ? latestHistory.swimCssSecPer100m
        : ((cssSecPer100m != null && cssSecPer100m! > 0)
            ? cssSecPer100m
            : null);

    final hasAnyThreshold =
        realFtp != null || realHr != null || realCss != null;

    return InkWell(
      onTap: () {
        final route = hasAthleteId
            ? '/diagnostics?athleteId=$effectiveAthleteId'
            : '/diagnostics';
        context.push(route);
      },
      borderRadius: BorderRadius.circular(16),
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
                    Icon(Icons.tune_outlined, size: 20, color: accent),
                    const SizedBox(width: 8),
                    Text(
                      'Schwellenwerte & Diagnostik',
                      style: AppTypography.title.copyWith(color: primaryText),
                    ),
                  ],
                ),
                Icon(
                  Icons.chevron_right,
                  color: secondaryText,
                  size: 20,
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Ehrlicher Leerzustand, falls noch gar keine Schwellenwerte hinterlegt sind
            if (!hasAnyThreshold)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, size: 18, color: secondaryText),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Noch keine Schwellenwerte hinterlegt. Tippen, um reale Werte oder einen Feldtest einzutragen.',
                        style: AppTypography.bodySmall.copyWith(
                          color: secondaryText,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              // Schwellen-Grid mit realen Werten bzw. ehrlichem Gedankenstrich
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _ThresholdItem(
                    label: 'Rad FTP',
                    value: realFtp != null ? '${realFtp.round()} W' : '—',
                    icon: Icons.directions_bike,
                    color: AppColors.resolveSportColor('BIKE', isDark: isDark),
                    primaryTextColor: primaryText,
                    secondaryTextColor: secondaryText,
                  ),
                  _ThresholdItem(
                    label: 'Schwellen-HF',
                    value: realHr != null ? '${realHr.round()} bpm' : '—',
                    icon: Icons.favorite_border,
                    color: AppColors.channelHeartRate,
                    primaryTextColor: primaryText,
                    secondaryTextColor: secondaryText,
                  ),
                  _ThresholdItem(
                    label: 'Schwimm-CSS',
                    value: realCss != null ? _formatCss(realCss) : '—',
                    icon: Icons.pool,
                    color: AppColors.resolveSportColor('SWIM', isDark: isDark),
                    primaryTextColor: primaryText,
                    secondaryTextColor: secondaryText,
                  ),
                ],
              ),

            if (pendingCount > 0) ...[
              const SizedBox(height: 14),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: accent.withValues(alpha: isDark ? 0.55 : 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome, size: 16, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$pendingCount neuer Schwellenwert-Vorschlag verfügbar',
                        style: AppTypography.label.copyWith(
                          color: primaryText,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      'Prüfen',
                      style: AppTypography.label.copyWith(
                        color: accent,
                        fontWeight: FontWeight.bold,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (hasAnyThreshold) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.insights, size: 14, color: secondaryText),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Tippen für Details, Vorschläge und geführte Feldtests.',
                      style: AppTypography.label.copyWith(
                        color: secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Formatiert eine Schwimm-CSS in Sekunden pro 100 m als `m:ss /100m`.
  String _formatCss(double sec) {
    final totalSec = sec.round();
    final m = totalSec ~/ 60;
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s /100m';
  }
}

/// Einzelne Kennzahlen-Spalte innerhalb der [ThresholdProgressCard].
class _ThresholdItem extends StatelessWidget {
  /// Kurzbezeichnung des Schwellenwerts.
  final String label;

  /// Formatierter Zahlenwert oder `'—'`.
  final String value;

  /// Zugehöriges Sport-/Kanal-Icon.
  final IconData icon;

  /// Semantische Sport- oder Kanalfarbe.
  final Color color;

  /// Primäre Textfarbe.
  final Color primaryTextColor;

  /// Sekundäre Textfarbe.
  final Color secondaryTextColor;

  /// Erstellt ein [_ThresholdItem].
  const _ThresholdItem({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.primaryTextColor,
    required this.secondaryTextColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: AppTypography.label.copyWith(color: secondaryTextColor),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: AppTypography.title.copyWith(
            fontWeight: FontWeight.bold,
            color: primaryTextColor,
          ),
        ),
      ],
    );
  }
}
