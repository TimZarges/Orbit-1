/// Datei-Header: `lib/features/activities/widgets/v2_one_hz_charts_widget.dart`
/// Zweck: Performante 1-Hz-Telemetrie-Charts (Herzfrequenz, Pace/GAP invertiert,
/// Leistung, Höhe, Kadenz) für ORBIT V2.0.0 Phase 2.4 mit `RepaintBoundary`,
/// LTTB-Downsampling und strikter `COLOR_SYSTEM_V1.md`-Konformität (Light & Dark Mode).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/activities/widgets/`).
library;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../domain/lttb_downsampler.dart';
import '../domain/v2_activity_analytics.dart';
import '../models/activity_stream.dart';

/// Auswählbarer 1-Hz-Telemetrie-Kanal im V2-Detail-Cockpit.
enum V2ChartChannel {
  /// Herzfrequenz in bpm.
  heartRate,

  /// Pace (und optional GAP nach Minetti 2002) invertiert in min/km bzw. min/100m.
  paceGap,

  /// Leistung in Watt.
  power,

  /// Höhe über Meeresspiegel in Metern.
  altitude,

  /// Tritt- oder Schrittfrequenz (rpm / spm).
  cadence,
}

/// Performanter 1-Hz-Telemetrie-Chart mit Kanalauswahl und invertierter Pace-/GAP-Darstellung.
///
/// Was: Visualisiert die realen 1-Hz-Datenpunkte (per LTTB auf max. 280 Punkte je
/// Viewport geglättet) für HF, Pace/GAP, Watt, Höhe und Kadenz.
/// Warum: Vermeidet UI-Ruckler auch bei mehrstündigen Einheiten durch `RepaintBoundary`,
/// stellt schnelle Pace sportwissenschaftlich korrekt OBEN (`-paceMin`) dar, klemmt
/// Geh-/Wende-Ausreißer und deaktiviert nicht aufgezeichnete Kanäle ehrlich.
class V2OneHzChartsWidget extends StatefulWidget {
  /// Vollständiger 1-Hz-Telemetrie-Stream der Aktivität.
  final ActivityStream stream;

  /// Optionales GAP-Ergebnis (Minetti 2002); `null`, falls kein Höhen-Stream vorliegt.
  final V2GapMinettiResult? gapResult;

  /// Sportart (`RUN`, `BIKE`, `SWIM`, `OTHER`) zur passenden Einheitenwahl.
  final String sport;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Optionaler Callback beim Fahren/Tippen über die 1-Hz-Kurve (für synchrones GPX-Scrubbing).
  final ValueChanged<ActivityStreamPoint?>? onScrubPointChanged;

  /// Erstellt das [V2OneHzChartsWidget].
  const V2OneHzChartsWidget({
    super.key,
    required this.stream,
    required this.gapResult,
    required this.sport,
    required this.languageCode,
    this.onScrubPointChanged,
  });

  @override
  State<V2OneHzChartsWidget> createState() => _V2OneHzChartsWidgetState();
}

/// Zustandsklasse für den ausgewählten 1-Hz-Kanal und das Downsampling-/Spot-Caching.
class _V2OneHzChartsWidgetState extends State<V2OneHzChartsWidget> {
  /// Aktuell ausgewählter Telemetrie-Kanal.
  late V2ChartChannel _selectedChannel;

  /// LTTB-geglättete Stützpunkte des 1-Hz-Streams.
  late List<ActivityStreamPoint> _downsampled;

  /// Schneller Lookup `timeSec -> Array-Index` im Original-Stream für exaktes GAP-Mapping.
  late Map<int, int> _timeSecToStreamIndex;

  /// Zwischengespeicherte Primär-Spots zur Vermeidung von Re-Allokationen in `build()`.
  late List<FlSpot> _cachedPrimarySpots;

  /// Zwischengespeicherte GAP-Overlay-Spots (Minetti 2002).
  late List<FlSpot> _cachedGapSpots;

  /// Gibt an, ob es sich um eine Schwimm-Aktivität handelt (`min/100m` statt `min/km`).
  bool get _isSwim {
    final upper = widget.sport.toUpperCase();
    return upper == 'SWIM' || upper == 'SWIMMING';
  }

  @override
  void initState() {
    super.initState();
    // Initiales Downsampling und Spot-Cache aufbauen
    _rebuildDownsampledCache();
    _selectedChannel = _initialChannel();
    _rebuildSpotCaches();
  }

  @override
  void didUpdateWidget(covariant V2OneHzChartsWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Caches nur bei tatsächlicher Datenänderung neu berechnen
    final streamChanged = oldWidget.stream != widget.stream;
    final gapChanged = oldWidget.gapResult != widget.gapResult;
    final sportChanged = oldWidget.sport != widget.sport;
    if (streamChanged) {
      _rebuildDownsampledCache();
      if (!_hasChannelData(_selectedChannel)) {
        _selectedChannel = _initialChannel();
      }
    }
    if (streamChanged || gapChanged || sportChanged) {
      _rebuildSpotCaches();
    }
  }

  /// Erstellt LTTB-Downsampling sowie die Zuordnung `timeSec -> Array-Index` für exaktes GAP-Mapping.
  void _rebuildDownsampledCache() {
    final points = widget.stream.points;
    _downsampled = LttbDownsampler.downsample(points, 280);
    _timeSecToStreamIndex = {
      for (int i = 0; i < points.length; i++) points[i].timeSec: i,
    };
  }

  /// Berechnet die Chart-Spots einmalig bei Stream-, Kanal- oder GAP-Änderung.
  void _rebuildSpotCaches() {
    _cachedPrimarySpots = _extractPrimarySpots();
    _cachedGapSpots = _extractGapOverlaySpots();
  }

  /// Wählt den aussagekräftigsten verfügbaren Startkanal.
  V2ChartChannel _initialChannel() {
    if (widget.stream.hasHr) return V2ChartChannel.heartRate;
    if (widget.stream.hasPower) return V2ChartChannel.power;
    if (widget.stream.hasSpeed) return V2ChartChannel.paceGap;
    if (widget.stream.hasAltitude) return V2ChartChannel.altitude;
    if (widget.stream.hasCadence) return V2ChartChannel.cadence;
    return V2ChartChannel.heartRate;
  }

  /// Prüft, ob der gegebene Kanal im 1-Hz-Stream reale Werte besitzt.
  bool _hasChannelData(V2ChartChannel channel) {
    switch (channel) {
      case V2ChartChannel.heartRate:
        return widget.stream.hasHr;
      case V2ChartChannel.paceGap:
        return widget.stream.hasSpeed;
      case V2ChartChannel.power:
        return widget.stream.hasPower;
      case V2ChartChannel.altitude:
        return widget.stream.hasAltitude;
      case V2ChartChannel.cadence:
        return widget.stream.hasCadence;
    }
  }

  /// Liefert den lokalisierten Kanalnamen.
  String _channelLabel(V2ChartChannel channel, {required bool isEn}) {
    switch (channel) {
      case V2ChartChannel.heartRate:
        return isEn ? 'Heart Rate' : 'Puls';
      case V2ChartChannel.paceGap:
        return (!_isSwim && widget.gapResult != null) ? 'Pace / GAP' : 'Pace';
      case V2ChartChannel.power:
        return isEn ? 'Power (W)' : 'Leistung (W)';
      case V2ChartChannel.altitude:
        return isEn ? 'Altitude' : 'Höhe';
      case V2ChartChannel.cadence:
        return isEn ? 'Cadence' : 'Kadenz';
    }
  }

  /// Liefert die zugehörige, kontrastgeprüfte Telemetrie-Kanalfarbe für Light & Dark.
  Color _channelColor(V2ChartChannel channel, {required bool isDark}) {
    switch (channel) {
      case V2ChartChannel.heartRate:
        return AppColors.channelHeartRate;
      case V2ChartChannel.paceGap:
        return _isSwim ? AppColors.channelSwimPace : AppColors.channelPace;
      case V2ChartChannel.power:
        return AppColors.channelPowerFor(isDark: isDark);
      case V2ChartChannel.altitude:
        return AppColors.channelAltitude;
      case V2ChartChannel.cadence:
        return AppColors.channelCadence;
    }
  }

  /// Liefert die passende Einheit für den Kanal (`min/100m` für Schwimmen, `min/km` für Lauf/Rad).
  String _channelUnit(V2ChartChannel channel) {
    switch (channel) {
      case V2ChartChannel.heartRate:
        return 'bpm';
      case V2ChartChannel.paceGap:
        return _isSwim ? 'min/100m' : 'min/km';
      case V2ChartChannel.power:
        return 'W';
      case V2ChartChannel.altitude:
        return 'm';
      case V2ChartChannel.cadence:
        return widget.sport.toUpperCase() == 'BIKE' ? 'rpm' : 'spm';
    }
  }

  /// Formatiert einen Minuten-Pacewert (`value.abs()`) präzise als `mm:ss`.
  ///
  /// Beispiel: `-3.5` -> `'3:30'`, `-6.5` -> `'6:30'`.
  String _formatPaceMmSs(double paceMinutes) {
    final totalSeconds = (paceMinutes.abs() * 60.0).round();
    final mm = totalSeconds ~/ 60;
    final ss = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  /// Extrahiert die primären `(x = Minuten, y = Wert)`-Spots für den aktiven Kanal.
  ///
  /// Für Pace wird `-paceMin` gespeichert, damit schnelle Paces (z. B. `3:30/km` -> `-3.5`)
  /// OBEN und langsame Paces (`6:30/km` -> `-6.5`) UNTEN erscheinen. Geh-Ausreißer werden
  /// bei `10.0 min/km` (bzw. `4.5 min/100m` für `SWIM`) geklemmt.
  List<FlSpot> _extractPrimarySpots() {
    final spots = <FlSpot>[];
    final isSwim = _isSwim;
    final minSpeedMps = isSwim ? 0.15 : 0.25;
    final distBaseMeters = isSwim ? 100.0 : 1000.0;
    final minPaceCap = isSwim ? 0.4 : 1.5;
    final maxPaceCap = isSwim ? 4.5 : 10.0;

    for (final pt in _downsampled) {
      final xMin = pt.timeSec / 60.0;
      double? y;
      switch (_selectedChannel) {
        case V2ChartChannel.heartRate:
          if (pt.hr != null && pt.hr! > 0) y = pt.hr;
          break;
        case V2ChartChannel.paceGap:
          if (pt.speedMps != null && pt.speedMps! >= minSpeedMps) {
            final rawPaceMin = (distBaseMeters / pt.speedMps!) / 60.0;
            final clampedPaceMin = rawPaceMin.clamp(minPaceCap, maxPaceCap);
            // Negatives Vorzeichen invertiert die Y-Achse (schnell = oben, langsam = unten)
            y = -clampedPaceMin;
          }
          break;
        case V2ChartChannel.power:
          if (pt.power != null && pt.power! >= 0) y = pt.power;
          break;
        case V2ChartChannel.altitude:
          y = pt.altitudeM;
          break;
        case V2ChartChannel.cadence:
          if (pt.cadence != null && pt.cadence! > 0) y = pt.cadence;
          break;
      }
      if (y != null && y.isFinite) {
        spots.add(FlSpot(xMin, y));
      }
    }
    return spots;
  }

  /// Extrahiert optionale 1-Hz-GAP-Spots (Minetti 2002) invertiert (`-gapMin`) für das Pace-Overlay.
  ///
  /// Nutzt den exakten Stream-Array-Index statt `pt.timeSec`, sodass auch Pausen oder
  /// abweichende Abtastraten exakt zugeordnet werden.
  List<FlSpot> _extractGapOverlaySpots() {
    if (_selectedChannel != V2ChartChannel.paceGap ||
        _isSwim ||
        widget.gapResult == null) {
      return const [];
    }
    final gapSeries = widget.gapResult!.gapPaceSeriesSecPerKm;
    final spots = <FlSpot>[];
    for (final pt in _downsampled) {
      final idx = _timeSecToStreamIndex[pt.timeSec];
      if (idx != null && idx >= 0 && idx < gapSeries.length) {
        final gapSec = gapSeries[idx];
        if (gapSec != null && gapSec.isFinite && gapSec > 0) {
          final clampedGapMin = (gapSec / 60.0).clamp(1.5, 10.0);
          spots.add(FlSpot(pt.timeSec / 60.0, -clampedGapMin));
        }
      }
    }
    return spots;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = widget.languageCode == 'en';
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);

    final primarySpots = _cachedPrimarySpots;
    final gapSpots = _cachedGapSpots;
    final lineColor = _channelColor(_selectedChannel, isDark: isDark);
    final unit = _channelUnit(_selectedChannel);

    return Container(
      key: const Key('v2_one_hz_charts_card'),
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
              Expanded(
                child: Text(
                  isEn ? '1-Hz Telemetry Charts' : '1-Hz-Telemetrie-Verlauf',
                  style: AppTypography.title.copyWith(
                    fontSize: 15,
                    color: primaryText,
                  ),
                ),
              ),
              Text(
                '${widget.stream.points.length} ${isEn ? 'samples' : 'Messpunkte'}',
                style: AppTypography.label.copyWith(
                  fontSize: 11.5,
                  color: secondaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Kanal-Auswahl-Chips (strikt nach COLOR_SYSTEM_V1; nicht verfügbare Kanäle deaktiviert)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: V2ChartChannel.values.map((channel) {
                final available = _hasChannelData(channel);
                final selected = _selectedChannel == channel;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('v2_chart_chip_${channel.name}'),
                    label: Text(
                      _channelLabel(channel, isEn: isEn),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected
                            ? onAccent
                            : (available
                                ? primaryText
                                : secondaryText.withValues(alpha: 0.55)),
                      ),
                    ),
                    selected: selected,
                    backgroundColor: subtleBg,
                    disabledColor: subtleBg.withValues(alpha: 0.55),
                    selectedColor: accent,
                    side: BorderSide(
                      color: selected ? accent : borderColor,
                    ),
                    onSelected: available
                        ? (_) {
                            setState(() {
                              _selectedChannel = channel;
                              _rebuildSpotCaches();
                            });
                          }
                        : null,
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),

          // Chart oder ehrlicher Leerzustand bei fehlendem Kanal
          if (primarySpots.length < 2)
            Container(
              height: 170,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Text(
                _selectedChannel == V2ChartChannel.heartRate
                    ? (isEn
                        ? 'Without HR: no 1-Hz heart-rate data recorded.'
                        : 'Ohne Puls: Für diese Einheit liegen keine 1-Hz-Herzfrequenzdaten vor.')
                    : (isEn
                        ? 'No 1-Hz data recorded for this channel.'
                        : 'Für diesen Kanal wurden keine 1-Hz-Rohdaten aufgezeichnet.'),
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(color: secondaryText),
              ),
            )
          else
            RepaintBoundary(
              child: SizedBox(
                height: 210,
                child: LineChart(
                  LineChartData(
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      getDrawingHorizontalLine: (_) => FlLine(
                        color: borderColor,
                        strokeWidth: 1,
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 24,
                          getTitlesWidget: (value, meta) => Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '${value.round()}m',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: secondaryText,
                              ),
                            ),
                          ),
                        ),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 44,
                          getTitlesWidget: (value, meta) => Text(
                            _selectedChannel == V2ChartChannel.paceGap
                                ? _formatPaceMmSs(value.abs())
                                : value.round().toString(),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: secondaryText,
                            ),
                          ),
                        ),
                      ),
                    ),
                    lineTouchData: LineTouchData(
                      touchCallback: (event, response) {
                        if (widget.onScrubPointChanged == null) return;
                        final spots = response?.lineBarSpots;
                        if (spots == null || spots.isEmpty) {
                          if (event is FlTapUpEvent ||
                              event is FlPanEndEvent ||
                              event is FlPointerExitEvent) {
                            widget.onScrubPointChanged!(null);
                          }
                          return;
                        }
                        final targetSec = (spots.first.x * 60.0).round();
                        // Nächstgelegenen realen 1-Hz-Punkt für synchrones GPX-Scrubbing finden
                        ActivityStreamPoint? nearest;
                        int bestDiff = 1 << 30;
                        for (final pt in _downsampled) {
                          final diff = (pt.timeSec - targetSec).abs();
                          if (diff < bestDiff) {
                            bestDiff = diff;
                            nearest = pt;
                          }
                        }
                        widget.onScrubPointChanged!(nearest);
                      },
                      touchTooltipData: LineTouchTooltipData(
                        tooltipBgColor: isDark
                            ? AppColors.darkElevatedSurface
                            : AppColors.lightCardSurface,
                        getTooltipItems: (touchedSpots) {
                          return touchedSpots.map((spot) {
                            final isGapLine = spot.barIndex == 1;
                            final valStr =
                                _selectedChannel == V2ChartChannel.paceGap
                                    ? '${_formatPaceMmSs(spot.y.abs())} $unit'
                                    : '${spot.y.round()} $unit';
                            return LineTooltipItem(
                              '${isGapLine ? 'GAP ' : ''}$valStr · ${spot.x.toStringAsFixed(1)} min',
                              TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: primaryText,
                              ),
                            );
                          }).toList();
                        },
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: primarySpots,
                        isCurved: false,
                        color: lineColor,
                        barWidth: 2.2,
                        dotData: const FlDotData(show: false),
                        belowBarData: BarAreaData(
                          show: true,
                          color: lineColor.withValues(alpha: 0.12),
                        ),
                      ),
                      if (gapSpots.length >= 2)
                        LineChartBarData(
                          spots: gapSpots,
                          isCurved: false,
                          color: isDark
                              ? AppColors.sportRunDark
                              : AppColors.sportRunLight,
                          barWidth: 2.0,
                          dashArray: [6, 4],
                          dotData: const FlDotData(show: false),
                        ),
                    ],
                  ),
                ),
              ),
            ),

          // Legende für GAP-Überlagerung bzw. ehrlicher Hinweis bei fehlender Höhe
          if (_selectedChannel == V2ChartChannel.paceGap && !_isSwim) ...[
            const SizedBox(height: 8),
            Text(
              gapSpots.length >= 2
                  ? (isEn
                      ? 'Solid: actual Pace ($unit, fast at top) · Dashed: Grade-Adjusted Pace (Minetti 2002)'
                      : 'Durchgezogen: Echte Pace ($unit, schnell oben) · Gestrichelt: Steigungskorrigierte Pace (GAP Minetti 2002)')
                  : (isEn
                      ? 'No altitude stream available — GAP is intentionally omitted.'
                      : 'Kein Höhen-Stream vorhanden — GAP wird bewusst nicht geschätzt.'),
              style: AppTypography.label.copyWith(
                fontSize: 11.5,
                color: secondaryText,
              ),
            ),
          ] else if (_selectedChannel == V2ChartChannel.paceGap && _isSwim) ...[
            const SizedBox(height: 8),
            Text(
              isEn
                  ? 'Swim pace in $unit (faster pace at top).'
                  : 'Schwimm-Pace in $unit (schnellere Pace oben).',
              style: AppTypography.label.copyWith(
                fontSize: 11.5,
                color: secondaryText,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
