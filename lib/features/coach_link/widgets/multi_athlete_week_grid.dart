/// Datei-Header: `lib/features/coach_link/widgets/multi_athlete_week_grid.dart`
/// Zweck: Echtzeit-Mehrathleten-Wochenraster für Trainer mit Firestore-Streams für
/// geplante Einheiten (`plannedWorkouts`), Drag & Drop (Verschieben + Alt-Kopieren)
/// mit direkter Firestore-Persistenz sowie sauberem Leer-Fallback in Widget-Tests.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/coach_link/widgets/`),
/// strikt ohne Mock-Daten (`AGENTS.md` Regel 3) und nach `COLOR_SYSTEM_V1.md`.
library;

import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../calendar/models/planned_workout.dart';
import '../../calendar/repositories/planned_workout_repository.dart';
import '../models/coach_dashboard_athlete.dart';

/// Mehrathleten-Wochenraster für Trainer mit Echtzeit-Firestore-Daten, Drag & Drop und Alt-Kopieren.
class MultiAthleteWeekGrid extends StatefulWidget {
  /// Liste der im Raster angezeigten Athleten.
  final List<CoachDashboardAthlete> athletes;

  /// Firebase-UID des Trainers.
  final String coachId;

  /// Callback nach erfolgreichem Drag & Drop (Verschieben oder Alt-Kopieren).
  final void Function(
    PlannedWorkout workout,
    String targetAthleteId,
    String targetDate,
    bool isCopy,
  ) onDrop;

  /// Callback beim Klick auf eine Athleten-Zeile.
  final void Function(String athleteId, String name) onAthleteClick;

  /// Optional injiziertes Repository für Tests.
  final PlannedWorkoutRepository? repositoryOverride;

  /// Erstellt das [MultiAthleteWeekGrid].
  const MultiAthleteWeekGrid({
    super.key,
    required this.athletes,
    required this.coachId,
    required this.onDrop,
    required this.onAthleteClick,
    this.repositoryOverride,
  });

  @override
  State<MultiAthleteWeekGrid> createState() => _MultiAthleteWeekGridState();
}

/// Zustandsklasse für Wochennavigation, Echtzeit-Subscriptions und Drag-&-Drop-Persistenz.
class _MultiAthleteWeekGridState extends State<MultiAthleteWeekGrid> {
  late DateTime _weekStart;
  bool _isCompactDensity = false;

  /// Reale geplante Einheiten pro Athleten-UID für die aktuell sichtbare Woche.
  final Map<String, List<PlannedWorkout>> _gridWorkouts = {};

  /// Aktive Firestore-Subscriptions pro Athlet.
  final List<StreamSubscription<List<PlannedWorkout>>> _subscriptions = [];

  /// Repository-Instanz (nur bei initialisiertem Firebase oder Override erzeugt).
  PlannedWorkoutRepository? get _repo {
    if (widget.repositoryOverride != null) return widget.repositoryOverride;
    if (Firebase.apps.isEmpty) return null;
    return PlannedWorkoutRepository();
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _weekStart = now.subtract(Duration(days: now.weekday - 1));
    _subscribeWeekWorkouts();
  }

  @override
  void didUpdateWidget(covariant MultiAthleteWeekGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.athletes.map((a) => a.athleteId).join(',');
    final newIds = widget.athletes.map((a) => a.athleteId).join(',');
    if (oldIds != newIds) {
      _subscribeWeekWorkouts();
    }
  }

  @override
  void dispose() {
    _cancelSubscriptions();
    super.dispose();
  }

  /// Beendet alle laufenden Firestore-Streams sauber.
  void _cancelSubscriptions() {
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
  }

  /// Abonniert alle realen `plannedWorkouts` der sichtbaren Woche für alle Athleten.
  void _subscribeWeekWorkouts() {
    _cancelSubscriptions();
    _gridWorkouts.clear();

    for (final athlete in widget.athletes) {
      _gridWorkouts[athlete.athleteId] = [];
    }

    final repo = _repo;
    if (repo == null) {
      // Testumgebung ohne initialisiertes Firebase: sauberer leerer Zustand
      return;
    }

    final startStr = DateFormat('yyyy-MM-dd').format(_weekStart);
    final endStr =
        DateFormat('yyyy-MM-dd').format(_weekStart.add(const Duration(days: 6)));

    for (final athlete in widget.athletes) {
      final athleteId = athlete.athleteId;
      try {
        final sub = repo
            .watchWorkoutsForAthlete(
              athleteId: athleteId,
              startDate: startStr,
              endDate: endStr,
            )
            .listen(
          (list) {
            if (!mounted) return;
            setState(() {
              _gridWorkouts[athleteId] = list;
            });
          },
          onError: (Object error) {
            debugPrint(
              '[MultiAthleteWeekGrid] Stream-Fehler für $athleteId: $error',
            );
          },
        );
        _subscriptions.add(sub);
      } catch (e) {
        debugPrint(
          '[MultiAthleteWeekGrid] Subscription fehlgeschlagen ($athleteId): $e',
        );
      }
    }
  }

  /// Formatiert ein [DateTime] im ORBIT-Format `dd.mm.yy`.
  String _formatDdMmYy(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = (dt.year % 100).toString().padLeft(2, '0');
    return '$d.$m.$y';
  }

  /// Navigiert eine Woche zurück und lädt die realen Workouts neu.
  void _previousWeek() {
    setState(() {
      _weekStart = _weekStart.subtract(const Duration(days: 7));
    });
    _subscribeWeekWorkouts();
  }

  /// Navigiert eine Woche vor und lädt die realen Workouts neu.
  void _nextWeek() {
    setState(() {
      _weekStart = _weekStart.add(const Duration(days: 7));
    });
    _subscribeWeekWorkouts();
  }

  /// Springt auf die aktuelle Kalenderwoche zurück.
  void _currentWeek() {
    final now = DateTime.now();
    setState(() {
      _weekStart = now.subtract(Duration(days: now.weekday - 1));
    });
    _subscribeWeekWorkouts();
  }

  /// Speichert eine Drag-&-Drop-Verschiebung oder Alt-Kopie direkt in Firestore.
  Future<void> _persistDrop({
    required PlannedWorkout source,
    required CoachDashboardAthlete targetAthlete,
    required String targetDateStr,
    required bool isCopy,
  }) async {
    widget.onDrop(source, targetAthlete.athleteId, targetDateStr, isCopy);

    // Optimistisches UI-Update für flüssige Bedienung
    setState(() {
      if (!isCopy) {
        _gridWorkouts[source.athleteId]?.removeWhere((w) => w.id == source.id);
      }
      final updated = source.copyWith(
        id: isCopy ? '' : source.id,
        athleteId: targetAthlete.athleteId,
        coachId: widget.coachId,
        localDate: targetDateStr,
        updatedAt: DateTime.now(),
      );
      _gridWorkouts
          .putIfAbsent(targetAthlete.athleteId, () => [])
          .add(updated);
    });

    final repo = _repo;
    if (repo != null) {
      try {
        if (isCopy) {
          final copyWorkout = source.copyWith(
            id: '',
            athleteId: targetAthlete.athleteId,
            coachId: widget.coachId,
            createdBy: widget.coachId,
            localDate: targetDateStr,
            status: 'PLANNED',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
          await repo.create(copyWorkout);
        } else if (source.athleteId == targetAthlete.athleteId) {
          await repo.reschedule(
            workoutId: source.id,
            newLocalDate: targetDateStr,
          );
        } else {
          final moved = source.copyWith(
            athleteId: targetAthlete.athleteId,
            coachId: widget.coachId,
            localDate: targetDateStr,
            updatedAt: DateTime.now(),
          );
          await repo.update(moved);
        }
      } catch (e) {
        debugPrint('[MultiAthleteWeekGrid] Firestore-Persistenz fehlgeschlagen: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Änderung konnte nicht gespeichert werden: $e'),
            ),
          );
        }
        return;
      }
    }

    final displayDate =
        _formatDdMmYy(DateTime.tryParse(targetDateStr) ?? _weekStart);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            isCopy
                ? 'Kopiert nach ${targetAthlete.name} ($displayDate)'
                : 'Verschoben nach ${targetAthlete.name} ($displayDate)',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);

    final days = List.generate(7, (i) => _weekStart.add(Duration(days: i)));
    final dayFormat = DateFormat('E, dd.MM.', 'de');
    final kw = ((_weekStart.difference(DateTime(_weekStart.year, 1, 1)).inDays) /
            7)
        .ceil()
        .clamp(1, 53);

    return Column(
      children: [
        // Steuerungsleiste
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: cardBg,
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: _previousWeek,
                tooltip: 'Vorherige Woche',
              ),
              Text(
                'KW $kw: ${_formatDdMmYy(_weekStart)} – ${_formatDdMmYy(days.last)}',
                style: AppTypography.title.copyWith(
                  fontSize: 15,
                  color: primaryText,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: _nextWeek,
                tooltip: 'Nächste Woche',
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _currentWeek,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                ),
                child: const Text('Heute', style: TextStyle(fontSize: 12)),
              ),
              const Spacer(),
              IconButton(
                icon: Icon(
                  _isCompactDensity
                      ? Icons.density_small
                      : Icons.density_medium,
                ),
                tooltip: 'Dichte umschalten',
                onPressed: () =>
                    setState(() => _isCompactDensity = !_isCompactDensity),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: borderColor),

        // Mehrathleten-Wochenraster (füllt die volle Desktop-Breite aus)
        Expanded(
          child: Container(
            color: cardBg,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final gridMinWidth = math.max(1000.0, constraints.maxWidth);
                return SingleChildScrollView(
                  scrollDirection: Axis.vertical,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: gridMinWidth,
                        maxWidth: gridMinWidth,
                      ),
                      child: Table(
                        defaultColumnWidth: const FlexColumnWidth(1),
                        columnWidths: const {
                          0: FixedColumnWidth(200),
                        },
                    border: TableBorder.all(color: borderColor),
                    children: [
                      // Kopfzeile: Wochentage
                      TableRow(
                        decoration: BoxDecoration(color: subtleBg),
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: Text(
                              'Athlet',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: primaryText,
                              ),
                            ),
                          ),
                          ...days.map(
                            (d) => Padding(
                              padding: const EdgeInsets.all(10),
                              child: Text(
                                dayFormat.format(d),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: d.day == DateTime.now().day &&
                                          d.month == DateTime.now().month &&
                                          d.year == DateTime.now().year
                                      ? accent
                                      : secondaryText,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      // Zeilen pro Athlet
                      ...widget.athletes.map((athlete) {
                        final athleteWorkouts =
                            _gridWorkouts[athlete.athleteId] ?? const [];

                        return TableRow(
                          children: [
                            // Athleten-Zelle
                            InkWell(
                              onTap: () => widget.onAthleteClick(
                                athlete.athleteId,
                                athlete.name,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      athlete.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: primaryText,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${athlete.sport} · ${athlete.ctl} CTL',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: secondaryText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // 7 Wochentage
                            ...days.map((day) {
                              final dateStr =
                                  DateFormat('yyyy-MM-dd').format(day);
                              final dayWorkouts = athleteWorkouts
                                  .where((w) => w.localDate == dateStr)
                                  .toList();

                              return DragTarget<PlannedWorkout>(
                                onAcceptWithDetails: (details) {
                                  final isAltPressed =
                                      HardwareKeyboard.instance.isAltPressed;
                                  unawaited(
                                    _persistDrop(
                                      source: details.data,
                                      targetAthlete: athlete,
                                      targetDateStr: dateStr,
                                      isCopy: isAltPressed,
                                    ),
                                  );
                                },
                                builder:
                                    (context, candidateData, rejectedData) {
                                  final isHovered = candidateData.isNotEmpty;

                                  return Container(
                                    constraints: BoxConstraints(
                                      minHeight: _isCompactDensity ? 54 : 76,
                                    ),
                                    color: isHovered
                                        ? accent.withValues(alpha: 0.14)
                                        : Colors.transparent,
                                    padding: const EdgeInsets.all(4),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        ...dayWorkouts.map((workout) {
                                          final sportColor =
                                              AppColors.resolveSportColor(
                                            workout.sport,
                                            isDark: isDark,
                                          );
                                          return Draggable<PlannedWorkout>(
                                            data: workout,
                                            feedback: Material(
                                              elevation: 4,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 6,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: sportColor,
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                ),
                                                child: Text(
                                                  workout.title,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            childWhenDragging: Opacity(
                                              opacity: 0.3,
                                              child: _buildWorkoutChip(
                                                workout,
                                                isDark: isDark,
                                              ),
                                            ),
                                            child: _buildWorkoutChip(
                                              workout,
                                              isDark: isDark,
                                            ),
                                          );
                                        }),
                                      ],
                                    ),
                                  );
                                },
                              );
                            }),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ),
            );
              },
            ),
          ),
        ),
      ],
    );
  }

  /// Rendert einen kompakten Workout-Chip in der jeweiligen Sportarten-Farbe.
  Widget _buildWorkoutChip(PlannedWorkout workout, {required bool isDark}) {
    final sportColor =
        AppColors.resolveSportColor(workout.sport, isDark: isDark);
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: sportColor.withValues(alpha: 0.16),
        border: Border.all(color: sportColor.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_getSportIcon(workout.sport), size: 12, color: sportColor),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  workout.templateCode != null &&
                          workout.templateCode!.isNotEmpty
                      ? '${workout.templateCode} · ${workout.title}'
                      : workout.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryText(isDark: isDark),
                  ),
                ),
              ),
            ],
          ),
          if (!_isCompactDensity && workout.plannedLoad != null)
            Text(
              '${workout.plannedLoad!.round()} Load',
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.secondaryText(isDark: isDark),
              ),
            ),
        ],
      ),
    );
  }

  /// Liefert das passende Sportart-Icon.
  IconData _getSportIcon(String sport) {
    switch (sport.toUpperCase()) {
      case 'BIKE':
        return Icons.directions_bike;
      case 'RUN':
        return Icons.directions_run;
      case 'SWIM':
        return Icons.pool;
      case 'TRIATHLON':
        return Icons.sports_score;
      default:
        return Icons.fitness_center;
    }
  }
}
