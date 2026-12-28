/// Datei-Header: `lib/features/chat/widgets/activity_share_picker_sheet.dart`
/// Zweck: Modal-Sheet zur Auswahl einer absolvierten Aktivität oder einer geplanten
/// Trainingseinheit zum Teilen als eingebettete Karte im 1:1-Chat gemäß
/// `docs/design/COLOR_SYSTEM_V1.md` (ORBIT V2.0.0 Phase 2.6).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/chat/widgets/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../activities/models/activity.dart';
import '../../activities/widgets/activity_gpx_or_pictogram_badge.dart';
import '../models/chat_message.dart';

/// Ergebnis der Einheits-Auswahl für den 1:1-Chat (absolviert ODER geplant).
class ChatTrainingShareSelection {
  /// Optional ausgewählte absolvierte Aktivität.
  final ActivityShareSnapshot? activity;

  /// Optional ausgewählte geplante Einheit.
  final PlannedWorkoutShareSnapshot? plannedWorkout;

  /// Erstellt eine [ChatTrainingShareSelection].
  const ChatTrainingShareSelection({this.activity, this.plannedWorkout});
}

/// Modal-Sheet zum Anhängen einer absolvierten Aktivität oder geplanten Einheit im Chat.
class ActivitySharePickerSheet extends StatefulWidget {
  /// UID des Athleten, dessen Einheiten geladen werden.
  final String athleteId;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Callback bei Auswahl einer absolvierten Aktivität (Abwärtskompatibilität).
  final ValueChanged<ActivityShareSnapshot>? onSelect;

  /// Callback bei Auswahl einer absolvierten oder geplanten Einheit.
  final ValueChanged<ChatTrainingShareSelection>? onSelectTraining;

  /// Erstellt das [ActivitySharePickerSheet].
  const ActivitySharePickerSheet({
    super.key,
    required this.athleteId,
    this.languageCode = 'de',
    this.onSelect,
    this.onSelectTraining,
  });

  /// Öffnet das Sheet und liefert eine [ActivityShareSnapshot] zurück (Legacy-Aufruf).
  static Future<ActivityShareSnapshot?> show(
    BuildContext context,
    String athleteId, {
    String languageCode = 'de',
  }) async {
    final res = await showTrainingPicker(
      context,
      athleteId,
      languageCode: languageCode,
    );
    return res?.activity;
  }

  /// Öffnet das Sheet für absolvierte Aktivitäten und geplante Trainingseinheiten.
  ///
  /// Begrenzt die maximale Breite am Desktop/Web auf `560px` für eine aufgeräumte Darstellung.
  static Future<ChatTrainingShareSelection?> showTrainingPicker(
    BuildContext context,
    String athleteId, {
    String languageCode = 'de',
  }) {
    return showModalBottomSheet<ChatTrainingShareSelection>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: Colors.transparent,
      builder: (ctx) => ActivitySharePickerSheet(
        athleteId: athleteId,
        languageCode: languageCode,
        onSelectTraining: (selection) => Navigator.of(ctx).pop(selection),
      ),
    );
  }

  @override
  State<ActivitySharePickerSheet> createState() =>
      _ActivitySharePickerSheetState();
}

/// Zustandsklasse für Tab-Umschaltung (Absolviert vs. Geplant) mit gecachten Firestore-Streams.
class _ActivitySharePickerSheetState extends State<ActivitySharePickerSheet> {
  bool _showPlanned = false;
  late Stream<QuerySnapshot> _activitiesStream;
  late Stream<QuerySnapshot> _plannedStream;

  @override
  void initState() {
    super.initState();
    _initStreams();
  }

  @override
  void didUpdateWidget(covariant ActivitySharePickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.athleteId != widget.athleteId) {
      _initStreams();
    }
  }

  /// Erstellt die Firestore-Streams einmalig statt bei jedem Tab-Wechsel oder `build()`.
  void _initStreams() {
    _activitiesStream = FirebaseFirestore.instance
        .collection('activities')
        .where('athleteId', isEqualTo: widget.athleteId)
        .orderBy('startTimeUtc', descending: true)
        .limit(20)
        .snapshots();
    _plannedStream = FirebaseFirestore.instance
        .collection('plannedWorkouts')
        .where('athleteId', isEqualTo: widget.athleteId)
        .orderBy('localDate', descending: true)
        .limit(20)
        .snapshots();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = widget.languageCode == 'en';
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.68,
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: borderColor,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              isEn ? 'Share session in chat' : 'Einheit im Chat teilen',
              style: AppTypography.title.copyWith(
                fontSize: 18,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isEn
                  ? 'Select a completed activity or planned workout to attach.'
                  : 'Wähle eine absolvierte Aktivität oder geplante Einheit als Karte aus.',
              style: AppTypography.label.copyWith(color: secondaryText),
            ),
            const SizedBox(height: 12),

            // Umschalter Absolviert vs. Geplant
            SegmentedButton<bool>(
              segments: [
                ButtonSegment<bool>(
                  value: false,
                  icon: const Icon(Icons.directions_run_rounded, size: 16),
                  label: Text(isEn ? 'Completed' : 'Absolviert'),
                ),
                ButtonSegment<bool>(
                  value: true,
                  icon: const Icon(Icons.event_note_outlined, size: 16),
                  label: Text(isEn ? 'Planned' : 'Geplant'),
                ),
              ],
              selected: {_showPlanned},
              onSelectionChanged: (s) {
                if (s.isNotEmpty) setState(() => _showPlanned = s.first);
              },
            ),
            const SizedBox(height: 12),

            Expanded(
              child: _showPlanned
                  ? _buildPlannedList(
                      isDark: isDark,
                      isEn: isEn,
                      primaryText: primaryText,
                      secondaryText: secondaryText,
                      accent: accent,
                    )
                  : _buildActivitiesList(
                      isDark: isDark,
                      isEn: isEn,
                      primaryText: primaryText,
                      secondaryText: secondaryText,
                      accent: accent,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// Rendert die Liste absolvierter Aktivitäten des Athleten.
  Widget _buildActivitiesList({
    required bool isDark,
    required bool isEn,
    required Color primaryText,
    required Color secondaryText,
    required Color accent,
  }) {
    return StreamBuilder<QuerySnapshot>(
      stream: _activitiesStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: accent));
        }
        if (snapshot.hasError) {
          return Center(
            child: Text(
              isEn
                  ? 'Could not load activities.'
                  : 'Aktivitäten konnten nicht geladen werden.',
              style: AppTypography.body.copyWith(
                color: AppColors.statusError(isDark: isDark),
              ),
            ),
          );
        }

        final docs = snapshot.data?.docs ?? [];
        if (docs.isEmpty) {
          return Center(
            child: Text(
              isEn ? 'No activities found.' : 'Keine Aktivitäten vorhanden.',
              style: AppTypography.body.copyWith(color: secondaryText),
            ),
          );
        }

        return ListView.separated(
          itemCount: docs.length,
          separatorBuilder: (_, __) => Divider(
            height: 1,
            color: AppColors.cardBorderFor(isDark: isDark),
          ),
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data() as Map<String, dynamic>;
            final title = data['title'] as String? ?? 'Training';
            final sport = data['sport'] as String? ?? 'OTHER';
            final date = data['localDate'] as String? ?? '';
            final durationSec = (data['durationSec'] as num?)?.toInt() ?? 0;
            final distanceM = (data['distanceM'] as num?)?.toDouble() ?? 0.0;
            final summary = data['summary'] as Map<String, dynamic>? ?? {};

            final gpxPreview =
                GpxPreviewPoint.parseList(data['gpxPreviewPoints']);

            final snapshotObj = ActivityShareSnapshot(
              activityId: doc.id,
              title: title,
              sport: sport,
              date: date,
              durationSec: durationSec,
              distanceM: distanceM,
              avgPowerW: (summary['avgPowerW'] as num?)?.toDouble(),
              avgHr: (summary['avgHr'] as num?)?.toDouble(),
              gpxPreviewPoints: gpxPreview,
            );
            final sportColor =
                AppColors.resolveSportColor(sport, isDark: isDark);

            return ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: sportColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_getSportIcon(sport), color: sportColor, size: 20),
              ),
              title: Text(
                title,
                style: AppTypography.body.copyWith(
                  fontWeight: FontWeight.bold,
                  color: primaryText,
                ),
              ),
              subtitle: Text(
                '${snapshotObj.formattedDateDdMmYy} · ${snapshotObj.formattedDuration}${distanceM > 0 ? ' · ${snapshotObj.formattedDistance}' : ''}',
                style: AppTypography.label.copyWith(color: secondaryText),
              ),
              trailing: ActivityGpxOrPictogramBadge(
                sport: sport,
                gpxPreviewPoints: gpxPreview,
                width: 58,
                height: 44,
                keySuffix: 'picker_${doc.id}',
              ),
              onTap: () {
                widget.onSelect?.call(snapshotObj);
                widget.onSelectTraining?.call(
                  ChatTrainingShareSelection(activity: snapshotObj),
                );
              },
            );
          },
        );
      },
    );
  }

  /// Rendert die Liste geplanter Trainingseinheiten des Athleten.
  Widget _buildPlannedList({
    required bool isDark,
    required bool isEn,
    required Color primaryText,
    required Color secondaryText,
    required Color accent,
  }) {
    return StreamBuilder<QuerySnapshot>(
      stream: _plannedStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: accent));
        }
        if (snapshot.hasError) {
          return Center(
            child: Text(
              isEn
                  ? 'Could not load planned workouts.'
                  : 'Geplante Einheiten konnten nicht geladen werden.',
              style: AppTypography.body.copyWith(
                color: AppColors.statusError(isDark: isDark),
              ),
            ),
          );
        }

        final docs = snapshot.data?.docs ?? [];
        if (docs.isEmpty) {
          return Center(
            child: Text(
              isEn
                  ? 'No planned workouts found.'
                  : 'Keine geplanten Einheiten vorhanden.',
              style: AppTypography.body.copyWith(color: secondaryText),
            ),
          );
        }

        return ListView.separated(
          itemCount: docs.length,
          separatorBuilder: (_, __) => Divider(
            height: 1,
            color: AppColors.cardBorderFor(isDark: isDark),
          ),
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data() as Map<String, dynamic>;
            final title = data['title'] as String? ?? 'Training';
            final sport = data['sport'] as String? ?? 'BIKE';
            final date = data['localDate'] as String? ?? '';
            final durationSec =
                (data['plannedDurationSec'] as num?)?.toInt() ?? 0;
            final plannedLoad = (data['plannedLoad'] as num?)?.toDouble();

            final snapshotObj = PlannedWorkoutShareSnapshot(
              plannedWorkoutId: doc.id,
              title: title,
              sport: sport,
              date: date,
              plannedDurationSec: durationSec,
              plannedLoad: plannedLoad,
            );
            final sportColor =
                AppColors.resolveSportColor(sport, isDark: isDark);

            return ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: sportColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.event_note_outlined,
                  color: sportColor,
                  size: 20,
                ),
              ),
              title: Text(
                title,
                style: AppTypography.body.copyWith(
                  fontWeight: FontWeight.bold,
                  color: primaryText,
                ),
              ),
              subtitle: Text(
                '${snapshotObj.formattedDateDdMmYy} · ${snapshotObj.formattedDuration}',
                style: AppTypography.label.copyWith(color: secondaryText),
              ),
              trailing: Icon(Icons.send_rounded, size: 18, color: accent),
              onTap: () {
                widget.onSelectTraining?.call(
                  ChatTrainingShareSelection(plannedWorkout: snapshotObj),
                );
              },
            );
          },
        );
      },
    );
  }

  /// Liefert das passende Sportart-Icon.
  IconData _getSportIcon(String sport) {
    switch (sport.toUpperCase()) {
      case 'BIKE':
        return Icons.directions_bike_rounded;
      case 'RUN':
        return Icons.directions_run_rounded;
      case 'SWIM':
        return Icons.pool_rounded;
      case 'TRIATHLON':
        return Icons.sports_score_rounded;
      default:
        return Icons.fitness_center_rounded;
    }
  }
}
