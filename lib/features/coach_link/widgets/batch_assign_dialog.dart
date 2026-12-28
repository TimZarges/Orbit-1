/// Datei-Header: `lib/features/coach_link/widgets/batch_assign_dialog.dart`
/// Zweck: Modal-Dialog für Coaches zur Massenzuweisung einer strukturierten Workout-Vorlage
/// (inkl. ORBIT-Katalog `R 01`–`L 32`) an mehrere ausgewählte Athleten gleichzeitig.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/coach_link/widgets/`),
/// strikt nach `docs/design/COLOR_SYSTEM_V1.md` und `dd.mm.yy`-Datumsformat.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../workout_builder/models/workout_template.dart';
import '../../workout_builder/providers/workout_templates_provider.dart';
import '../services/batch_assign_service.dart';

/// Modal-Dialog zur Massenzuweisung von Workouts an ausgewählte Athleten.
class BatchAssignDialog extends ConsumerStatefulWidget {
  /// Firebase-UID des planenden Coaches.
  final String coachId;

  /// Liste der Ziel-Athleten-UIDs.
  final List<String> athleteIds;

  /// Callback nach abgeschlossener Zuweisung.
  final VoidCallback onCompleted;

  /// Erstellt den [BatchAssignDialog].
  const BatchAssignDialog({
    super.key,
    required this.coachId,
    required this.athleteIds,
    required this.onCompleted,
  });

  /// Öffnet den Massenzuweisungs-Dialog.
  static Future<void> show(
    BuildContext context, {
    required String coachId,
    required List<String> athleteIds,
    required VoidCallback onCompleted,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => BatchAssignDialog(
        coachId: coachId,
        athleteIds: athleteIds,
        onCompleted: onCompleted,
      ),
    );
  }

  @override
  ConsumerState<BatchAssignDialog> createState() => _BatchAssignDialogState();
}

/// Zustandsklasse für Sportfilter, Vorlagenauswahl, Zieldatum und Ausführung.
class _BatchAssignDialogState extends ConsumerState<BatchAssignDialog> {
  late String _targetDate;
  String _selectedSport = 'ALL';
  WorkoutTemplate? _selectedTemplate;
  bool _isExecuting = false;

  @override
  void initState() {
    super.initState();
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    _targetDate =
        '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}';
  }

  /// Formatiert ein ISO-Datum (`yyyy-MM-dd`) ins verbindliche ORBIT-Format `dd.mm.yy`.
  String _formatDdMmYy(String isoDate) {
    final parsed = DateTime.tryParse(isoDate);
    if (parsed == null) return isoDate;
    final d = parsed.day.toString().padLeft(2, '0');
    final m = parsed.month.toString().padLeft(2, '0');
    final y = (parsed.year % 100).toString().padLeft(2, '0');
    return '$d.$m.$y';
  }

  /// Führt die Massenzuweisung über den [BatchAssignService] aus.
  Future<void> _handleExecute() async {
    if (_selectedTemplate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bitte wähle zuerst eine Workout-Vorlage aus.'),
        ),
      );
      return;
    }

    setState(() => _isExecuting = true);

    final service = BatchAssignService();
    final result = await service.assignTemplateToAthletes(
      coachId: widget.coachId,
      athleteIds: widget.athleteIds,
      template: _selectedTemplate!,
      targetLocalDate: _targetDate,
    );

    if (mounted) {
      setState(() => _isExecuting = false);
      Navigator.of(context).pop();
      widget.onCompleted();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Erfolgreich zugewiesen: ${result.successCount} Einheiten eingeplant.'
            '${result.failureCount > 0 ? " (${result.failureCount} fehlgeschlagen)" : ""}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final templatesAsync = ref.watch(workoutTemplatesProvider);
    final formattedDate = _formatDdMmYy(_targetDate);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      backgroundColor:
          isDark ? AppColors.darkElevatedSurface : AppColors.lightCardSurface,
      child: Container(
        padding: const EdgeInsets.all(24),
        constraints: const BoxConstraints(maxWidth: 540),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: subtleBg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.group_add_outlined,
                          size: 20,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Massenzuweisung',
                        style: AppTypography.title.copyWith(
                          fontSize: 18,
                          color: primaryText,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Ausgewählte Athleten: ${widget.athleteIds.length}',
                style: AppTypography.label.copyWith(color: secondaryText),
              ),
              const SizedBox(height: 16),

              // Sportart-Filterchips für schnelles Auffinden im Katalog
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final entry in const [
                      ('ALL', 'Alle'),
                      ('BIKE', 'Rad'),
                      ('RUN', 'Lauf'),
                      ('SWIM', 'Schwimmen'),
                      ('TRIATHLON', 'Triathlon'),
                      ('STRENGTH', 'Kraft'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          label: Text(
                            entry.$2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: _selectedSport == entry.$1
                                  ? FontWeight.w700
                                  : FontWeight.normal,
                              color: _selectedSport == entry.$1
                                  ? accent
                                  : primaryText,
                            ),
                          ),
                          selected: _selectedSport == entry.$1,
                          backgroundColor: subtleBg,
                          selectedColor:
                              accent.withValues(alpha: isDark ? 0.22 : 0.12),
                          checkmarkColor: accent,
                          side: BorderSide(
                            color: _selectedSport == entry.$1
                                ? accent
                                : borderColor,
                          ),
                          onSelected: (sel) {
                            if (!sel) return;
                            setState(() {
                              _selectedSport = entry.$1;
                              if (_selectedTemplate != null &&
                                  _selectedSport != 'ALL' &&
                                  _selectedTemplate!.sport.toUpperCase() !=
                                      _selectedSport) {
                                _selectedTemplate = null;
                              }
                            });
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Vorlagen-Auswahl
              Text(
                'Vorlage auswählen:',
                style: AppTypography.body.copyWith(
                  fontWeight: FontWeight.bold,
                  color: primaryText,
                ),
              ),
              const SizedBox(height: 8),
              templatesAsync.when(
                data: (templates) {
                  final filtered = _selectedSport == 'ALL'
                      ? templates
                      : templates
                          .where(
                            (t) => t.sport.toUpperCase() == _selectedSport,
                          )
                          .toList();

                  if (filtered.isEmpty) {
                    return Text(
                      'Keine Vorlagen für diesen Filter vorhanden.',
                      style: TextStyle(color: secondaryText, fontSize: 13),
                    );
                  }

                  final validSelected = _selectedTemplate != null &&
                          filtered.any((t) => t.id == _selectedTemplate!.id)
                      ? filtered.firstWhere(
                          (t) => t.id == _selectedTemplate!.id,
                        )
                      : null;

                  return DropdownButtonFormField<WorkoutTemplate>(
                    key: ValueKey('batch_dropdown_$_selectedSport'),
                    isExpanded: true,
                    initialValue: validSelected,
                    decoration:
                        const InputDecoration(border: OutlineInputBorder()),
                    hint: const Text('Vorlage wählen...'),
                    items: filtered.map((tmpl) {
                      return DropdownMenuItem<WorkoutTemplate>(
                        value: tmpl,
                        child: Text(
                          '${tmpl.displayTitleWithCode} (${tmpl.sport})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (val) => setState(() => _selectedTemplate = val),
                  );
                },
                loading: () => const LinearProgressIndicator(),
                error: (err, _) => Text('Fehler: $err'),
              ),
              const SizedBox(height: 16),

              // Datumsauswahl (dd.mm.yy)
              InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: DateTime.tryParse(_targetDate) ?? DateTime.now(),
                    firstDate: DateTime.now().subtract(const Duration(days: 7)),
                    lastDate: DateTime.now().add(const Duration(days: 90)),
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _targetDate =
                          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                    });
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
                        'Datum: $formattedDate',
                        style: AppTypography.body.copyWith(color: primaryText),
                      ),
                      Icon(Icons.calendar_month, size: 20, color: accent),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Vorschau-Box
              if (_selectedTemplate != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: accent.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.preview_outlined, size: 20, color: accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Vorschau: ${widget.athleteIds.length} Athleten erhalten „${_selectedTemplate!.displayTitleWithCode}“ am $formattedDate.',
                          style: AppTypography.body.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // Aktionen
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Abbrechen'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _isExecuting || _selectedTemplate == null
                        ? null
                        : _handleExecute,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: onAccent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: _isExecuting
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: onAccent,
                            ),
                          )
                        : const Text(
                            'Jetzt zuweisen',
                            style: TextStyle(fontWeight: FontWeight.bold),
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
