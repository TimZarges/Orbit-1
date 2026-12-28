/// Datei-Header: `lib/features/analysis/widgets/personal_records_card.dart`
/// Zweck: Interaktive Bestleistungen-Karte (PR-Datenbank) mit logarithmischer
/// Power-Duration-Kurve und Sportarten-Umschalter (Rad, Lauf, Schwimmen)
/// strikt nach `docs/design/COLOR_SYSTEM_V1.md` (Light & Dark Mode, WCAG ≥ 4,5:1).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/analysis/widgets/`).
library;

import 'dart:math';
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/personal_record.dart';

/// Interaktive PR-Datenbank mit Power- & Pace-Duration-Kurven (Light & Dark Mode).
///
/// Was: Stellt Rad-, Lauf- und Schwimm-Bestleistungen inkl. Zeitfilter (Allzeit,
/// Jahr, 90 Tage) und logarithmischer Power-Duration-Kurve dar.
/// Warum: Vereinheitlicht die Darstellung strikt auf `COLOR_SYSTEM_V1.md` ohne
/// Volt auf hellem Hintergrund und mit vollem Kontrast in beiden Themes.
class PersonalRecordsCard extends StatefulWidget {
  /// Optionale Bestleistungs-Zusammenfassung (Fallback: Demo-Datensatz).
  final PersonalRecordsSummary? summary;

  /// Erstellt eine [PersonalRecordsCard].
  const PersonalRecordsCard({
    super.key,
    this.summary,
  });

  @override
  State<PersonalRecordsCard> createState() => _PersonalRecordsCardState();
}

/// Zustandsklasse für Sportarten- und Zeitraumauswahl der PR-Datenbank.
class _PersonalRecordsCardState extends State<PersonalRecordsCard> {
  PRSport _selectedSport = PRSport.bike;
  PRTimeframe _selectedTimeframe = PRTimeframe.allTime;
  late final PersonalRecordsSummary _summary;

  @override
  void initState() {
    super.initState();
    _summary = widget.summary ?? PersonalRecordsSummary.demo();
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
    final onAccent = isDark ? AppColors.navy : AppColors.white;

    return Container(
      key: const Key('personal_records_card'),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header mit Titel und Trophäen-Icon
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: Icon(
                  Icons.emoji_events,
                  color: accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bestleistungen',
                      style: AppTypography.title.copyWith(
                        color: primaryText,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'PR-Übersicht',
                      style: AppTypography.label.copyWith(
                        color: secondaryText,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              // Zeitfilter-Chips
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: PRTimeframe.values.map((tf) {
                    final isSelected = _selectedTimeframe == tf;
                    final displayLabel =
                        tf == PRTimeframe.last90Days ? '90 Tage' : tf.label;
                    return InkWell(
                      key: Key('pr_timeframe_${tf.name}'),
                      onTap: () => setState(() => _selectedTimeframe = tf),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected ? accent : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          displayLabel,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: isSelected ? onAccent : secondaryText,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Sportarten-Umschalter
          Row(
            children: PRSport.values.map((sport) {
              final isSelected = _selectedSport == sport;
              final icon = sport == PRSport.bike
                  ? Icons.directions_bike
                  : sport == PRSport.run
                      ? Icons.directions_run
                      : Icons.pool;

              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: InkWell(
                    key: Key('pr_sport_${sport.name}'),
                    onTap: () => setState(() => _selectedSport = sport),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? accent.withValues(alpha: 0.14)
                            : subtleBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSelected ? accent : borderColor,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            icon,
                            size: 16,
                            color: isSelected ? accent : secondaryText,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            sport.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.w500,
                              color: isSelected ? accent : secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          // Inhalt je nach Sportart
          if (_selectedSport == PRSport.bike) ...[
            _buildBikeSection(isDark: isDark),
          ] else if (_selectedSport == PRSport.run) ...[
            _buildRunSection(isDark: isDark),
          ] else ...[
            _buildSwimSection(isDark: isDark),
          ],
        ],
      ),
    );
  }

  /// Baut die Rad-Sektion inkl. logarithmischer Power-Duration-Kurve.
  Widget _buildBikeSection({required bool isDark}) {
    final prs = _summary.getBike(_selectedTimeframe);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final sportColor = AppColors.resolveSportColor('BIKE', isDark: isDark);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Power-Duration-Kurven-Vorschau
        Container(
          height: 132,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: subtleBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Power-Duration-Kurve (${_selectedTimeframe.label})',
                    style: AppTypography.label.copyWith(
                      color: primaryText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '5s..180m',
                    style: AppTypography.label.copyWith(
                      color: accent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _BikeCurvePainter(
                      prs: prs,
                      curveColor: accent,
                      gridColor: borderColor,
                      dotBorderColor: subtleBg,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Grid aller Stützpunkte
        GridView.builder(
          key: const Key('pr_bike_grid'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            childAspectRatio: 2.3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          itemCount: prs.length,
          itemBuilder: (context, index) {
            final pr = prs[index];
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: sportColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          pr.durationLabel,
                          style: TextStyle(
                            color: sportColor,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        pr.formattedDate,
                        style: TextStyle(
                          color: secondaryText,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${pr.watts.round()} W',
                        style: TextStyle(
                          color: primaryText,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '${pr.wattsPerKg.toStringAsFixed(1)} W/kg',
                        style: TextStyle(
                          color: accent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  /// Baut die Lauf-Bestleistungen-Kacheln.
  Widget _buildRunSection({required bool isDark}) {
    final prs = _summary.getRun(_selectedTimeframe);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final sportColor = AppColors.resolveSportColor('RUN', isDark: isDark);

    return GridView.builder(
      key: const Key('pr_run_grid'),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 2.3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: prs.length,
      itemBuilder: (context, index) {
        final pr = prs[index];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: subtleBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: sportColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      pr.distanceLabel,
                      style: TextStyle(
                        color: sportColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    pr.formattedDate,
                    style: TextStyle(
                      color: secondaryText,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    pr.formattedTime,
                    style: TextStyle(
                      color: primaryText,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    pr.formattedPace,
                    style: TextStyle(
                      color: accent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  /// Baut die Schwimm-Bestleistungen-Kacheln.
  Widget _buildSwimSection({required bool isDark}) {
    final prs = _summary.getSwim(_selectedTimeframe);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final sportColor = AppColors.resolveSportColor('SWIM', isDark: isDark);

    return GridView.builder(
      key: const Key('pr_swim_grid'),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 2.3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: prs.length,
      itemBuilder: (context, index) {
        final pr = prs[index];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: subtleBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: sportColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      pr.distanceLabel,
                      style: TextStyle(
                        color: sportColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    pr.formattedDate,
                    style: TextStyle(
                      color: secondaryText,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    pr.formattedTime,
                    style: TextStyle(
                      color: primaryText,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    pr.formattedPace,
                    style: TextStyle(
                      color: accent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// CustomPainter für eine saubere logarithmische Power-Duration-Kurve (Light & Dark Mode).
class _BikeCurvePainter extends CustomPainter {
  /// Stützpunkte der Rad-Bestleistungen.
  final List<BikePR> prs;

  /// Farbe der Hauptkurve (`primaryAccent`).
  final Color curveColor;

  /// Farbe der horizontalen Hilfslinien.
  final Color gridColor;

  /// Kontrast-Umrandung der Datenpunkte.
  final Color dotBorderColor;

  /// Erstellt den [_BikeCurvePainter].
  _BikeCurvePainter({
    required this.prs,
    required this.curveColor,
    required this.gridColor,
    required this.dotBorderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (prs.length < 2) return;

    final maxW = prs.map((p) => p.watts).reduce(max);
    final minW = prs.map((p) => p.watts).reduce(min);

    // Logarithmische X-Skala (5s bis 10800s)
    final logMin = log(5.0);
    final logMax = log(10800.0);
    final logRange = logMax - logMin;

    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.7)
      ..strokeWidth = 1.0;

    // Horizontale Hilfslinien
    for (int i = 1; i <= 3; i++) {
      final y = size.height * (i / 4);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final path = Path();
    final points = <Offset>[];

    for (int i = 0; i < prs.length; i++) {
      final pr = prs[i];
      final logVal = log(pr.durationSec.toDouble());
      final x = ((logVal - logMin) / logRange) * size.width;
      final y = size.height -
          ((pr.watts - minW * 0.8) / (maxW * 1.05 - minW * 0.8)) * size.height;
      final offset =
          Offset(x.clamp(0.0, size.width), y.clamp(0.0, size.height));
      points.add(offset);

      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }

    // Theme-konformen Kurvenpfad zeichnen (Navy im Light Mode, Volt im Dark Mode)
    final curvePaint = Paint()
      ..color = curveColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, curvePaint);

    // Datenpunkte auf der Kurve
    final dotPaint = Paint()
      ..color = curveColor
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = dotBorderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    for (final pt in points) {
      canvas.drawCircle(pt, 3.5, dotPaint);
      canvas.drawCircle(pt, 3.5, borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _BikeCurvePainter oldDelegate) =>
      oldDelegate.prs != prs ||
      oldDelegate.curveColor != curveColor ||
      oldDelegate.gridColor != gridColor;
}
