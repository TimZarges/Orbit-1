/// Datei-Header: `lib/features/calendar/widgets/create_workout_dialog.dart`
/// Zweck: Responsiver Dialog (Desktop zentriert `maxWidth: 540`, Mobile als BottomSheet)
/// zur Schnelleingabe von Trainingseinheiten, Triathlon-Koppeleinheiten und A/B/C-Wettkämpfen.
/// Strikt gemäß `docs/design/COLOR_SYSTEM_V1.md` (Light & Dark Mode), `dd.mm.yy` und DE/EN.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/calendar/widgets/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/design/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../../beta_feedback/widgets/beta_bug_reporter_sheet.dart';
import '../../home/providers/home_dashboard_provider.dart';
import '../../onboarding/widgets/triathlon_combined_icon.dart';
import '../../races/models/race.dart';
import '../../races/providers/races_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../../workout_builder/screens/workout_builder_screen.dart';
import '../../workout_builder/screens/workout_template_library_screen.dart';
import '../models/planned_workout.dart';
import '../providers/calendar_provider.dart';

/// Öffnet das Formular zur Schnelleingabe einer neuen geplanten Trainingseinheit oder eines Wettkampfs.
///
/// Auf Desktop-Bildschirmen (`>= 700 px`) erscheint das Formular als zentrierter Dialog (`maxWidth: 540`),
/// auf Smartphones (`< 700 px`) als ergonomisches BottomSheet.
Future<void> showCreateWorkoutDialog(
  BuildContext context, {
  required String athleteId,
  DateTime? initialDate,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final surfaceColor =
      isDark ? AppColors.darkElevatedSurface : AppColors.lightCardSurface;
  final isDesktop = MediaQuery.of(context).size.width >= 700;

  if (isDesktop) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: CreateWorkoutDialog(
            athleteId: athleteId,
            initialDate: initialDate,
            isDialogMode: true,
          ),
        ),
      ),
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: surfaceColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(ctx).viewInsets.bottom,
      ),
      child: CreateWorkoutDialog(
        athleteId: athleteId,
        initialDate: initialDate,
      ),
    ),
  );
}

/// Dialog zur Schnelleingabe von Einheiten, Koppeleinheiten (Triathlon) und A/B/C-Wettkämpfen.
class CreateWorkoutDialog extends ConsumerStatefulWidget {
  /// ID des Athleten, für den die Einheit geplant wird.
  final String athleteId;

  /// Optionales voreingestelltes Datum.
  final DateTime? initialDate;

  /// Gibt an, ob die Ansicht im zentrierten Desktop-Dialog statt im Mobile-BottomSheet liegt.
  final bool isDialogMode;

  /// Erstellt den [CreateWorkoutDialog].
  const CreateWorkoutDialog({
    super.key,
    required this.athleteId,
    this.initialDate,
    this.isDialogMode = false,
  });

  @override
  ConsumerState<CreateWorkoutDialog> createState() =>
      _CreateWorkoutDialogState();
}

/// Zustandsklasse für Eingabefelder, Sportart-/Modus-Auswahl und Firestore-Speicherung.
class _CreateWorkoutDialogState extends ConsumerState<CreateWorkoutDialog> {
  final _formKey = GlobalKey<FormState>();

  /// Modus: `false` = Training planen, `true` = Wettkampf / Rennen planen.
  bool _isRaceMode = false;

  late DateTime _selectedDate;
  String _sport = 'RUN';
  bool _isSaving = false;

  // Trainings-Felder
  final _titleController = TextEditingController();
  final _durationMinutesController = TextEditingController(text: '60');
  final _distanceKmController = TextEditingController();
  final _descriptionController = TextEditingController();
  String _intensity = 'MODERATE';

  // Wettkampf-Felder
  final _raceTitleController = TextEditingController();
  final _raceDistanceController = TextEditingController();
  final _raceTargetTimeController = TextEditingController();
  final _raceNotesController = TextEditingController();
  RacePriority _racePriority = RacePriority.a;

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate ?? DateTime.now();
    _titleController.text = 'Lauf Dauerlauf GA1';
    _raceTitleController.text = 'Saison-Wettkampf';
    _raceDistanceController.text = 'Mitteldistanz';
  }

  @override
  void dispose() {
    _titleController.dispose();
    _durationMinutesController.dispose();
    _distanceKmController.dispose();
    _descriptionController.dispose();
    _raceTitleController.dispose();
    _raceDistanceController.dispose();
    _raceTargetTimeController.dispose();
    _raceNotesController.dispose();
    super.dispose();
  }

  /// Formatiert ein [DateTime] verbindlich im ORBIT-Format `dd.mm.yy`.
  String _formatDdMmYy(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = (dt.year % 100).toString().padLeft(2, '0');
    return '$d.$m.$y';
  }

  /// Aktualisiert die gewählte Sportart und passt den Standard-Titel an.
  void _onSportChanged(String sport, {required bool isEn}) {
    setState(() {
      _sport = sport;
      if (sport == 'RUN') {
        _titleController.text = isEn ? 'Endurance Run Z2' : 'Lauf Dauerlauf GA1';
      } else if (sport == 'BIKE') {
        _titleController.text =
            isEn ? 'Base Ride Z2' : 'Rad Grundlagenausdauer GA1';
      } else if (sport == 'SWIM') {
        _titleController.text =
            isEn ? 'Swim Technique & Endurance' : 'Schwimmen Technik & Ausdauer';
      } else if (sport == 'TRIATHLON') {
        _titleController.text = isEn
            ? 'Triathlon Brick (Bike + Run)'
            : 'Triathlon Koppeltraining (Rad + Lauf)';
      } else if (sport == 'STRENGTH') {
        _titleController.text =
            isEn ? 'Core & Strength Training' : 'Stabi & Krafttraining';
      } else if (sport == 'OTHER') {
        _titleController.text =
            isEn ? 'Recovery & Mobility' : 'Regeneration & Mobilität';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';

    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.90,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Drag Handle nur im Mobile-BottomSheet
                if (!widget.isDialogMode)
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: borderColor,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),

                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        _isRaceMode
                            ? (isEn ? 'Plan Race / Event' : 'Wettkampf / Rennen planen')
                            : (isEn ? 'Plan Workout' : 'Training planen'),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: primaryText,
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const BetaBugReportIconButton(),
                        IconButton(
                          icon: Icon(Icons.close, color: secondaryText),
                          tooltip: isEn ? 'Close' : 'Schließen',
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Modus-Umschaltung: Training vs. Wettkampf
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment<bool>(
                      value: false,
                      icon: const Icon(Icons.fitness_center, size: 16),
                      label: Text(
                        isEn ? 'Plan Workout' : 'Training planen',
                        key: const Key('planner_mode_training'),
                      ),
                    ),
                    ButtonSegment<bool>(
                      value: true,
                      icon: const Icon(Icons.emoji_events_outlined, size: 16),
                      label: Text(
                        isEn ? 'Race / Event' : 'Wettkampf / Rennen',
                        key: const Key('planner_mode_race'),
                      ),
                    ),
                  ],
                  selected: {_isRaceMode},
                  onSelectionChanged: (set) {
                    if (set.isNotEmpty) {
                      setState(() => _isRaceMode = set.first);
                    }
                  },
                ),
                const SizedBox(height: 16),

                // Datumsauswahl (strikt dd.mm.yy)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: subtleBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.calendar_today, color: accent, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEn ? 'Date' : 'Datum',
                              style:
                                  TextStyle(color: secondaryText, fontSize: 12),
                            ),
                            Text(
                              _formatDdMmYy(_selectedDate),
                              style: TextStyle(
                                color: primaryText,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        key: const Key('plan_date_picker_button'),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _selectedDate,
                            firstDate: DateTime(2025),
                            lastDate: DateTime(2030),
                          );
                          if (picked != null && mounted) {
                            setState(() => _selectedDate = picked);
                          }
                        },
                        child: Text(
                          isEn ? 'Change' : 'Ändern',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Sportart-Auswahl (strikte COLOR_SYSTEM_V1 Sportarten-Farben, kein Volt im Light Mode)
                Text(
                  isEn ? 'Sport' : 'Sportart',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _sportChip(
                      'TRIATHLON',
                      isEn ? 'Triathlon / Brick' : 'Triathlon / Koppel',
                      null,
                      isDark: isDark,
                      isEn: isEn,
                    ),
                    _sportChip(
                      'BIKE',
                      isEn ? 'Bike' : 'Rad',
                      Icons.directions_bike,
                      isDark: isDark,
                      isEn: isEn,
                    ),
                    _sportChip(
                      'RUN',
                      isEn ? 'Run' : 'Laufen',
                      Icons.directions_run,
                      isDark: isDark,
                      isEn: isEn,
                    ),
                    _sportChip(
                      'SWIM',
                      isEn ? 'Swim' : 'Schwimmen',
                      Icons.pool,
                      isDark: isDark,
                      isEn: isEn,
                    ),
                    _sportChip(
                      'STRENGTH',
                      isEn ? 'Strength' : 'Kraft',
                      Icons.fitness_center,
                      isDark: isDark,
                      isEn: isEn,
                    ),
                    _sportChip(
                      'OTHER',
                      isEn ? 'Other' : 'Sonstiges',
                      Icons.sports,
                      isDark: isDark,
                      isEn: isEn,
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // MODUS 1: WETTKAMPF-PLANUNG
                if (_isRaceMode) ...[
                  Text(
                    isEn ? 'Race Priority' : 'Priorität des Rennens',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: primaryText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<RacePriority>(
                    segments: [
                      ButtonSegment<RacePriority>(
                        value: RacePriority.a,
                        label: Text(
                          isEn ? 'A-Goal' : 'A-Hauptziel',
                          key: const Key('race_priority_A'),
                        ),
                        icon: Icon(Icons.star, color: accent, size: 16),
                      ),
                      ButtonSegment<RacePriority>(
                        value: RacePriority.b,
                        label: Text(
                          isEn ? 'B-Prep' : 'B-Vorbereitung',
                          key: const Key('race_priority_B'),
                        ),
                      ),
                      ButtonSegment<RacePriority>(
                        value: RacePriority.c,
                        label: Text(
                          isEn ? 'C-Test' : 'C-Testrennen',
                          key: const Key('race_priority_C'),
                        ),
                      ),
                    ],
                    selected: {_racePriority},
                    onSelectionChanged: (set) {
                      if (set.isNotEmpty) {
                        setState(() => _racePriority = set.first);
                      }
                    },
                  ),
                  const SizedBox(height: 14),

                  TextFormField(
                    key: const Key('race_title_field'),
                    controller: _raceTitleController,
                    style: TextStyle(color: primaryText),
                    decoration: InputDecoration(
                      labelText: isEn ? 'Race name' : 'Name des Wettkampfs',
                      hintText: isEn
                          ? 'e.g. Challenge Roth, Berlin Marathon'
                          : 'z. B. Challenge Roth, Berlin Marathon',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (val) => val == null || val.trim().isEmpty
                        ? (isEn
                            ? 'Please enter a race name'
                            : 'Bitte Wettkampf-Namen eingeben')
                        : null,
                  ),
                  const SizedBox(height: 14),

                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: const Key('race_distance_field'),
                          controller: _raceDistanceController,
                          style: TextStyle(color: primaryText),
                          decoration: InputDecoration(
                            labelText:
                                isEn ? 'Distance / Format' : 'Distanz / Format',
                            hintText: isEn
                                ? 'Half distance, Marathon'
                                : 'Mitteldistanz, Marathon',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          key: const Key('race_target_time_field'),
                          controller: _raceTargetTimeController,
                          style: TextStyle(color: primaryText),
                          decoration: InputDecoration(
                            labelText: isEn
                                ? 'Target time (opt.)'
                                : 'Zielzeit (opt.)',
                            hintText: '04:30:00',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  TextFormField(
                    controller: _raceNotesController,
                    style: TextStyle(color: primaryText),
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: isEn
                          ? 'Race tactics & notes (optional)'
                          : 'Renntaktik & Notizen (optional)',
                      hintText: isEn
                          ? 'Pacing strategy, nutrition plan, gear'
                          : 'Pacing-Strategie, Verpflegungsplan, Ausrüstung',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 20),

                  ElevatedButton.icon(
                    key: const Key('race_save_button'),
                    onPressed: _isSaving ? null : () => _saveRace(isEn: isEn),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: onAccent,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: _isSaving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: onAccent,
                            ),
                          )
                        : const Icon(Icons.emoji_events),
                    label: Text(
                      _isSaving
                          ? (isEn ? 'Saving...' : 'Speichere...')
                          : (isEn
                              ? 'Plan ${_racePriority.name.toUpperCase()}-Race'
                              : '${_racePriority.name.toUpperCase()}-Wettkampf planen'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ] else ...[
                  // MODUS 2: NORMALES TRAINING / KOPPEL-EINHEIT
                  TextFormField(
                    controller: _titleController,
                    style: TextStyle(color: primaryText),
                    decoration: InputDecoration(
                      labelText:
                          isEn ? 'Workout title' : 'Titel der Einheit',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (val) => val == null || val.trim().isEmpty
                        ? (isEn ? 'Please enter a title' : 'Bitte Titel eingeben')
                        : null,
                  ),
                  const SizedBox(height: 14),

                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _durationMinutesController,
                          keyboardType: TextInputType.number,
                          style: TextStyle(color: primaryText),
                          decoration: InputDecoration(
                            labelText:
                                isEn ? 'Duration (min)' : 'Dauer (Minuten)',
                            border: const OutlineInputBorder(),
                          ),
                          validator: (val) {
                            final parsed = int.tryParse(val ?? '');
                            if (parsed == null || parsed <= 0) {
                              return isEn
                                  ? 'Enter valid duration'
                                  : 'Gültige Dauer angeben';
                            }
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _distanceKmController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          style: TextStyle(color: primaryText),
                          decoration: InputDecoration(
                            labelText: isEn
                                ? 'Distance (km, opt.)'
                                : 'Distanz (km, opt.)',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  DropdownButtonFormField<String>(
                    initialValue: _intensity,
                    dropdownColor: cardBg,
                    style: TextStyle(color: primaryText),
                    decoration: InputDecoration(
                      labelText: isEn ? 'Intensity' : 'Intensität',
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'EASY',
                        child: Text(
                          isEn
                              ? 'Easy / Recovery (Z1–Z2)'
                              : 'Locker / Erholung (Z1–Z2)',
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'MODERATE',
                        child: Text(
                          isEn
                              ? 'Moderate / Endurance (Z2–Z3)'
                              : 'Moderat / GA1 (Z2–Z3)',
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'HARD',
                        child: Text(
                          isEn
                              ? 'Hard / Tempo / Threshold (Z4)'
                              : 'Hart / Tempo / Schwelle (Z4)',
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'INTERVALS',
                        child: Text(
                          isEn
                              ? 'Intervals / HIIT (Z5+)'
                              : 'Intervalle / HIIT (Z5+)',
                        ),
                      ),
                    ],
                    onChanged: (val) =>
                        setState(() => _intensity = val ?? 'MODERATE'),
                  ),
                  const SizedBox(height: 14),

                  TextFormField(
                    controller: _descriptionController,
                    style: TextStyle(color: primaryText),
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: isEn
                          ? 'Notes / Description (optional)'
                          : 'Notizen / Beschreibung (optional)',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Aus Vorlage wählen oder im Builder bauen
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(
                            Icons.library_books_outlined,
                            size: 16,
                          ),
                          label: Text(
                            isEn ? 'From Library' : 'Aus Vorlage',
                            style: const TextStyle(fontSize: 12),
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                            Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => WorkoutTemplateLibraryScreen(
                                  athleteId: widget.athleteId,
                                  targetLocalDate: DateFormat('yyyy-MM-dd')
                                      .format(_selectedDate),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon:
                              const Icon(Icons.construction_outlined, size: 16),
                          label: Text(
                            isEn ? 'Open Builder' : 'Im Builder bauen',
                            style: const TextStyle(fontSize: 12),
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                            Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => WorkoutBuilderScreen(
                                  sport: _sport,
                                  athleteId: widget.athleteId,
                                  targetLocalDate: DateFormat('yyyy-MM-dd')
                                      .format(_selectedDate),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  ElevatedButton(
                    onPressed:
                        _isSaving ? null : () => _saveWorkout(isEn: isEn),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: onAccent,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: _isSaving
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: onAccent,
                            ),
                          )
                        : Text(
                            isEn ? 'Save Workout' : 'Einheit speichern',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Rendert einen Sportart-Auswahlchip gemäß `COLOR_SYSTEM_V1.md` (kein Marken-Volt im Light Mode).
  Widget _sportChip(
    String sport,
    String label,
    IconData? icon, {
    required bool isDark,
    required bool isEn,
  }) {
    final isSelected = _sport == sport;
    final sportColor = AppColors.resolveSportColor(sport, isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);

    Widget avatarWidget;
    if (sport == 'TRIATHLON') {
      avatarWidget = const SizedBox(
        width: 18,
        height: 18,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: TriathlonCombinedIcon(size: 16),
        ),
      );
    } else {
      avatarWidget = Icon(
        icon ?? Icons.sports,
        size: 16,
        color: isSelected ? AppColors.white : sportColor,
      );
    }

    return ChoiceChip(
      avatar: avatarWidget,
      showCheckmark: false,
      label: Text(label),
      selected: isSelected,
      selectedColor: sportColor,
      backgroundColor: subtleBg,
      side: BorderSide(color: isSelected ? sportColor : borderColor),
      labelStyle: TextStyle(
        color: isSelected ? AppColors.white : primaryText,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
      ),
      onSelected: (_) => _onSportChanged(sport, isEn: isEn),
    );
  }

  /// Speichert einen Wettkampf sowohl in `users/{uid}/races` als auch als Kalendereintrag.
  Future<void> _saveRace({required bool isEn}) async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    try {
      final currentUid = ref.read(authStateChangesProvider).valueOrNull?.uid ??
          widget.athleteId;
      final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
      final displayDate = _formatDdMmYy(_selectedDate);

      int? targetTimeSec;
      if (_raceTargetTimeController.text.trim().isNotEmpty) {
        final parts = _raceTargetTimeController.text.trim().split(':');
        if (parts.length == 3) {
          final h = int.tryParse(parts[0]) ?? 0;
          final m = int.tryParse(parts[1]) ?? 0;
          final s = int.tryParse(parts[2]) ?? 0;
          targetTimeSec = h * 3600 + m * 60 + s;
        } else if (parts.length == 2) {
          final m = int.tryParse(parts[0]) ?? 0;
          final s = int.tryParse(parts[1]) ?? 0;
          targetTimeSec = m * 60 + s;
        }
      }

      final race = Race(
        id: '',
        userId: widget.athleteId,
        title: _raceTitleController.text.trim(),
        date: dateStr,
        sport: _sport,
        distanceLabel: _raceDistanceController.text.trim().isNotEmpty
            ? _raceDistanceController.text.trim()
            : null,
        priority: _racePriority,
        targetTimeSec: targetTimeSec,
        notes: _raceNotesController.text.trim().isNotEmpty
            ? _raceNotesController.text.trim()
            : null,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final raceRepo = ref.read(raceRepositoryProvider);
      await raceRepo.saveRace(race);

      final planned = PlannedWorkout(
        id: '',
        athleteId: widget.athleteId,
        createdBy: currentUid,
        localDate: dateStr,
        sport: _sport,
        title: '${race.priorityCode}-WETTKAMPF: ${race.title}',
        description: race.distanceLabel != null
            ? '${race.distanceLabel} · ${race.notes ?? ""}'
            : race.notes,
        plannedDurationSec: targetTimeSec ?? 7200,
        status: 'PLANNED',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final workoutRepo = ref.read(plannedWorkoutRepositoryProvider);
      await workoutRepo.create(planned);

      ref.invalidate(homeDashboardProvider(widget.athleteId));
      ref.invalidate(athleteCurrentWeekWorkoutsProvider(widget.athleteId));
      ref.invalidate(athleteCurrentMonthWorkoutsProvider(widget.athleteId));
      ref.invalidate(weekSummaryProvider(widget.athleteId));

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? '${race.priorityCode}-Race "${race.title}" scheduled for $displayDate.'
                  : '${race.priorityCode}-Wettkampf „${race.title}“ für $displayDate eingeplant.',
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('[CreateWorkoutDialog] Fehler beim Speichern des Rennens: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Error saving race: $e'
                  : 'Fehler beim Speichern des Wettkampfs: $e',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Speichert eine neue geplante Trainingseinheit in Firestore.
  Future<void> _saveWorkout({required bool isEn}) async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    try {
      final currentUid = ref.read(authStateChangesProvider).valueOrNull?.uid ??
          widget.athleteId;
      final durationMin = int.parse(_durationMinutesController.text.trim());
      final distanceKm = double.tryParse(
        _distanceKmController.text.trim().replaceAll(',', '.'),
      );
      final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
      final displayDate = _formatDdMmYy(_selectedDate);

      // Grobe Belastungs-Schätzung für manuelle Schnelleingabe
      double loadEst = durationMin.toDouble();
      if (_intensity == 'EASY') loadEst = durationMin * 0.6;
      if (_intensity == 'HARD') loadEst = durationMin * 1.2;
      if (_intensity == 'INTERVALS') loadEst = durationMin * 1.4;

      final workout = PlannedWorkout(
        id: '',
        athleteId: widget.athleteId,
        createdBy: currentUid,
        localDate: dateStr,
        sport: _sport,
        title: _titleController.text.trim(),
        description: _descriptionController.text.trim().isNotEmpty
            ? _descriptionController.text.trim()
            : null,
        plannedDurationSec: durationMin * 60,
        plannedDistanceM: distanceKm != null ? distanceKm * 1000 : null,
        plannedLoad: loadEst,
        intensity: _intensity,
        status: 'PLANNED',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = ref.read(plannedWorkoutRepositoryProvider);
      await repo.create(workout);

      ref.invalidate(homeDashboardProvider(widget.athleteId));
      ref.invalidate(athleteCurrentWeekWorkoutsProvider(widget.athleteId));
      ref.invalidate(athleteCurrentMonthWorkoutsProvider(widget.athleteId));
      ref.invalidate(weekSummaryProvider(widget.athleteId));

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Workout scheduled for $displayDate.'
                  : 'Trainingseinheit für $displayDate geplant.',
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint(
        '[CreateWorkoutDialog] Fehler beim Speichern der Einheit: $e',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn ? 'Error saving workout: $e' : 'Fehler beim Speichern: $e',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }
}
