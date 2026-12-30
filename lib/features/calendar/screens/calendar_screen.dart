/// Datei-Header: `lib/features/calendar/screens/calendar_screen.dart`
/// Zweck: Haupt-Kalender-Screen von ORBIT mit responsivem 7-Spalten-Desktop-Wochenboard
/// (Drag & Drop für geplante Einheiten & Vorlagen + ein-/ausklappbare Workout-Datenbank-Seitenleiste),
/// ergonomischer Mobile-Wochenliste, Monats- und Listenansicht im Clean Professional Design.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/calendar/screens/`),
/// nutzt `ListView.builder`, `const`-Konstruktoren und granulare Riverpod-Selektoren.
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/config/release_config.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/utils/country_date_time_formatter.dart';
import '../../activities/models/activity.dart';
import '../../activities/providers/activities_provider.dart';
import '../../activities/screens/activity_detail_screen.dart';
import '../../coach_link/providers/athlete_context_provider.dart';
import '../../home/providers/home_dashboard_provider.dart';
import '../../home/widgets/home_recent_activity_card.dart';
import '../../notifications/widgets/notification_bell_icon_button.dart';
import '../../profile/models/athlete_training_context.dart';
import '../../profile/widgets/user_avatar_circle.dart';
import '../../settings/providers/settings_provider.dart';
import '../../workout_builder/models/workout_template.dart';
import '../../workout_builder/providers/workout_templates_provider.dart';
import '../../workout_builder/repositories/workout_template_repository.dart';
import '../../workout_builder/screens/workout_template_library_screen.dart';
import '../../workout_builder/widgets/orbit_workout_code_badge.dart';
import '../../workout_builder/widgets/v2_schedule_workout_dialog.dart';
import '../../workout_builder/widgets/workout_profile_chart.dart';
import '../models/planned_workout.dart';
import '../providers/calendar_provider.dart';
import '../services/calendar_ics_service.dart';
import '../services/ics_download_helper.dart';
import '../widgets/create_workout_dialog.dart';
import '../widgets/workout_card.dart';
import '../widgets/workout_detail_sheet.dart';

/// Haupt-Kalender-Screen von ORBIT (Woche, Monat und Liste).
///
/// Was:
/// - **Desktop (`>= 980px`) in der Wochenansicht (V2):** Rendert ein echtes 7-Spalten-Wochenboard
///   (`Mo`–`So` nebeneinander) mit `DragTarget<Object>` pro Tagesspalte (Drag & Drop bestehender
///   [PlannedWorkout]-Karten auf einen anderen Wochentag + Drag & Drop / 1-Klick-Zuweisung aus der
///   ein-/ausklappbaren rechten Workout-Datenbank-Seitenleiste `R 01`–`L 32`).
/// - **Mobile (`< 980px`):** Ergonomische vertikale Wochen-/Tagesliste mit `+`-Button und schnellem
///   Zugriff auf die Vorlagen-Datenbank.
class CalendarScreen extends ConsumerStatefulWidget {
  /// Optionale ID des Athleten. Falls `null`, wird der aktive Kontext verwendet.
  final String? athleteId;

  /// Blendet die obere Statusbar-Einrückung der AppBar aus, falls übergeordnet
  /// bereits eine Leiste (z. B. Coach-Athleten-Auswahl) mit `SafeArea` sitzt.
  final bool hideSafeAreaTop;

  /// Erstellt den [CalendarScreen].
  const CalendarScreen({
    super.key,
    this.athleteId,
    this.hideSafeAreaTop = false,
  });

  /// Filtert und sortiert alle absolvierten Einheiten eines Kalendertags
  /// strikt chronologisch aufsteigend nach Startzeit (`startTimeUtc` ASC):
  /// morgens/früheste Einheit oben, spätere/abends unten.
  static List<Activity> sortActivitiesForDay(
    Iterable<Activity> activities,
    String dayIso,
  ) {
    final list = activities.where((a) => a.localDate == dayIso).toList();
    list.sort((a, b) {
      final timeCmp = a.startTimeUtc.compareTo(b.startTimeUtc);
      if (timeCmp != 0) return timeCmp;
      return a.id.compareTo(b.id);
    });
    return list;
  }

  /// Filtert und sortiert alle geplanten Einheiten eines Kalendertags nach
  /// persistenter Tages-Reihenfolge (`sortOrder` ASC, Fallback `createdAt`).
  static List<PlannedWorkout> sortPlannedWorkoutsForDay(
    Iterable<PlannedWorkout> workouts,
    String dayIso,
  ) {
    final list = workouts.where((w) => w.localDate == dayIso).toList();
    list.sort(PlannedWorkout.compareWithinDay);
    return list;
  }

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

/// Zustandsklasse für Desktop-Seitenleiste, Vorlagen-Filterung und Drag-&-Drop-Aktionen.
class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  bool _showTemplateSidebar = true;
  String _sidebarSearchQuery = '';
  String _sidebarSportFilter = 'ALL';
  final TextEditingController _sidebarSearchController =
      TextEditingController();

  @override
  void dispose() {
    _sidebarSearchController.dispose();
    super.dispose();
  }

  /// Formatiert ein [DateTime] im verbindlichen ORBIT-Format `dd.mm.yy`.
  String _formatDdMmYy(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = (dt.year % 100).toString().padLeft(2, '0');
    return '$d.$m.$y';
  }

  /// Konvertiert ein [DateTime] in den Firestore-Datumsschlüssel `yyyy-MM-dd`.
  String _toIsoDateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Ermittelt die echte aktuelle Nutzer-UID aus Firebase Auth (mit sicherem Test-Fallback).
  String _resolveCurrentUid(String fallbackAthleteId) {
    if (Firebase.apps.isNotEmpty) {
      try {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null && uid.isNotEmpty) return uid;
      } catch (e) {
        debugPrint('[CalendarScreen] Auth-UID Fallback: $e');
      }
    }
    return fallbackAthleteId;
  }

  /// Invalidiert alle Kalender- und Dashboard-Provider für den betroffenen Athleten.
  void _invalidateAthleteWorkouts(String athleteId) {
    ref.invalidate(homeDashboardProvider(athleteId));
    ref.invalidate(athleteCurrentWeekWorkoutsProvider(athleteId));
    ref.invalidate(athleteCurrentMonthWorkoutsProvider(athleteId));
    ref.invalidate(weekSummaryProvider(athleteId));
  }

  /// Verschiebt ein bestehendes [PlannedWorkout] per Drag & Drop auf einen anderen Wochentag.
  Future<void> _handleRescheduleWorkout({
    required PlannedWorkout workout,
    required DateTime targetDay,
    required String activeAthleteId,
    required bool isEn,
  }) async {
    final newDateIso = _toIsoDateKey(targetDay);
    if (workout.localDate == newDateIso) return;
    try {
      final repo = ref.read(plannedWorkoutRepositoryProvider);
      await repo.reschedule(workoutId: workout.id, newLocalDate: newDateIso);
      _invalidateAthleteWorkouts(activeAthleteId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(
              isEn
                  ? 'Moved "${workout.title}" to ${_formatDdMmYy(targetDay)}.'
                  : '„${workout.title}“ auf ${_formatDdMmYy(targetDay)} verschoben.',
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('[CalendarScreen] Verschieben fehlgeschlagen: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn ? 'Could not move workout: $e' : 'Fehler beim Verschieben: $e',
            ),
          ),
        );
      }
    }
  }

  /// Verschiebt eine geplante Einheit innerhalb desselben Kalendertags um
  /// `delta` (`-1` = nach oben, `+1` = nach unten) und persistiert die neuen
  /// `sortOrder`-Werte atomar per Firestore-Batch.
  Future<void> _handleReorderWorkoutWithinDay({
    required List<PlannedWorkout> dayWorkouts,
    required int index,
    required int delta,
    required String activeAthleteId,
    required bool isEn,
  }) async {
    final targetIndex = index + delta;
    if (index < 0 ||
        index >= dayWorkouts.length ||
        targetIndex < 0 ||
        targetIndex >= dayWorkouts.length) {
      return;
    }

    final reordered = List<PlannedWorkout>.from(dayWorkouts);
    final moved = reordered.removeAt(index);
    reordered.insert(targetIndex, moved);

    try {
      await ref
          .read(plannedWorkoutRepositoryProvider)
          .reorderWithinDay(reordered);
      _invalidateAthleteWorkouts(activeAthleteId);
      final effectiveId = _resolveCurrentUid(activeAthleteId);
      if (effectiveId != activeAthleteId) {
        _invalidateAthleteWorkouts(effectiveId);
      }
    } catch (e) {
      debugPrint('[CalendarScreen] Umsortieren fehlgeschlagen: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Could not reorder workouts: $e'
                  : 'Reihenfolge konnte nicht gespeichert werden: $e',
            ),
          ),
        );
      }
    }
  }

  /// Öffnet beim Zuweisen einer [WorkoutTemplate] (Drag & Drop oder 1-Klick aus
  /// der Kalender-Seitenleiste) den [V2ScheduleWorkoutDialog], sodass Serien/Sets,
  /// Intervall-Wiederholungen und Block-/Gesamtdauer per Copy-on-Schedule für
  /// diese Instanz angepasst werden können, ohne die Vorlage zu verändern.
  Future<void> _handleAssignTemplateToDay({
    required WorkoutTemplate template,
    required DateTime targetDay,
    required String activeAthleteId,
    required bool isEn,
  }) async {
    final targetIso = _toIsoDateKey(targetDay);
    final currentUid = _resolveCurrentUid(activeAthleteId);
    final effectiveAthleteId =
        activeAthleteId == 'me' ? currentUid : activeAthleteId;

    final result = await V2ScheduleWorkoutDialog.show(
      context,
      title: template.title,
      sport: template.sport,
      description: template.description,
      structure: template.structure,
      nutrition: template.nutrition,
      plannedDurationSec: template.effectiveDurationSec > 0
          ? template.effectiveDurationSec
          : 1800,
      templateId: template.id,
      preselectedAthleteId: effectiveAthleteId,
      initialLocalDate: targetIso,
      languageCode: isEn ? 'en' : 'de',
      onCreateOverride: (planned) => ref
          .read(plannedWorkoutRepositoryProvider)
          .create(planned.copyWith(templateCode: template.normalizedCode)),
    );

    if (result == null || !mounted) return;

    _invalidateAthleteWorkouts(activeAthleteId);
    if (effectiveAthleteId != activeAthleteId) {
      _invalidateAthleteWorkouts(effectiveAthleteId);
    }
    if (result.athleteId != activeAthleteId &&
        result.athleteId != effectiveAthleteId) {
      _invalidateAthleteWorkouts(result.athleteId);
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(
          isEn
              ? 'Scheduled "${template.title}" for ${result.athleteName} (${result.localDate}).'
              : '„${template.title}“ für ${result.athleteName} (${result.localDate}) eingeplant.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String activeAthleteId =
        widget.athleteId ?? (ref.watch(viewedAthleteIdProvider) ?? 'me');
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';
    final countryCode = ref.watch(
      settingsControllerProvider.select((s) => s.countryCode),
    );
    final isV2Enabled = ref.watch(
      releaseConfigProvider.select((cfg) => cfg.isV2Enabled),
    );
    final selectedDate = ref.watch(selectedCalendarDateProvider);
    final viewMode = ref.watch(calendarViewModeProvider);

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isDesktop = MediaQuery.of(context).size.width >= 980;
    final trainingContext = isV2Enabled
        ? ref.watch(athleteTrainingContextProvider(activeAthleteId)).valueOrNull
        : null;

    return Scaffold(
      appBar: AppBar(
        primary: !widget.hideSafeAreaTop,
        title: Text(
          AppStrings.formatMonthYear(selectedDate, lang: lang),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          // Schnell-Sprung auf das heutige Datum
          TextButton.icon(
            key: const Key('calendar_today_button'),
            onPressed: () {
              ref.read(selectedCalendarDateProvider.notifier).state =
                  DateTime.now();
            },
            icon: const Icon(Icons.today, size: 18),
            label: Text(AppStrings.calendarToday(lang: lang)),
          ),
          // Perioden-Navigation (- / +)
          IconButton(
            key: const Key('calendar_prev_button'),
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _navigateDate(viewMode, -1),
          ),
          IconButton(
            key: const Key('calendar_next_button'),
            icon: const Icon(Icons.chevron_right),
            onPressed: () => _navigateDate(viewMode, 1),
          ),
          // Desktop: Seitenleiste für Workout-Datenbank in Woche, Monat & Liste ein-/ausblenden
          if (isV2Enabled && isDesktop)
            IconButton(
              key: const Key('calendar_toggle_template_sidebar_button'),
              icon: Icon(
                _showTemplateSidebar
                    ? Icons.view_sidebar
                    : Icons.view_sidebar_outlined,
              ),
              tooltip: isEn
                  ? 'Toggle Workout Library sidebar'
                  : 'Workout-Datenbank ein-/ausblenden',
              onPressed: () =>
                  setState(() => _showTemplateSidebar = !_showTemplateSidebar),
            ),
          // Mobile: Schnellzugriff auf Workout-Datenbank
          if (isV2Enabled && !isDesktop)
            IconButton(
              key: const Key('calendar_mobile_library_button'),
              icon: const Icon(Icons.library_books_outlined),
              tooltip: isEn ? 'Workout Library' : 'Workout-Datenbank',
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => WorkoutTemplateLibraryScreen(
                    athleteId: activeAthleteId,
                    targetLocalDate: _toIsoDateKey(selectedDate),
                  ),
                ),
              ),
            ),
          // Kalender-Export als .ics (hinter Feature-Flag für V3/V4 ausgeblendet)
          if (isV2Enabled && FeatureFlags.enableCalendarTransfer)
            IconButton(
              key: const Key('calendar_export_ics_button'),
              icon: const Icon(Icons.download_outlined),
              tooltip: isEn
                  ? 'Export calendar (.ics for Google/Apple)'
                  : 'Kalender exportieren (.ics für Google/Apple)',
              onPressed: () => _exportVisibleWorkoutsAsIcs(
                activeAthleteId: activeAthleteId,
                viewMode: viewMode,
                isEn: isEn,
              ),
            ),
          if (isV2Enabled)
            IconButton(
              key: const Key('calendar_chat_icon_button'),
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              tooltip: 'Chat',
              onPressed: () => context.push('/chats'),
            ),
          if (isV2Enabled) const NotificationBellIconButton(),
          // Konsistentes Top-Bar-Profilbild (identisches UserAvatarCircle, >= 48x48 dp Tippfläche)
          IconButton(
            key: const Key('calendar_avatar_button'),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            tooltip: isEn ? 'Profile & Settings' : 'Profil & Einstellungen',
            icon: const UserAvatarCircle(radius: 16),
            onPressed: () => context.push('/profile'),
          ),
        ],
      ),
      body: Column(
        children: [
          // Informationszeile für den aktuell ausgewählten Tag (über Woche / Monat / Liste)
          if (isV2Enabled &&
              trainingContext != null &&
              trainingContext.hasAnyConfiguredData)
            _buildTrainingContextStrip(
              context,
              trainingContext,
              selectedDate: selectedDate,
              lang: lang,
              isDark: isDark,
              isEn: isEn,
            ),

          // Umschalter zwischen Woche, Monat und Liste
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<CalendarViewMode>(
              key: const Key('calendar_view_mode_segmented'),
              segments: [
                ButtonSegment<CalendarViewMode>(
                  value: CalendarViewMode.week,
                  icon: const Icon(Icons.view_week_outlined),
                  label: Text(AppStrings.calendarWeek(lang: lang)),
                ),
                ButtonSegment<CalendarViewMode>(
                  value: CalendarViewMode.month,
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(AppStrings.calendarMonth(lang: lang)),
                ),
                ButtonSegment<CalendarViewMode>(
                  value: CalendarViewMode.list,
                  icon: const Icon(Icons.view_list_outlined),
                  label: Text(AppStrings.calendarList(lang: lang)),
                ),
              ],
              selected: {viewMode},
              onSelectionChanged: (newSelection) {
                ref.read(calendarViewModeProvider.notifier).state =
                    newSelection.first;
              },
            ),
          ),

          // V2-Wochensoll-Karte nur bei aktiviertem V2-Scope anzeigen
          if (isV2Enabled && viewMode != CalendarViewMode.month)
            _buildWeekSummaryCard(
              context,
              theme,
              isDark,
              ref.watch(weekSummaryProvider(activeAthleteId)),
            ),

          // Hauptinhalt je nach aktivem Ansichtsmodus
          Expanded(
            child: switch (viewMode) {
              CalendarViewMode.week => isDesktop && isV2Enabled
                  ? _buildDesktopWeekBoard(
                      context,
                      activeAthleteId,
                      selectedDate,
                      lang: lang,
                      isDark: isDark,
                    )
                  : _buildWeekView(
                      context,
                      activeAthleteId,
                      selectedDate,
                      lang: lang,
                      countryCode: countryCode,
                      isV2Enabled: isV2Enabled,
                    ),
              CalendarViewMode.month => isDesktop && isV2Enabled
                  ? _buildDesktopMonthBoard(
                      context,
                      activeAthleteId,
                      selectedDate,
                      lang: lang,
                      isDark: isDark,
                    )
                  : _buildMonthView(
                      context,
                      activeAthleteId,
                      selectedDate,
                      lang: lang,
                      countryCode: countryCode,
                      isV2Enabled: isV2Enabled,
                    ),
              CalendarViewMode.list => isDesktop && isV2Enabled
                  ? _buildDesktopListBoard(
                      context,
                      activeAthleteId,
                      selectedDate,
                      lang: lang,
                      isDark: isDark,
                    )
                  : _buildListView(
                      context,
                      activeAthleteId,
                      lang: lang,
                      isV2Enabled: isV2Enabled,
                    ),
            },
          ),
        ],
      ),
      floatingActionButton: isV2Enabled
          ? FloatingActionButton.extended(
              key: const Key('calendar_plan_workout_fab'),
              onPressed: () => showCreateWorkoutDialog(
                context,
                athleteId: activeAthleteId,
                initialDate: selectedDate,
              ),
              icon: const Icon(Icons.add),
              label: Text(isEn ? 'Plan Workout' : 'Training planen'),
            )
          : null,
    );
  }

  /// Exportiert die aktuell sichtbaren geplanten Einheiten als Standard-`.ics`-Datei
  /// (direkt importierbar in Google Kalender, Apple Kalender & Outlook).
  Future<void> _exportVisibleWorkoutsAsIcs({
    required String activeAthleteId,
    required CalendarViewMode viewMode,
    required bool isEn,
  }) async {
    final workouts = viewMode == CalendarViewMode.week
        ? (ref
                .read(athleteCurrentWeekWorkoutsProvider(activeAthleteId))
                .valueOrNull ??
            const <PlannedWorkout>[])
        : (ref
                .read(athleteCurrentMonthWorkoutsProvider(activeAthleteId))
                .valueOrNull ??
            const <PlannedWorkout>[]);

    if (workouts.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'No planned workouts in this view to export.'
                  : 'Keine geplanten Einheiten in dieser Ansicht zum Exportieren.',
            ),
          ),
        );
      }
      return;
    }

    final ics = CalendarIcsService.buildIcsForWorkouts(workouts);
    final downloaded = await downloadIcsFile(
      filename: 'orbit_training_plan.ics',
      icsContent: ics,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          downloaded
              ? (isEn
                  ? 'Exported ${workouts.length} workouts as orbit_training_plan.ics (Google/Apple Calendar).'
                  : '${workouts.length} Einheiten als orbit_training_plan.ics exportiert (Google/Apple Kalender).')
              : (isEn
                  ? 'Tip: Open any workout to add it directly to Google Calendar.'
                  : 'Tipp: Tippe auf eine Einheit, um sie direkt in Google Kalender zu öffnen.'),
        ),
      ),
    );
  }

  /// Rendert die kompakte Tages-Informationszeile für den aktuell ausgewählten Tag
  /// direkt über Woche / Monat / Liste (Datum, Aufenthaltsort an diesem Tag,
  /// Tages-Verfügbarkeit, ggf. Kalender-Blocker & Trainingsmöglichkeiten).
  Widget _buildTrainingContextStrip(
    BuildContext context,
    AthleteTrainingContext ctx, {
    required DateTime selectedDate,
    required String lang,
    required bool isDark,
    required bool isEn,
  }) {
    final accent = AppColors.primaryAccent(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final weekdayLabels = AppStrings.weekdayShortLabels(lang: lang);
    final weekdayShort =
        weekdayLabels[(selectedDate.weekday - 1).clamp(0, 6)];
    final isAwayOnSelectedDay = ctx.isAlternativeLocationOnDay(selectedDate);
    final locationLabel = ctx.locationLabelForDay(selectedDate, isEn: isEn);
    final dayAvail = ctx.availabilityForWeekday(selectedDate.weekday);

    return Container(
      key: const Key('calendar_training_context_strip'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Ausgewählter Tag (Wochentag + dd.mm.yy)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: isDark ? 0.22 : 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$weekdayShort, ${_formatDdMmYy(selectedDate)}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
          ),
          // Aufenthaltsort genau für diesen Tag
          if (locationLabel.isNotEmpty)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isAwayOnSelectedDay
                      ? Icons.flight_takeoff_outlined
                      : Icons.home_outlined,
                  size: 15,
                  color: accent,
                ),
                const SizedBox(width: 4),
                Text(
                  locationLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: primaryText,
                  ),
                ),
              ],
            ),
          // Verfügbarkeit genau für diesen Tag
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.schedule_outlined,
                size: 14,
                color: dayAvail.available
                    ? secondaryText
                    : AppColors.statusWarning(isDark: isDark),
              ),
              const SizedBox(width: 4),
              Text(
                dayAvail.available
                    ? '${dayAvail.maxMinutes} min · ${dayAvail.preferredSlot.label(isEn: isEn)}'
                    : (isEn ? 'Unavailable / Rest day' : 'Nicht verfügbar / Ruhetag'),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: dayAvail.available
                      ? primaryText
                      : AppColors.statusWarning(isDark: isDark),
                ),
              ),
            ],
          ),
          // Optionale importierte .ics-Belegtzeiten dieses Tages
          if (dayAvail.busyWindows.isNotEmpty)
            Text(
              '${isEn ? 'Busy:' : 'Belegt:'} ${dayAvail.busyWindows.take(2).join(', ')}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.statusWarning(isDark: isDark),
              ),
            ),
          // Trainingsmöglichkeiten (ggf. standortspezifisch für den gewählten Tag)
          for (final f in ctx.effectiveFacilitiesForDay(selectedDate).take(6))
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(f.icon, size: 12, color: accent),
                  const SizedBox(width: 4),
                  Text(
                    f.label(isEn: isEn),
                    style: TextStyle(fontSize: 11.5, color: primaryText),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Rendert einen kompakten Standort-Termin-Banner im Kalender, wenn der Athlet an [day]
  /// an einem anderen Aufenthaltsort ist (z. B. Trainingslager oder Reise).
  Widget? _buildAwayLocationEventBanner(
    AthleteTrainingContext? ctx,
    DateTime day, {
    required bool isDark,
    required bool isEn,
  }) {
    final away = ctx?.activeAwayLocationOnDay(day);
    if (away == null) return null;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final label = away.city.trim();
    final range = away.formattedDateRange();
    final tooltipText = range.isNotEmpty ? '$label ($range)' : label;

    return Tooltip(
      message: isEn ? 'Away location: $tooltipText' : 'Aufenthaltsort: $tooltipText',
      child: Container(
        key: Key('calendar_away_location_event_${_toIsoDateKey(day)}'),
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: isDark ? 0.22 : 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accent.withValues(alpha: 0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.flight_takeoff_outlined, size: 13, color: accent),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Verschiebt das ausgewählte Kalenderdatum um einen Monat oder eine Woche.
  void _navigateDate(CalendarViewMode viewMode, int direction) {
    final current = ref.read(selectedCalendarDateProvider);
    if (viewMode == CalendarViewMode.month) {
      ref.read(selectedCalendarDateProvider.notifier).state =
          DateTime(current.year, current.month + direction, current.day);
    } else {
      ref.read(selectedCalendarDateProvider.notifier).state =
          current.add(Duration(days: direction * 7));
    }
  }

  /// V2-Wochensoll-Zusammenfassungskarte (nur bei `isV2Enabled == true` gerendert).
  Widget _buildWeekSummaryCard(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    WeekSummary summary,
  ) {
    final compliance = summary.durationCompliancePercentage;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final cardBorder = AppColors.cardBorderFor(isDark: isDark);

    final plannedHours = (summary.plannedDurationSec / 3600).toStringAsFixed(1);
    final actualHours = (summary.actualDurationSec / 3600).toStringAsFixed(1);

    Color progressColor = AppColors.statusSuccess(isDark: isDark);
    if (compliance < 75) {
      progressColor = AppColors.statusWarning(isDark: isDark);
    }
    if (compliance > 130) {
      progressColor =
          isDark ? AppColors.sportSwimDark : AppColors.sportSwimLight;
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Wochensoll: ${actualHours}h von ${plannedHours}h (${compliance.toStringAsFixed(0)} %)',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryText(isDark: isDark),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${summary.trainingDaysCount} aktive Tage · ${summary.completedWorkoutsCount}/${summary.totalPlannedWorkoutsCount} geplant',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.secondaryText(isDark: isDark),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: (summary.plannedDurationSec > 0
                      ? summary.actualDurationSec / summary.plannedDurationSec
                      : (summary.actualDurationSec > 0 ? 1.0 : 0.0))
                  .clamp(0.0, 1.0),
              backgroundColor: AppColors.subtleSurface(isDark: isDark),
              color: progressColor,
              minHeight: 6,
            ),
          ),
        ],
      ),
    );
  }

  /// Desktop-Wochenboard (`>= 980px`): 7 Spalten (`Mo`–`So`) mit `DragTarget<Object>`
  /// sowie ein-/ausklappbarer rechter Workout-Datenbank-Seitenleiste (`R 01`–`L 32`).
  Widget _buildDesktopWeekBoard(
    BuildContext context,
    String activeAthleteId,
    DateTime selectedDate, {
    required String lang,
    required bool isDark,
  }) {
    final isEn = lang == 'en';
    final workouts = ref
            .watch(athleteCurrentWeekWorkoutsProvider(activeAthleteId))
            .valueOrNull ??
        const <PlannedWorkout>[];
    final activities = ref.watch(
      activitiesProvider.select((a) => a.valueOrNull ?? const <Activity>[]),
    );

    final monday =
        selectedDate.subtract(Duration(days: selectedDate.weekday - 1));
    final days = List<DateTime>.generate(7, (i) => monday.add(Duration(days: i)));
    final todayIso = _toIsoDateKey(DateTime.now());
    final selectedIso = _toIsoDateKey(selectedDate);
    final weekdayLabels = AppStrings.weekdayShortLabels(lang: lang);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    return Row(
      key: const Key('calendar_desktop_week_board'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 7-Spalten-Wochenboard (Mo–So nebeneinander)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < 7; i++)
                  Expanded(
                    child: _buildDesktopDayColumn(
                      context,
                      day: days[i],
                      weekdayShort: weekdayLabels[i],
                      dayWorkouts: CalendarScreen.sortPlannedWorkoutsForDay(
                        workouts,
                        _toIsoDateKey(days[i]),
                      ),
                      dayActivities: CalendarScreen.sortActivitiesForDay(
                        activities,
                        _toIsoDateKey(days[i]),
                      ),
                      isToday: _toIsoDateKey(days[i]) == todayIso,
                      isSelected: _toIsoDateKey(days[i]) == selectedIso,
                      activeAthleteId: activeAthleteId,
                      isDark: isDark,
                      isEn: isEn,
                      accent: accent,
                      cardBg: cardBg,
                      subtleBg: subtleBg,
                      borderColor: borderColor,
                      primaryText: primaryText,
                      secondaryText: secondaryText,
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Ein-/ausklappbare rechte Workout-Datenbank-Seitenleiste (R 01–L 32)
        if (_showTemplateSidebar) ...[
          VerticalDivider(width: 1, color: borderColor),
          SizedBox(
            width: 320,
            child: _buildTemplateSidebar(
              activeAthleteId: activeAthleteId,
              selectedDate: selectedDate,
              isDark: isDark,
              isEn: isEn,
            ),
          ),
        ],
      ],
    );
  }

  /// Rendert eine einzelne Tagesspalte des Desktop-7-Spalten-Boards mit `DragTarget<Object>`.
  Widget _buildDesktopDayColumn(
    BuildContext context, {
    required DateTime day,
    required String weekdayShort,
    required List<PlannedWorkout> dayWorkouts,
    required List<Activity> dayActivities,
    required bool isToday,
    required bool isSelected,
    required String activeAthleteId,
    required bool isDark,
    required bool isEn,
    required Color accent,
    required Color cardBg,
    required Color subtleBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
  }) {
    final dayIso = _toIsoDateKey(day);
    final trainingCtx =
        ref.watch(athleteTrainingContextProvider(activeAthleteId)).valueOrNull;
    final dayAvail = trainingCtx?.availabilityForWeekday(day.weekday);
    final awayBanner = _buildAwayLocationEventBanner(
      trainingCtx,
      day,
      isDark: isDark,
      isEn: isEn,
    );

    return DragTarget<Object>(
      key: Key('calendar_desktop_day_target_$dayIso'),
      onWillAcceptWithDetails: (details) =>
          details.data is PlannedWorkout || details.data is WorkoutTemplate,
      onAcceptWithDetails: (details) {
        final payload = details.data;
        if (payload is PlannedWorkout) {
          _handleRescheduleWorkout(
            workout: payload,
            targetDay: day,
            activeAthleteId: activeAthleteId,
            isEn: isEn,
          );
        } else if (payload is WorkoutTemplate) {
          _handleAssignTemplateToDay(
            template: payload,
            targetDay: day,
            activeAthleteId: activeAthleteId,
            isEn: isEn,
          );
        }
      },
      builder: (context, candidateData, rejectedData) {
        final isHovered = candidateData.isNotEmpty;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: isHovered
                ? accent.withValues(alpha: isDark ? 0.16 : 0.08)
                : cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isHovered
                  ? accent
                  : (isToday || isSelected
                      ? accent.withValues(alpha: 0.7)
                      : borderColor),
              width: (isHovered || isToday) ? 1.6 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Spalten-Kopf: Wochentag, Datum (dd.mm.yy) & Schnell-Plus
              InkWell(
                onTap: () => ref
                    .read(selectedCalendarDateProvider.notifier)
                    .state = day,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(11)),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  decoration: BoxDecoration(
                    color: isToday
                        ? accent.withValues(alpha: isDark ? 0.22 : 0.10)
                        : subtleBg,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(11)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              weekdayShort,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: isToday ? accent : primaryText,
                              ),
                            ),
                            Text(
                              _formatDdMmYy(day),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: secondaryText,
                              ),
                            ),
                            if (dayAvail != null)
                              Text(
                                dayAvail.available
                                    ? '${dayAvail.maxMinutes}m · ${dayAvail.preferredSlot.label(isEn: isEn)}'
                                    : (isEn ? 'Unavailable' : 'Nicht verf.'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: dayAvail.available
                                      ? accent
                                      : AppColors.statusWarning(isDark: isDark),
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.add, size: 16, color: accent),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        tooltip: isEn ? 'Add workout' : 'Einheit planen',
                        onPressed: () => showCreateWorkoutDialog(
                          context,
                          athleteId: activeAthleteId,
                          initialDate: day,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: borderColor),

              // Kartenliste des Tages (Standort-Termin + Absolvierte + ziehbare geplante Workouts)
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(6),
                  children: [
                    if (awayBanner != null) awayBanner,
                    for (final act in dayActivities)
                      _buildCompactDesktopActivityCard(
                        act,
                        isDark: isDark,
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                        borderColor: borderColor,
                      ),
                    for (int wIdx = 0; wIdx < dayWorkouts.length; wIdx++) ...[
                      Builder(
                        builder: (ctx) {
                          final w = dayWorkouts[wIdx];
                          final moveUp = wIdx > 0
                              ? () => _handleReorderWorkoutWithinDay(
                                    dayWorkouts: dayWorkouts,
                                    index: wIdx,
                                    delta: -1,
                                    activeAthleteId: activeAthleteId,
                                    isEn: isEn,
                                  )
                              : null;
                          final moveDown = wIdx < dayWorkouts.length - 1
                              ? () => _handleReorderWorkoutWithinDay(
                                    dayWorkouts: dayWorkouts,
                                    index: wIdx,
                                    delta: 1,
                                    activeAthleteId: activeAthleteId,
                                    isEn: isEn,
                                  )
                              : null;
                          return Draggable<PlannedWorkout>(
                            data: w,
                            feedback: Material(
                              elevation: 6,
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 190,
                                child: _buildCompactDesktopWorkoutCard(
                                  w,
                                  isDark: isDark,
                                  accent: accent,
                                  primaryText: primaryText,
                                  secondaryText: secondaryText,
                                  borderColor: borderColor,
                                ),
                              ),
                            ),
                            childWhenDragging: Opacity(
                              opacity: 0.35,
                              child: _buildCompactDesktopWorkoutCard(
                                w,
                                isDark: isDark,
                                accent: accent,
                                primaryText: primaryText,
                                secondaryText: secondaryText,
                                borderColor: borderColor,
                              ),
                            ),
                            child: InkWell(
                              onTap: () => showWorkoutDetailSheet(context, w),
                              borderRadius: BorderRadius.circular(10),
                              child: _buildCompactDesktopWorkoutCard(
                                w,
                                isDark: isDark,
                                accent: accent,
                                primaryText: primaryText,
                                secondaryText: secondaryText,
                                borderColor: borderColor,
                                onMoveUp: moveUp,
                                onMoveDown: moveDown,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                    if (dayWorkouts.isEmpty && dayActivities.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(
                          isHovered
                              ? (isEn ? 'Drop here' : 'Hier ablegen')
                              : (isEn ? 'Rest day' : 'Ruhetag'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isHovered ? accent : secondaryText,
                            fontWeight: isHovered
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Kompakte Desktop-Karte für ein geplantes Workout im 7-Spalten-Board.
  Widget _buildCompactDesktopWorkoutCard(
    PlannedWorkout workout, {
    required bool isDark,
    required Color accent,
    required Color primaryText,
    required Color secondaryText,
    required Color borderColor,
    VoidCallback? onMoveUp,
    VoidCallback? onMoveDown,
  }) {
    final sportColor =
        AppColors.resolveSportColor(workout.sport, isDark: isDark);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.subtleSurface(isDark: isDark),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: workout.isCompleted
              ? AppColors.statusSuccess(isDark: isDark).withValues(alpha: 0.6)
              : borderColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: sportColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              if (workout.effectiveTemplateCode != null) ...[
                OrbitWorkoutCodeBadge(
                  key: Key('desktop_workout_code_${workout.id}'),
                  code: workout.effectiveTemplateCode!,
                  compact: true,
                ),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(
                  workout.formattedDuration,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: secondaryText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  workout.cleanTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: primaryText,
                  ),
                ),
              ),
              if (onMoveUp != null || onMoveDown != null) ...[
                const SizedBox(width: 2),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (onMoveUp != null)
                      InkWell(
                        key: Key('desktop_workout_move_up_${workout.id}'),
                        onTap: onMoveUp,
                        borderRadius: BorderRadius.circular(10),
                        child: Icon(
                          Icons.keyboard_arrow_up,
                          size: 16,
                          color: secondaryText,
                        ),
                      ),
                    if (onMoveDown != null)
                      InkWell(
                        key: Key('desktop_workout_move_down_${workout.id}'),
                        onTap: onMoveDown,
                        borderRadius: BorderRadius.circular(10),
                        child: Icon(
                          Icons.keyboard_arrow_down,
                          size: 16,
                          color: secondaryText,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// Kompakte Desktop-Karte für eine absolvierte Aktivität im 7-Spalten-Board.
  Widget _buildCompactDesktopActivityCard(
    Activity activity, {
    required bool isDark,
    required Color primaryText,
    required Color secondaryText,
    required Color borderColor,
  }) {
    final sportColor =
        AppColors.resolveSportColor(activity.sport, isDark: isDark);
    return InkWell(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ActivityDetailScreen(activity: activity),
        ),
      ),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: sportColor.withValues(alpha: isDark ? 0.16 : 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: sportColor.withValues(alpha: 0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.check_circle,
                  size: 12,
                  color: AppColors.statusSuccess(isDark: isDark),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${(activity.durationSec / 60).round()} min',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: secondaryText,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              activity.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: primaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Rechte Seitenleiste am Desktop: Workout-Datenbank (`R 01`–`L 32`) mit Drag & Drop & 1-Klick.
  Widget _buildTemplateSidebar({
    required String activeAthleteId,
    required DateTime selectedDate,
    required bool isDark,
    required bool isEn,
  }) {
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final templatesAsync = ref.watch(workoutTemplatesProvider);

    return Container(
      key: const Key('calendar_template_sidebar'),
      color: cardBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.library_books_outlined, size: 16, color: accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        isEn
                            ? 'Workout Library'
                            : 'Workout-Datenbank',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: primaryText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  isEn
                      ? 'Drag onto any day or tap + for ${_formatDdMmYy(selectedDate)}'
                      : 'Auf einen Tag ziehen oder + für ${_formatDdMmYy(selectedDate)}',
                  style: TextStyle(fontSize: 11.5, color: secondaryText),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _sidebarSearchController,
                  style: TextStyle(fontSize: 13, color: primaryText),
                  decoration: InputDecoration(
                    hintText: isEn ? 'Search R 14, L 27...' : 'Suche R 14, L 27...',
                    hintStyle: TextStyle(fontSize: 12, color: secondaryText),
                    prefixIcon: Icon(Icons.search, size: 18, color: secondaryText),
                    isDense: true,
                    filled: true,
                    fillColor: subtleBg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onChanged: (val) => setState(() => _sidebarSearchQuery = val),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final item in [
                        ('ALL', isEn ? 'All' : 'Alle'),
                        ('BIKE', isEn ? 'Bike' : 'Rad'),
                        ('RUN', isEn ? 'Run' : 'Lauf'),
                        ('SWIM', isEn ? 'Swim' : 'Schwimmen'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(
                              item.$2,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: _sidebarSportFilter == item.$1
                                    ? onAccent
                                    : primaryText,
                                fontWeight: _sidebarSportFilter == item.$1
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            selected: _sidebarSportFilter == item.$1,
                            selectedColor: accent,
                            backgroundColor: subtleBg,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) =>
                                setState(() => _sidebarSportFilter = item.$1),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: borderColor),
          Expanded(
            child: templatesAsync.when(
              data: (allTemplates) {
                final filtered =
                    WorkoutTemplateRepository.filterTemplatesInMemory(
                  allTemplates,
                  sport: _sidebarSportFilter,
                  searchQuery: _sidebarSearchQuery,
                );
                if (filtered.isEmpty) {
                  return Center(
                    child: Text(
                      isEn ? 'No templates found' : 'Keine Vorlagen gefunden',
                      style: TextStyle(fontSize: 12, color: secondaryText),
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(10),
                  itemCount: filtered.length,
                  itemBuilder: (context, idx) {
                    final tmpl = filtered[idx];
                    return Draggable<WorkoutTemplate>(
                      data: tmpl,
                      feedback: Material(
                        elevation: 6,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 240,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            tmpl.displayTitleWithCode,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: onAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: subtleBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                if (tmpl.normalizedCode != null) ...[
                                  OrbitWorkoutCodeBadge(
                                    key: Key('sidebar_template_code_${tmpl.id}'),
                                    code: tmpl.normalizedCode!,
                                    compact: true,
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.resolveSportColor(
                                      tmpl.sport,
                                      isDark: isDark,
                                    ).withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: AppColors.resolveSportColor(
                                        tmpl.sport,
                                        isDark: isDark,
                                      ).withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Text(
                                    AppStrings.sportLabel(
                                      tmpl.sport,
                                      lang: isEn ? 'en' : 'de',
                                    ),
                                    style: TextStyle(
                                      color: AppColors.resolveSportColor(
                                        tmpl.sport,
                                        isDark: isDark,
                                      ),
                                      fontWeight: FontWeight.w700,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    WorkoutTemplate.cleanDisplayTitle(
                                      tmpl.title,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: primaryText,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    Icons.add_circle_outline,
                                    size: 18,
                                    color: accent,
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  tooltip: isEn
                                      ? 'Assign to ${_formatDdMmYy(selectedDate)}'
                                      : 'Auf ${_formatDdMmYy(selectedDate)} einplanen',
                                  onPressed: () => _handleAssignTemplateToDay(
                                    template: tmpl,
                                    targetDay: selectedDate,
                                    activeAthleteId: activeAthleteId,
                                    isEn: isEn,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: WorkoutProfileChart(
                                structure: tmpl.structure,
                                height: 34,
                                showLabels: false,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
              loading: () => Center(
                child: CircularProgressIndicator(color: accent),
              ),
              error: (err, _) => Center(
                child: Text(
                  '$err',
                  style: TextStyle(fontSize: 11.5, color: secondaryText),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Desktop-Monatsboard (`>= 980px`): 7-Spalten-Monatskalender im Stil der
  /// Wochenplanung mit Drag & Drop pro Tag sowie ein-/ausklappbarer Workout-Datenbank-Seitenleiste.
  Widget _buildDesktopMonthBoard(
    BuildContext context,
    String activeAthleteId,
    DateTime selectedDate, {
    required String lang,
    required bool isDark,
  }) {
    final isEn = lang == 'en';
    final workouts = ref
            .watch(athleteCurrentMonthWorkoutsProvider(activeAthleteId))
            .valueOrNull ??
        const <PlannedWorkout>[];
    final activities = ref.watch(
      activitiesProvider.select((a) => a.valueOrNull ?? const <Activity>[]),
    );

    final firstDayOfMonth = DateTime(selectedDate.year, selectedDate.month, 1);
    final lastDayOfMonth =
        DateTime(selectedDate.year, selectedDate.month + 1, 0);
    final leadingEmpty = firstDayOfMonth.weekday - 1;
    final totalCells = leadingEmpty + lastDayOfMonth.day;
    final weekRows = (totalCells / 7).ceil();

    final todayIso = _toIsoDateKey(DateTime.now());
    final selectedIso = _toIsoDateKey(selectedDate);
    final weekdayLabels = AppStrings.weekdayShortLabels(lang: lang);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    return Row(
      key: const Key('calendar_desktop_month_board'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 16),
            child: Column(
              children: [
                // Wochentags-Kopfzeile (Mo–So) identisch zur Wochenplanung
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      for (final label in weekdayLabels)
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            decoration: BoxDecoration(
                              color: subtleBg,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: borderColor),
                            ),
                            child: Text(
                              label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: primaryText,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                // Scrollbare Monatswochen im 7-Spalten-Board-Look mit Drag & Drop
                Expanded(
                  child: SingleChildScrollView(
                    key: const Key('calendar_month_grid'),
                    child: Column(
                      children: [
                        for (int row = 0; row < weekRows; row++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (int col = 0; col < 7; col++)
                                    Expanded(
                                      child: _buildDesktopMonthDayCell(
                                        context,
                                        cellIndex: row * 7 + col,
                                        leadingEmpty: leadingEmpty,
                                        daysInMonth: lastDayOfMonth.day,
                                        year: selectedDate.year,
                                        month: selectedDate.month,
                                        workouts: workouts,
                                        activities: activities,
                                        todayIso: todayIso,
                                        selectedIso: selectedIso,
                                        activeAthleteId: activeAthleteId,
                                        isDark: isDark,
                                        isEn: isEn,
                                        accent: accent,
                                        cardBg: cardBg,
                                        subtleBg: subtleBg,
                                        borderColor: borderColor,
                                        primaryText: primaryText,
                                        secondaryText: secondaryText,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_showTemplateSidebar) ...[
          VerticalDivider(width: 1, color: borderColor),
          SizedBox(
            width: 320,
            child: _buildTemplateSidebar(
              activeAthleteId: activeAthleteId,
              selectedDate: selectedDate,
              isDark: isDark,
              isEn: isEn,
            ),
          ),
        ],
      ],
    );
  }

  /// Einzelne Tageszelle im Desktop-Monatsboard mit `DragTarget<Object>`,
  /// `+`-Schnellaktion und kompakten Trainingskarten analog zur Wochenansicht.
  Widget _buildDesktopMonthDayCell(
    BuildContext context, {
    required int cellIndex,
    required int leadingEmpty,
    required int daysInMonth,
    required int year,
    required int month,
    required List<PlannedWorkout> workouts,
    required List<Activity> activities,
    required String todayIso,
    required String selectedIso,
    required String activeAthleteId,
    required bool isDark,
    required bool isEn,
    required Color accent,
    required Color cardBg,
    required Color subtleBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
  }) {
    final dayNum = cellIndex - leadingEmpty + 1;
    if (dayNum < 1 || dayNum > daysInMonth) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        constraints: const BoxConstraints(minHeight: 122),
        decoration: BoxDecoration(
          color: subtleBg.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor.withValues(alpha: 0.45)),
        ),
      );
    }

    final day = DateTime(year, month, dayNum);
    final dayIso = _toIsoDateKey(day);
    final isToday = dayIso == todayIso;
    final isSelected = dayIso == selectedIso;
    final dayWorkouts =
        CalendarScreen.sortPlannedWorkoutsForDay(workouts, dayIso);
    final dayActivities =
        CalendarScreen.sortActivitiesForDay(activities, dayIso);

    return DragTarget<Object>(
      key: Key('calendar_month_day_$dayIso'),
      onWillAcceptWithDetails: (details) =>
          details.data is PlannedWorkout || details.data is WorkoutTemplate,
      onAcceptWithDetails: (details) {
        final payload = details.data;
        if (payload is PlannedWorkout) {
          _handleRescheduleWorkout(
            workout: payload,
            targetDay: day,
            activeAthleteId: activeAthleteId,
            isEn: isEn,
          );
        } else if (payload is WorkoutTemplate) {
          _handleAssignTemplateToDay(
            template: payload,
            targetDay: day,
            activeAthleteId: activeAthleteId,
            isEn: isEn,
          );
        }
      },
      builder: (context, candidateData, rejectedData) {
        final isHovered = candidateData.isNotEmpty;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          constraints: const BoxConstraints(minHeight: 126),
          decoration: BoxDecoration(
            color: isHovered
                ? accent.withValues(alpha: isDark ? 0.16 : 0.08)
                : cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isHovered
                  ? accent
                  : (isToday || isSelected
                      ? accent.withValues(alpha: 0.75)
                      : borderColor),
              width: (isHovered || isToday) ? 1.6 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Zellen-Kopfzeile mit Datum & + Button
              InkWell(
                onTap: () => ref
                    .read(selectedCalendarDateProvider.notifier)
                    .state = day,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(9)),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: isToday
                        ? accent.withValues(alpha: isDark ? 0.22 : 0.10)
                        : subtleBg,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(9)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        _formatDdMmYy(day),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: (isToday || isSelected)
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: isToday ? accent : primaryText,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: Icon(Icons.add, size: 15, color: accent),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        tooltip: isEn ? 'Add workout' : 'Einheit planen',
                        onPressed: () => showCreateWorkoutDialog(
                          context,
                          athleteId: activeAthleteId,
                          initialDate: day,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: borderColor),
              Padding(
                padding: const EdgeInsets.all(6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_buildAwayLocationEventBanner(
                          ref
                              .watch(
                                athleteTrainingContextProvider(activeAthleteId),
                              )
                              .valueOrNull,
                          day,
                          isDark: isDark,
                          isEn: isEn,
                        )
                        case final Widget awayBanner)
                      awayBanner,
                    for (final act in dayActivities)
                      _buildCompactDesktopActivityCard(
                        act,
                        isDark: isDark,
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                        borderColor: borderColor,
                      ),
                    for (int wIdx = 0; wIdx < dayWorkouts.length; wIdx++) ...[
                      Builder(
                        builder: (ctx) {
                          final w = dayWorkouts[wIdx];
                          final moveUp = wIdx > 0
                              ? () => _handleReorderWorkoutWithinDay(
                                    dayWorkouts: dayWorkouts,
                                    index: wIdx,
                                    delta: -1,
                                    activeAthleteId: activeAthleteId,
                                    isEn: isEn,
                                  )
                              : null;
                          final moveDown = wIdx < dayWorkouts.length - 1
                              ? () => _handleReorderWorkoutWithinDay(
                                    dayWorkouts: dayWorkouts,
                                    index: wIdx,
                                    delta: 1,
                                    activeAthleteId: activeAthleteId,
                                    isEn: isEn,
                                  )
                              : null;
                          return Draggable<PlannedWorkout>(
                            data: w,
                            feedback: Material(
                              elevation: 6,
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 190,
                                child: _buildCompactDesktopWorkoutCard(
                                  w,
                                  isDark: isDark,
                                  accent: accent,
                                  primaryText: primaryText,
                                  secondaryText: secondaryText,
                                  borderColor: borderColor,
                                ),
                              ),
                            ),
                            childWhenDragging: Opacity(
                              opacity: 0.35,
                              child: _buildCompactDesktopWorkoutCard(
                                w,
                                isDark: isDark,
                                accent: accent,
                                primaryText: primaryText,
                                secondaryText: secondaryText,
                                borderColor: borderColor,
                              ),
                            ),
                            child: InkWell(
                              onTap: () => showWorkoutDetailSheet(context, w),
                              borderRadius: BorderRadius.circular(10),
                              child: _buildCompactDesktopWorkoutCard(
                                w,
                                isDark: isDark,
                                accent: accent,
                                primaryText: primaryText,
                                secondaryText: secondaryText,
                                borderColor: borderColor,
                                onMoveUp: moveUp,
                                onMoveDown: moveDown,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                    if (dayWorkouts.isEmpty && dayActivities.isEmpty && isHovered)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          isEn ? 'Drop here' : 'Hier ablegen',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: accent,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Desktop-Listenboard (`>= 980px`): Chronologische Tageszeilen im einheitlichen
  /// Wochenplanungs-Stil mit Drag & Drop pro Tag und klappbarer Workout-Datenbank-Seitenleiste.
  Widget _buildDesktopListBoard(
    BuildContext context,
    String activeAthleteId,
    DateTime selectedDate, {
    required String lang,
    required bool isDark,
  }) {
    final isEn = lang == 'en';
    final workouts = ref
            .watch(athleteCurrentMonthWorkoutsProvider(activeAthleteId))
            .valueOrNull ??
        const <PlannedWorkout>[];
    final activities = ref.watch(
      activitiesProvider.select((a) => a.valueOrNull ?? const <Activity>[]),
    );

    final accent = AppColors.primaryAccent(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final todayIso = _toIsoDateKey(DateTime.now());
    final selectedIso = _toIsoDateKey(selectedDate);
    final weekdayLabels = AppStrings.weekdayShortLabels(lang: lang);

    // Alle 7 Tage der aktiven Woche + alle Tage des gewählten Monats mit Einheiten/Aktivitäten
    final monday =
        selectedDate.subtract(Duration(days: selectedDate.weekday - 1));
    final dayMap = <String, DateTime>{};
    for (int i = 0; i < 7; i++) {
      final d = monday.add(Duration(days: i));
      dayMap[_toIsoDateKey(d)] = d;
    }
    for (final w in workouts) {
      final parsed = DateTime.tryParse(w.localDate);
      if (parsed != null) dayMap[w.localDate] = parsed;
    }
    for (final a in activities) {
      final parsed = DateTime.tryParse(a.localDate);
      if (parsed != null &&
          parsed.year == selectedDate.year &&
          parsed.month == selectedDate.month) {
        dayMap[a.localDate] = parsed;
      }
    }
    final sortedDays = dayMap.values.toList()..sort((a, b) => a.compareTo(b));

    return Row(
      key: const Key('calendar_desktop_list_board'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView.builder(
            key: const Key('calendar_chronological_list'),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
            itemCount: sortedDays.length,
            itemBuilder: (context, index) {
              final day = sortedDays[index];
              final dayIso = _toIsoDateKey(day);
              final isToday = dayIso == todayIso;
              final isSelected = dayIso == selectedIso;
              final weekdayShort =
                  weekdayLabels[(day.weekday - 1).clamp(0, 6)];
              final dayWorkouts =
                  CalendarScreen.sortPlannedWorkoutsForDay(workouts, dayIso);
              final dayActivities =
                  CalendarScreen.sortActivitiesForDay(activities, dayIso);

              return DragTarget<Object>(
                key: Key('calendar_desktop_list_day_$dayIso'),
                onWillAcceptWithDetails: (details) =>
                    details.data is PlannedWorkout ||
                    details.data is WorkoutTemplate,
                onAcceptWithDetails: (details) {
                  final payload = details.data;
                  if (payload is PlannedWorkout) {
                    _handleRescheduleWorkout(
                      workout: payload,
                      targetDay: day,
                      activeAthleteId: activeAthleteId,
                      isEn: isEn,
                    );
                  } else if (payload is WorkoutTemplate) {
                    _handleAssignTemplateToDay(
                      template: payload,
                      targetDay: day,
                      activeAthleteId: activeAthleteId,
                      isEn: isEn,
                    );
                  }
                },
                builder: (context, candidateData, rejectedData) {
                  final isHovered = candidateData.isNotEmpty;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: isHovered
                          ? accent.withValues(alpha: isDark ? 0.16 : 0.08)
                          : cardBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isHovered
                            ? accent
                            : (isToday || isSelected
                                ? accent.withValues(alpha: 0.7)
                                : borderColor),
                        width: (isHovered || isToday) ? 1.6 : 1.0,
                      ),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Linke Tagesspalte im Wochenplanungs-Header-Look
                          InkWell(
                            onTap: () => ref
                                .read(selectedCalendarDateProvider.notifier)
                                .state = day,
                            borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(11),
                            ),
                            child: Container(
                              width: 156,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isToday
                                    ? accent.withValues(
                                        alpha: isDark ? 0.22 : 0.10,
                                      )
                                    : subtleBg,
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(11),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          weekdayShort,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: isToday
                                                ? accent
                                                : primaryText,
                                          ),
                                        ),
                                        Text(
                                          _formatDdMmYy(day),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: secondaryText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      Icons.add,
                                      size: 18,
                                      color: accent,
                                    ),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    tooltip: isEn
                                        ? 'Add workout'
                                        : 'Einheit planen',
                                    onPressed: () => showCreateWorkoutDialog(
                                      context,
                                      athleteId: activeAthleteId,
                                      initialDate: day,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          VerticalDivider(width: 1, color: borderColor),
                          // Rechte Kartenfläche im selben kompakten Board-Stil
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Builder(
                                builder: (context) {
                                  final awayBanner =
                                      _buildAwayLocationEventBanner(
                                    ref
                                        .watch(
                                          athleteTrainingContextProvider(
                                            activeAthleteId,
                                          ),
                                        )
                                        .valueOrNull,
                                    day,
                                    isDark: isDark,
                                    isEn: isEn,
                                  );
                                  if (awayBanner == null &&
                                      dayWorkouts.isEmpty &&
                                      dayActivities.isEmpty) {
                                    return Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        isHovered
                                            ? (isEn
                                                ? 'Drop here'
                                                : 'Hier ablegen')
                                            : (isEn
                                                ? 'Rest day — drag workout here or click +'
                                                : 'Ruhetag — Einheit hierher ziehen oder + klicken'),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: isHovered
                                              ? accent
                                              : secondaryText,
                                          fontWeight: isHovered
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                        ),
                                      ),
                                    );
                                  }
                                  return Wrap(
                                    spacing: 10,
                                    runSpacing: 6,
                                    children: [
                                      if (awayBanner != null)
                                        SizedBox(
                                          width: 240,
                                          child: awayBanner,
                                        ),
                                      for (final act in dayActivities)
                                          SizedBox(
                                            width: 240,
                                            child:
                                                _buildCompactDesktopActivityCard(
                                              act,
                                              isDark: isDark,
                                              primaryText: primaryText,
                                              secondaryText: secondaryText,
                                              borderColor: borderColor,
                                            ),
                                          ),
                                        for (final w in dayWorkouts)
                                          SizedBox(
                                            width: 240,
                                            child: Draggable<PlannedWorkout>(
                                              data: w,
                                              feedback: Material(
                                                elevation: 6,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                child: SizedBox(
                                                  width: 220,
                                                  child:
                                                      _buildCompactDesktopWorkoutCard(
                                                    w,
                                                    isDark: isDark,
                                                    accent: accent,
                                                    primaryText: primaryText,
                                                    secondaryText:
                                                        secondaryText,
                                                    borderColor: borderColor,
                                                  ),
                                                ),
                                              ),
                                              childWhenDragging: Opacity(
                                                opacity: 0.35,
                                                child:
                                                    _buildCompactDesktopWorkoutCard(
                                                  w,
                                                  isDark: isDark,
                                                  accent: accent,
                                                  primaryText: primaryText,
                                                  secondaryText: secondaryText,
                                                  borderColor: borderColor,
                                                ),
                                              ),
                                              child: InkWell(
                                                onTap: () =>
                                                    showWorkoutDetailSheet(
                                                  context,
                                                  w,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                child:
                                                    _buildCompactDesktopWorkoutCard(
                                                  w,
                                                  isDark: isDark,
                                                  accent: accent,
                                                  primaryText: primaryText,
                                                  secondaryText: secondaryText,
                                                  borderColor: borderColor,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        if (_showTemplateSidebar) ...[
          VerticalDivider(width: 1, color: borderColor),
          SizedBox(
            width: 320,
            child: _buildTemplateSidebar(
              activeAthleteId: activeAthleteId,
              selectedDate: selectedDate,
              isDark: isDark,
              isEn: isEn,
            ),
          ),
        ],
      ],
    );
  }

  /// Mobile-Wochenansicht (`< 980px`): Vertikale 7-Tage-Liste mit `+`-Button & Vorlagen-Zugriff.
  Widget _buildWeekView(
    BuildContext context,
    String athleteId,
    DateTime selectedDate, {
    required String lang,
    required String countryCode,
    required bool isV2Enabled,
  }) {
    final workouts = isV2Enabled
        ? (ref
                .watch(athleteCurrentWeekWorkoutsProvider(athleteId))
                .valueOrNull ??
            const <PlannedWorkout>[])
        : const <PlannedWorkout>[];
    final activities = ref.watch(
      activitiesProvider.select((a) => a.valueOrNull ?? const <Activity>[]),
    );

    final monday =
        selectedDate.subtract(Duration(days: selectedDate.weekday - 1));
    final todayIso = _toIsoDateKey(DateTime.now());

    return ListView.builder(
      key: const Key('calendar_week_list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
      itemCount: 7,
      itemBuilder: (context, index) {
        final day = monday.add(Duration(days: index));
        final dayStr = _toIsoDateKey(day);
        final dayWorkouts = isV2Enabled
            ? CalendarScreen.sortPlannedWorkoutsForDay(workouts, dayStr)
            : const <PlannedWorkout>[];
        final dayActivities =
            CalendarScreen.sortActivitiesForDay(activities, dayStr);
        final isToday = todayIso == dayStr;

        return _buildDaySection(
          context,
          day,
          dayWorkouts,
          dayActivities,
          isToday,
          athleteId,
          lang: lang,
          countryCode: countryCode,
          isV2Enabled: isV2Enabled,
        );
      },
    );
  }

  /// Rendert einen einzelnen Tag in der mobilen Wochenansicht inkl. Vorlagen-Schnellzugriff.
  Widget _buildDaySection(
    BuildContext context,
    DateTime date,
    List<PlannedWorkout> workouts,
    List<Activity> activities,
    bool isToday,
    String athleteId, {
    required String lang,
    required String countryCode,
    required bool isV2Enabled,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final weekdayLabels = AppStrings.weekdayShortLabels(lang: lang);
    final weekdayShort = weekdayLabels[(date.weekday - 1).clamp(0, 6)];
    final formattedDate =
        CountryDateTimeFormatter.formatDate(date, countryCode: countryCode);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '$weekdayShort, $formattedDate',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: isToday
                      ? accent
                      : AppColors.primaryText(isDark: isDark),
                ),
              ),
              if (isToday) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    AppStrings.calendarToday(lang: lang),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: accent,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              if (activities.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final a in activities.take(4))
                      Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(left: 4),
                        decoration: BoxDecoration(
                          color: AppColors.resolveSportColor(
                            a.sport,
                            isDark: isDark,
                          ),
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              if (isV2Enabled) ...[
                const SizedBox(width: 6),
                IconButton(
                  icon: Icon(Icons.library_books_outlined, size: 18, color: accent),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: lang == 'en' ? 'From library' : 'Aus Vorlage',
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => WorkoutTemplateLibraryScreen(
                        athleteId: athleteId,
                        targetLocalDate: _toIsoDateKey(date),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: Icon(Icons.add_circle_outline, size: 18, color: accent),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: lang == 'en' ? 'Plan workout' : 'Einheit planen',
                  onPressed: () => showCreateWorkoutDialog(
                    context,
                    athleteId: athleteId,
                    initialDate: date,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          if (isV2Enabled)
            if (_buildAwayLocationEventBanner(
                  ref
                      .watch(athleteTrainingContextProvider(athleteId))
                      .valueOrNull,
                  date,
                  isDark: isDark,
                  isEn: lang == 'en',
                )
                case final Widget mobileAwayBanner)
              mobileAwayBanner,
          if (workouts.isEmpty && activities.isEmpty)
            isV2Enabled
                ? InkWell(
                    onTap: () => showCreateWorkoutDialog(
                      context,
                      athleteId: athleteId,
                      initialDate: date,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: AppColors.cardBorderFor(isDark: isDark),
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Center(
                        child: Text(
                          lang == 'en'
                              ? '+ Rest day / Plan session'
                              : '+ Ruhetag / Einheit planen',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.secondaryText(isDark: isDark),
                          ),
                        ),
                      ),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      AppStrings.calendarNoSessionsOnDay(lang: lang),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.secondaryText(isDark: isDark),
                      ),
                    ),
                  )
          else ...[
            for (final a in activities)
              TrainingPreviewCard(
                activity: a,
                onOpenCockpit: isV2Enabled
                    ? () => Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => ActivityDetailScreen(activity: a),
                          ),
                        )
                    : null,
              ),
            if (isV2Enabled)
              for (int wIdx = 0; wIdx < workouts.length; wIdx++)
                WorkoutCard(
                  workout: workouts[wIdx],
                  onTap: () => showWorkoutDetailSheet(context, workouts[wIdx]),
                  onMoveUp: wIdx > 0
                      ? () => _handleReorderWorkoutWithinDay(
                            dayWorkouts: workouts,
                            index: wIdx,
                            delta: -1,
                            activeAthleteId: athleteId,
                            isEn: lang == 'en',
                          )
                      : null,
                  onMoveDown: wIdx < workouts.length - 1
                      ? () => _handleReorderWorkoutWithinDay(
                            dayWorkouts: workouts,
                            index: wIdx,
                            delta: 1,
                            activeAthleteId: athleteId,
                            isEn: lang == 'en',
                          )
                      : null,
                ),
          ],
        ],
      ),
    );
  }

  /// Monatsansicht: Monatsraster mit Sportart-Farbpunkten und darunter die Trainings-Vorschaukarten.
  Widget _buildMonthView(
    BuildContext context,
    String athleteId,
    DateTime selectedDate, {
    required String lang,
    required String countryCode,
    required bool isV2Enabled,
  }) {
    final workouts = isV2Enabled
        ? (ref
                .watch(athleteCurrentMonthWorkoutsProvider(athleteId))
                .valueOrNull ??
            const <PlannedWorkout>[])
        : const <PlannedWorkout>[];
    final activities = ref.watch(
      activitiesProvider.select((a) => a.valueOrNull ?? const <Activity>[]),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);

    final firstDayOfMonth = DateTime(selectedDate.year, selectedDate.month, 1);
    final lastDayOfMonth =
        DateTime(selectedDate.year, selectedDate.month + 1, 0);

    final selectedDayStr = _toIsoDateKey(selectedDate);
    final selectedDayWorkouts = isV2Enabled
        ? CalendarScreen.sortPlannedWorkoutsForDay(workouts, selectedDayStr)
        : const <PlannedWorkout>[];
    final selectedDayActivities =
        CalendarScreen.sortActivitiesForDay(activities, selectedDayStr);
    final weekdayLabels = AppStrings.weekdayShortLabels(lang: lang);
    final todayStr = _toIsoDateKey(DateTime.now());

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (final label in weekdayLabels)
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
            ],
          ),
        ),
        Expanded(
          flex: 2,
          child: GridView.builder(
            key: const Key('calendar_month_grid'),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              childAspectRatio: 1.0,
            ),
            itemCount: lastDayOfMonth.day + (firstDayOfMonth.weekday - 1),
            itemBuilder: (context, index) {
              final offset = firstDayOfMonth.weekday - 1;
              if (index < offset) return const SizedBox.shrink();

              final dayNum = index - offset + 1;
              final dayDate =
                  DateTime(selectedDate.year, selectedDate.month, dayNum);
              final dayStr = _toIsoDateKey(dayDate);
              final isToday = dayStr == todayStr;
              final isSelected = dayStr == selectedDayStr;
              final dayWorkouts = isV2Enabled
                  ? CalendarScreen.sortPlannedWorkoutsForDay(workouts, dayStr)
                  : const <PlannedWorkout>[];
              final dayActivities =
                  CalendarScreen.sortActivitiesForDay(activities, dayStr);

              Color cellBg;
              Border cellBorder;
              Color textColor;

              if (isToday) {
                cellBg = accent;
                textColor = isDark ? AppColors.navy : AppColors.white;
                cellBorder = Border.all(color: accent, width: 2);
              } else if (isSelected) {
                cellBg = isDark
                    ? AppColors.anthraciteCard
                    : AppColors.navy.withValues(alpha: 0.08);
                textColor = AppColors.primaryText(isDark: isDark);
                cellBorder = Border.all(color: accent, width: 1.5);
              } else {
                cellBg = AppColors.cardBg(isDark: isDark);
                textColor = AppColors.primaryText(isDark: isDark);
                cellBorder = Border.all(
                  color: AppColors.cardBorderFor(isDark: isDark),
                  width: 0.75,
                );
              }

              final dotEntries = <({Color color, bool filled})>[
                for (final a in dayActivities)
                  (
                    color: AppColors.resolveSportColor(a.sport, isDark: isDark),
                    filled: true,
                  ),
                if (isV2Enabled)
                  for (final w in dayWorkouts)
                    (
                      color:
                          AppColors.resolveSportColor(w.sport, isDark: isDark),
                      filled: w.isCompleted,
                    ),
              ];

              return InkWell(
                key: Key('calendar_month_day_$dayStr'),
                onTap: () {
                  ref.read(selectedCalendarDateProvider.notifier).state =
                      dayDate;
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  margin: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: cellBg,
                    borderRadius: BorderRadius.circular(10),
                    border: cellBorder,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$dayNum',
                        style: TextStyle(
                          fontWeight: (isToday || isSelected)
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: textColor,
                        ),
                      ),
                      if (dotEntries.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (int i = 0;
                                  i < dotEntries.length.clamp(0, 4);
                                  i++)
                                Container(
                                  width: 6,
                                  height: 6,
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 1),
                                  decoration: BoxDecoration(
                                    color: dotEntries[i].filled
                                        ? dotEntries[i].color
                                        : Colors.transparent,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: dotEntries[i].color,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const Divider(height: 1),
        Expanded(
          flex: 2,
          child: (selectedDayWorkouts.isEmpty && selectedDayActivities.isEmpty)
              ? Center(
                  child: isV2Enabled
                      ? TextButton.icon(
                          onPressed: () => showCreateWorkoutDialog(
                            context,
                            athleteId: athleteId,
                            initialDate: selectedDate,
                          ),
                          icon: const Icon(Icons.add),
                          label: const Text('Einheit an diesem Tag planen'),
                        )
                      : Text(
                          '${CountryDateTimeFormatter.formatDate(selectedDate, countryCode: countryCode)} • ${AppStrings.calendarNoSessionsOnDay(lang: lang)}',
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(
                                color: AppColors.secondaryText(isDark: isDark),
                              ),
                        ),
                )
              : ListView.builder(
                  key: const Key('calendar_month_day_list'),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 80),
                  itemCount:
                      selectedDayActivities.length + selectedDayWorkouts.length,
                  itemBuilder: (context, idx) {
                    if (idx < selectedDayActivities.length) {
                      final a = selectedDayActivities[idx];
                      return TrainingPreviewCard(
                        activity: a,
                        onOpenCockpit: isV2Enabled
                            ? () => Navigator.of(context).push<void>(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        ActivityDetailScreen(activity: a),
                                  ),
                                )
                            : null,
                      );
                    }
                    final w =
                        selectedDayWorkouts[idx - selectedDayActivities.length];
                    return WorkoutCard(
                      workout: w,
                      onTap: () => showWorkoutDetailSheet(context, w),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Listenansicht: Chronologische `ListView.builder`-Liste aller Trainings.
  Widget _buildListView(
    BuildContext context,
    String athleteId, {
    required String lang,
    required bool isV2Enabled,
  }) {
    final workouts = isV2Enabled
        ? (ref
                .watch(athleteCurrentMonthWorkoutsProvider(athleteId))
                .valueOrNull ??
            const <PlannedWorkout>[])
        : const <PlannedWorkout>[];
    final activities = ref.watch(
      activitiesProvider.select((a) => a.valueOrNull ?? const <Activity>[]),
    );

    if (workouts.isEmpty && activities.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.event_note, size: 48, color: Colors.grey),
            const SizedBox(height: 12),
            Text(AppStrings.calendarNoCompletedSessions(lang: lang)),
            if (isV2Enabled) ...[
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () =>
                    showCreateWorkoutDialog(context, athleteId: athleteId),
                icon: const Icon(Icons.add),
                label: const Text('Erste Einheit planen'),
              ),
            ],
          ],
        ),
      );
    }

    return ListView.builder(
      key: const Key('calendar_chronological_list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
      itemCount: activities.length + workouts.length,
      itemBuilder: (context, index) {
        if (index < activities.length) {
          final a = activities[index];
          return TrainingPreviewCard(
            activity: a,
            onOpenCockpit: isV2Enabled
                ? () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => ActivityDetailScreen(activity: a),
                      ),
                    )
                : null,
          );
        }
        final w = workouts[index - activities.length];
        return WorkoutCard(
          workout: w,
          showDate: true,
          onTap: () => showWorkoutDetailSheet(context, w),
        );
      },
    );
  }
}
