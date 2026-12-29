/// Datei-Header: `lib/features/workout_builder/widgets/v2_schedule_workout_dialog.dart`
/// Zweck: Responsiver Dialog für Coaches und Athleten zum Einplanen einer
/// Workout-Vorlage oder eines neu erstellten Workouts für einen bestimmten
/// verbundenen Athleten an einem Zieldatum (`dd.mm.yy`) inkl. Kopie von Blöcken
/// und Ernährungs-/Verpflegungshinweisen (ORBIT V2.0.0 Phase 2.5).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/workout_builder/widgets/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../calendar/models/planned_workout.dart';
import '../../calendar/repositories/planned_workout_repository.dart';
import '../models/workout_builder_models.dart';
import '../models/workout_nutrition.dart';
import '../models/workout_template.dart';

/// Kompaktes Modell eines wählbaren verbundenen Athleten im Coach-Planungsdialog.
class SchedulableAthleteOption {
  /// Firebase-UID des Athleten.
  final String athleteId;

  /// Anzeigename des Athleten.
  final String displayName;

  /// Erstellt eine [SchedulableAthleteOption].
  const SchedulableAthleteOption({
    required this.athleteId,
    required this.displayName,
  });
}

/// Ergebnis eines erfolgreichen Planungs-Dialogs.
class ScheduledWorkoutResult {
  /// Zugeordnete Athleten-UID.
  final String athleteId;

  /// Anzeigename des Athleten.
  final String athleteName;

  /// Lokales Zieldatum im ISO-Schlüsselformat `yyyy-MM-dd`.
  final String localDate;

  /// Erzeugte Dokument-ID in `plannedWorkouts`.
  final String workoutId;

  /// Erstellt ein [ScheduledWorkoutResult].
  const ScheduledWorkoutResult({
    required this.athleteId,
    required this.athleteName,
    required this.localDate,
    required this.workoutId,
  });
}

/// Dialog zum Einplanen eines Workouts für einen verbundenen Athleten (oder für sich selbst).
///
/// Was: Lädt im Coach-Modus alle aktiv verbundenen Athleten (`coachLinks` mit
/// `status == 'ACTIVE'` und `permissions.calendar == true`), erlaubt die Wahl von
/// Athlet, Zieldatum (`dd.mm.yy`) und optionaler Coach-Notiz und schreibt eine
/// eigenständige Kopie (Blöcke + Ernährung) in `plannedWorkouts`.
/// Warum: Vorlagen bleiben unveränderliche Blaupausen; jede geplante Einheit kann
/// anschließend pro Athlet unabhängig angepasst oder verschoben werden.
class V2ScheduleWorkoutDialog extends StatefulWidget {
  /// Titel der zu planenden Einheit.
  final String title;

  /// Sportart (`TRIATHLON`, `BIKE`, `RUN`, `SWIM`, `STRENGTH`).
  final String sport;

  /// Optionale Beschreibung / Coach-Notizen.
  final String? description;

  /// Strukturierte Trainingsblöcke.
  final WorkoutStructure structure;

  /// Optionale Ernährungs-/Verpflegungsvorgaben.
  final WorkoutNutrition? nutrition;

  /// Geschätzte Gesamtdauer in Sekunden.
  final int plannedDurationSec;

  /// Optionale geplante Belastung.
  final double? plannedLoad;

  /// Optionale Vorlagen-ID zur Rückverfolgbarkeit.
  final String? templateId;

  /// Optional bereits vorausgewählte Athleten-UID.
  final String? preselectedAthleteId;

  /// Optional vorausgewähltes Datum (`yyyy-MM-dd`).
  final String? initialLocalDate;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Optional injizierte Athletenliste für automatisierte Widget-Tests.
  final List<SchedulableAthleteOption>? athletesOverride;

  /// Optional injizierter Speicher-Handler für automatisierte Widget-Tests.
  final Future<String> Function(PlannedWorkout workout)? onCreateOverride;

  /// Erstellt den [V2ScheduleWorkoutDialog].
  const V2ScheduleWorkoutDialog({
    super.key,
    required this.title,
    required this.sport,
    this.description,
    required this.structure,
    this.nutrition,
    required this.plannedDurationSec,
    this.plannedLoad,
    this.templateId,
    this.preselectedAthleteId,
    this.initialLocalDate,
    required this.languageCode,
    this.athletesOverride,
    this.onCreateOverride,
  });

  /// Öffnet den Planungsdialog und gibt bei Erfolg ein [ScheduledWorkoutResult] zurück.
  static Future<ScheduledWorkoutResult?> show(
    BuildContext context, {
    required String title,
    required String sport,
    String? description,
    required WorkoutStructure structure,
    WorkoutNutrition? nutrition,
    required int plannedDurationSec,
    double? plannedLoad,
    String? templateId,
    String? preselectedAthleteId,
    String? initialLocalDate,
    String languageCode = 'de',
    List<SchedulableAthleteOption>? athletesOverride,
    Future<String> Function(PlannedWorkout workout)? onCreateOverride,
  }) {
    return showDialog<ScheduledWorkoutResult>(
      context: context,
      builder: (_) => V2ScheduleWorkoutDialog(
        title: title,
        sport: sport,
        description: description,
        structure: structure,
        nutrition: nutrition,
        plannedDurationSec: plannedDurationSec,
        plannedLoad: plannedLoad,
        templateId: templateId,
        preselectedAthleteId: preselectedAthleteId,
        initialLocalDate: initialLocalDate,
        languageCode: languageCode,
        athletesOverride: athletesOverride,
        onCreateOverride: onCreateOverride,
      ),
    );
  }

  @override
  State<V2ScheduleWorkoutDialog> createState() =>
      _V2ScheduleWorkoutDialogState();
}

/// Zustandsklasse für Athletenauswahl, Datum, Copy-on-Schedule-Instanz-Overrides
/// (Titel, Intervall-Wiederholungen, Block-/Gesamtdauer, Notiz) inkl. `dispose()`.
class _V2ScheduleWorkoutDialogState extends State<V2ScheduleWorkoutDialog> {
  late DateTime _selectedDate;
  late final TextEditingController _titleController;
  late final TextEditingController _noteController;
  late List<WorkoutBlock> _instanceBlocks;
  late int _instanceDurationSec;
  List<SchedulableAthleteOption> _athletes = const [];
  String? _selectedAthleteId;
  bool _isLoadingAthletes = true;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _selectedDate = (widget.initialLocalDate != null &&
            widget.initialLocalDate!.isNotEmpty)
        ? (DateTime.tryParse(widget.initialLocalDate!) ?? DateTime.now())
        : DateTime.now();
    _titleController = TextEditingController(
      text: WorkoutTemplate.cleanDisplayTitle(widget.title),
    );
    _noteController = TextEditingController(text: widget.description ?? '');
    // Tiefe, unveränderlich entkoppelte Kopie der Struktur für genau diese geplante Instanz
    final clonedStructure =
        WorkoutStructure.fromJson(widget.structure.toJson());
    _instanceBlocks = List<WorkoutBlock>.from(clonedStructure.blocks);
    final estimated = WorkoutTemplate.estimateBlocksDurationSec(
      _instanceBlocks,
      sport: widget.sport,
    );
    _instanceDurationSec = widget.plannedDurationSec > 0
        ? widget.plannedDurationSec
        : (estimated > 0 ? estimated : 1800);
    _loadAthletes();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  /// Passt die Wiederholungszahl eines `RepeatBlock` an Index [blockIndex]
  /// ausschließlich für diese geplante Instanz an (Vorlage bleibt unverändert).
  void _adjustRepeatCount(int blockIndex, int delta) {
    if (blockIndex < 0 || blockIndex >= _instanceBlocks.length) return;
    final current = _instanceBlocks[blockIndex];
    if (current is! RepeatBlock) return;
    final nextCount = (current.count + delta).clamp(1, 50);
    if (nextCount == current.count) return;
    setState(() {
      _instanceBlocks = List<WorkoutBlock>.from(_instanceBlocks);
      _instanceBlocks[blockIndex] = RepeatBlock(
        count: nextCount,
        blocks: current.blocks,
      );
      final recomputed = WorkoutTemplate.estimateBlocksDurationSec(
        _instanceBlocks,
        sport: widget.sport,
      );
      if (recomputed > 0) {
        _instanceDurationSec = recomputed;
      }
    });
  }

  /// Passt die Hauptblock- bzw. Gesamtdauer dieser geplanten Instanz in
  /// 5-Minuten-Schritten (`deltaMin`) an, ohne das Original-Template zu verändern.
  void _adjustInstanceDurationMinutes(int deltaMin) {
    final deltaSec = deltaMin * 60;
    setState(() {
      // Bevorzugt den ersten zeitbasierten Haupt-/Work-StepBlock anpassen
      final mainIdx = _instanceBlocks.indexWhere(
        (b) =>
            b is StepBlock &&
            b.target.durationSec != null &&
            (b.role == WorkoutRole.main || b.role == WorkoutRole.work),
      );
      if (mainIdx >= 0) {
        final step = _instanceBlocks[mainIdx] as StepBlock;
        final curSec = step.target.durationSec ?? 600;
        final nextSec = (curSec + deltaSec).clamp(300, 36000);
        _instanceBlocks = List<WorkoutBlock>.from(_instanceBlocks);
        _instanceBlocks[mainIdx] = StepBlock(
          role: step.role,
          target: WorkoutTarget.duration(nextSec),
          intensity: step.intensity,
          cadence: step.cadence,
          note: step.note,
        );
        final recomputed = WorkoutTemplate.estimateBlocksDurationSec(
          _instanceBlocks,
          sport: widget.sport,
        );
        if (recomputed > 0) {
          _instanceDurationSec = recomputed;
          return;
        }
      }
      _instanceDurationSec =
          (_instanceDurationSec + deltaSec).clamp(300, 36000);
    });
  }

  /// Lädt die aktiv verbundenen Athleten des Coaches (oder den eigenen Account als Fallback).
  Future<void> _loadAthletes() async {
    if (widget.athletesOverride != null) {
      final list = widget.athletesOverride!;
      setState(() {
        _athletes = list;
        _selectedAthleteId = _resolveInitialSelection(list);
        _isLoadingAthletes = false;
      });
      return;
    }

    try {
      final currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final options = <SchedulableAthleteOption>[];

      if (currentUid.isNotEmpty) {
        // Aktive Coach-Verknüpfungen mit Kalender-Freigabe laden
        final linksSnap = await FirebaseFirestore.instance
            .collection('coachLinks')
            .where('coachId', isEqualTo: currentUid)
            .where('status', isEqualTo: 'ACTIVE')
            .get();

        for (final doc in linksSnap.docs) {
          final data = doc.data();
          final perms = data['permissions'] is Map
              ? Map<String, dynamic>.from(data['permissions'] as Map)
              : const <String, dynamic>{};
          if (perms['calendar'] == true) {
            final athId = data['athleteId'] as String? ?? '';
            final athName = (data['athleteName'] as String?)?.trim();
            if (athId.isNotEmpty) {
              options.add(
                SchedulableAthleteOption(
                  athleteId: athId,
                  displayName: (athName != null && athName.isNotEmpty)
                      ? athName
                      : athId,
                ),
              );
            }
          }
        }

        // Falls der Nutzer selbst Athlet ist (keine verbundenen Athleten), sich selbst anbieten
        if (options.isEmpty) {
          options.add(
            SchedulableAthleteOption(
              athleteId: currentUid,
              displayName: widget.languageCode == 'en'
                  ? 'My own calendar'
                  : 'Mein eigener Kalender',
            ),
          );
        }
      }

      if (mounted) {
        setState(() {
          _athletes = options;
          _selectedAthleteId = _resolveInitialSelection(options);
          _isLoadingAthletes = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoadingAthletes = false;
        });
      }
    }
  }

  /// Bestimmt die initial vorausgewählte Athleten-ID.
  String? _resolveInitialSelection(List<SchedulableAthleteOption> list) {
    if (widget.preselectedAthleteId != null &&
        list.any((a) => a.athleteId == widget.preselectedAthleteId)) {
      return widget.preselectedAthleteId;
    }
    return list.isNotEmpty ? list.first.athleteId : null;
  }

  /// Formatiert ein Datum im verbindlichen ORBIT-Format `dd.mm.yy`.
  String _formatDdMmYy(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = (dt.year % 100).toString().padLeft(2, '0');
    return '$d.$m.$y';
  }

  /// Formatiert ein Datum als ISO-Schlüssel `yyyy-MM-dd` für Firestore.
  String _formatIsoDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Erstellt die eigenständige Kopie der geplanten Einheit in Firestore.
  Future<void> _handleSchedule() async {
    if (_selectedAthleteId == null || _selectedAthleteId!.isEmpty || _isSaving) {
      return;
    }
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      String currentUid = '';
      try {
        currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
      } catch (_) {
        currentUid = '';
      }
      final effectiveCreator =
          currentUid.isNotEmpty ? currentUid : _selectedAthleteId!;
      final isCoachPlanning = effectiveCreator != _selectedAthleteId;
      final isoDate = _formatIsoDate(_selectedDate);
      final noteText = _noteController.text.trim();
      final customTitle = _titleController.text.trim();
      final instanceStructure = WorkoutStructure(
        sport: widget.structure.sport,
        blocks: _instanceBlocks,
      );

      final planned = PlannedWorkout(
        id: '',
        athleteId: _selectedAthleteId!,
        coachId: isCoachPlanning ? effectiveCreator : null,
        createdBy: effectiveCreator,
        localDate: isoDate,
        sport: widget.sport.toUpperCase(),
        title: customTitle.isNotEmpty
            ? customTitle
            : WorkoutTemplate.cleanDisplayTitle(widget.title),
        description: noteText.isNotEmpty ? noteText : null,
        plannedDurationSec:
            _instanceDurationSec > 0 ? _instanceDurationSec : 1800,
        plannedLoad: widget.plannedLoad,
        structure: instanceStructure.toJson(),
        nutrition: widget.nutrition,
        status: 'PLANNED',
        templateId: widget.templateId,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final createdId = widget.onCreateOverride != null
          ? await widget.onCreateOverride!(planned)
          : await PlannedWorkoutRepository().create(planned);

      final chosenOption = _athletes.firstWhere(
        (a) => a.athleteId == _selectedAthleteId,
        orElse: () => SchedulableAthleteOption(
          athleteId: _selectedAthleteId!,
          displayName: _selectedAthleteId!,
        ),
      );

      if (mounted) {
        Navigator.of(context).pop(
          ScheduledWorkoutResult(
            athleteId: chosenOption.athleteId,
            athleteName: chosenOption.displayName,
            localDate: isoDate,
            workoutId: createdId,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = widget.languageCode == 'en';
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);

    return Dialog(
      key: const Key('v2_schedule_workout_dialog'),
      backgroundColor:
          isDark ? AppColors.darkElevatedSurface : AppColors.lightCardSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Kopfzeile
              Row(
                children: [
                  Icon(Icons.calendar_month_rounded, color: accent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isEn ? 'Schedule Workout' : 'Training einplanen',
                      style: AppTypography.title.copyWith(
                        fontSize: 17,
                        color: primaryText,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${_titleController.text.trim()} · ${widget.sport} · ${(_instanceDurationSec / 60).round()} min',
                style: AppTypography.bodySmall.copyWith(color: secondaryText),
              ),
              const SizedBox(height: 14),

              // Copy-on-Schedule Quick-Edit (Titel, Intervall-Wiederholungen & Gesamtdauer)
              Container(
                key: const Key('v2_schedule_copy_overrides_card'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isEn
                          ? 'Customize this scheduled instance (template stays unchanged)'
                          : 'Instanz individuell anpassen (Vorlage bleibt unverändert)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: secondaryText,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const Key('v2_schedule_title_field'),
                      controller: _titleController,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: isEn ? 'Session title' : 'Einheits-Titel',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Gesamtdauer-Stepper (±5 min)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isEn ? 'Duration' : 'Gesamtdauer',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: const Key('v2_schedule_duration_minus_btn'),
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: () =>
                                  _adjustInstanceDurationMinutes(-5),
                            ),
                            Text(
                              '${(_instanceDurationSec / 60).round()} min',
                              key: const Key('v2_schedule_duration_value'),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: primaryText,
                              ),
                            ),
                            IconButton(
                              key: const Key('v2_schedule_duration_plus_btn'),
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.add_circle_outline),
                              onPressed: () =>
                                  _adjustInstanceDurationMinutes(5),
                            ),
                          ],
                        ),
                      ],
                    ),
                    // Intervall-Wiederholungen pro RepeatBlock
                    for (int i = 0; i < _instanceBlocks.length; i++)
                      if (_instanceBlocks[i] is RepeatBlock) ...[
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                isEn
                                    ? 'Interval repeats (Block ${i + 1})'
                                    : 'Intervall-Wiederholungen (Block ${i + 1})',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: primaryText,
                                ),
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  key: Key(
                                    'v2_schedule_repeat_minus_$i',
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.remove_circle_outline),
                                  onPressed: () => _adjustRepeatCount(i, -1),
                                ),
                                Text(
                                  '${(_instanceBlocks[i] as RepeatBlock).count}×',
                                  key: Key('v2_schedule_repeat_value_$i'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: primaryText,
                                  ),
                                ),
                                IconButton(
                                  key: Key('v2_schedule_repeat_plus_$i'),
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () => _adjustRepeatCount(i, 1),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Athletenauswahl
              if (_isLoadingAthletes)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_athletes.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: subtleBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderColor),
                  ),
                  child: Text(
                    isEn
                        ? 'No connected athlete with calendar permission available.'
                        : 'Kein aktiv verbundener Athlet mit Kalender-Freigabe gefunden.',
                    style: TextStyle(color: secondaryText, fontSize: 12),
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  key: const Key('v2_schedule_athlete_dropdown'),
                  initialValue: _selectedAthleteId,
                  decoration: InputDecoration(
                    labelText: isEn ? 'Target Athlete' : 'Ziel-Athlet',
                  ),
                  items: _athletes
                      .map(
                        (a) => DropdownMenuItem<String>(
                          value: a.athleteId,
                          child: Text(a.displayName),
                        ),
                      )
                      .toList(),
                  onChanged: (val) => setState(() => _selectedAthleteId = val),
                ),
              const SizedBox(height: 14),

              // Zieldatum im Format dd.mm.yy
              InkWell(
                key: const Key('v2_schedule_date_picker_button'),
                borderRadius: BorderRadius.circular(10),
                onTap: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _selectedDate,
                    firstDate: now.subtract(const Duration(days: 30)),
                    lastDate: now.add(const Duration(days: 365)),
                  );
                  if (picked != null) {
                    setState(() => _selectedDate = picked);
                  }
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: subtleBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${isEn ? 'Date' : 'Datum'}: ${_formatDdMmYy(_selectedDate)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: primaryText,
                        ),
                      ),
                      Icon(Icons.edit_calendar_outlined,
                          size: 18, color: accent,),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Coach-Notiz für diese geplante Instanz
              TextField(
                key: const Key('v2_schedule_note_field'),
                controller: _noteController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: isEn
                      ? 'Coach notes for this session (optional)'
                      : 'Coach-Notizen für diese Einheit (optional)',
                ),
              ),

              if (widget.nutrition != null && widget.nutrition!.hasContent) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: subtleBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.local_drink_outlined, size: 16, color: accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${isEn ? 'Nutrition' : 'Verpflegung'}: '
                          '${widget.nutrition!.formattedSummary(isEn: isEn)}',
                          style: TextStyle(fontSize: 12, color: primaryText),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (_errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.statusError(isDark: isDark),
                  ),
                ),
              ],
              const SizedBox(height: 18),

              // Aktionsbuttons
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(isEn ? 'Cancel' : 'Abbrechen'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    key: const Key('v2_schedule_confirm_button'),
                    onPressed:
                        (_selectedAthleteId == null || _isSaving)
                            ? null
                            : _handleSchedule,
                    icon: _isSaving
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: onAccent,
                            ),
                          )
                        : const Icon(Icons.check_rounded, size: 16),
                    label: Text(
                      isEn ? 'Schedule now' : 'Jetzt einplanen',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: onAccent,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
