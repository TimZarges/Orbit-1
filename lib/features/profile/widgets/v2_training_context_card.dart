/// Datei-Header: `lib/features/profile/widgets/v2_training_context_card.dart`
/// Zweck: Interaktive V2-Profil-Sektion für Athleten-Verfügbarkeiten (Mo–So),
/// Trainingsmöglichkeiten (Rolle, Becken, Bahn, Studio etc.), Wohnort inkl.
/// optionaler Ortung, alternativen Aufenthaltsort (Trainingslager/Reise) sowie
/// lokalen Google-/Apple-Kalender-`.ics`-Import (rein clientseitig, DSGVO-sparsam).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/profile/widgets/`),
/// strikt konform zu `docs/design/COLOR_SYSTEM_V1.md` (Light=Navy, Dark=Volt) & DE/EN.
library;

import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../calendar/services/calendar_ics_service.dart';
import '../models/athlete_training_context.dart';
import '../services/location_helper.dart';

/// Karte zur Pflege (Athlet) bzw. Ansicht (Coach) von Verfügbarkeiten,
/// Trainingsmöglichkeiten und Wohnort/alternativem Standort.
class V2TrainingContextCard extends StatefulWidget {
  /// Aktueller Planungskontext des Athleten.
  final AthleteTrainingContext initialContext;

  /// Callback bei jeder Änderung im Kontext (für Speichern im Profil).
  final ValueChanged<AthleteTrainingContext> onChanged;

  /// Schreibgeschützte Ansicht (z. B. für Trainer).
  final bool readOnly;

  /// Englische Oberfläche (`true`) oder Deutsch (`false`).
  final bool isEn;

  /// Erstellt die [V2TrainingContextCard].
  const V2TrainingContextCard({
    super.key,
    required this.initialContext,
    required this.onChanged,
    this.readOnly = false,
    this.isEn = false,
  });

  @override
  State<V2TrainingContextCard> createState() => _V2TrainingContextCardState();
}

class _V2TrainingContextCardState extends State<V2TrainingContextCard> {
  late AthleteTrainingContext _ctx;
  late final TextEditingController _homeCityController;
  late final TextEditingController _altCityController;
  late final TextEditingController _equipmentNotesController;
  bool _isLocating = false;

  @override
  void initState() {
    super.initState();
    _ctx = widget.initialContext;
    _homeCityController = TextEditingController(text: _ctx.homeLocation.city);
    _altCityController =
        TextEditingController(text: _ctx.alternativeLocation.city);
    _equipmentNotesController =
        TextEditingController(text: _ctx.equipmentNotes);
  }

  @override
  void didUpdateWidget(covariant V2TrainingContextCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialContext != widget.initialContext &&
        widget.initialContext != _ctx) {
      _ctx = widget.initialContext;
      if (_homeCityController.text != _ctx.homeLocation.city) {
        _homeCityController.text = _ctx.homeLocation.city;
      }
      if (_altCityController.text != _ctx.alternativeLocation.city) {
        _altCityController.text = _ctx.alternativeLocation.city;
      }
      if (_equipmentNotesController.text != _ctx.equipmentNotes) {
        _equipmentNotesController.text = _ctx.equipmentNotes;
      }
    }
  }

  @override
  void dispose() {
    _homeCityController.dispose();
    _altCityController.dispose();
    _equipmentNotesController.dispose();
    super.dispose();
  }

  /// Aktualisiert den lokalen Zustand und meldet ihn sofort an das Eltern-Widget.
  void _emit(AthleteTrainingContext next) {
    setState(() => _ctx = next);
    widget.onChanged(next);
  }

  /// Fragt einmalig auf expliziten Klick die aktuelle Position ab (DSGVO-Opt-in).
  Future<void> _locateUser({required bool forAlternative}) async {
    if (_isLocating || widget.readOnly) return;
    setState(() => _isLocating = true);
    try {
      final detected = await detectCurrentLocation();
      if (!mounted) return;
      if (detected == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.isEn
                  ? 'Location permission denied or unavailable — please enter city manually.'
                  : 'Standort-Ortung abgelehnt oder nicht verfügbar – bitte Ort einfach manuell eintragen.',
            ),
          ),
        );
        return;
      }
      final coordLabel =
          '${detected.lat.toStringAsFixed(3)}° N, ${detected.lng.toStringAsFixed(3)}° E';
      if (forAlternative) {
        final nextAlt = _ctx.alternativeLocation.copyWith(
          lat: detected.lat,
          lng: detected.lng,
          city: _ctx.alternativeLocation.city.trim().isEmpty
              ? coordLabel
              : _ctx.alternativeLocation.city,
        );
        if (_altCityController.text.trim().isEmpty) {
          _altCityController.text = coordLabel;
        }
        _emit(_ctx.copyWith(alternativeLocation: nextAlt));
      } else {
        final nextHome = _ctx.homeLocation.copyWith(
          lat: detected.lat,
          lng: detected.lng,
          city: _ctx.homeLocation.city.trim().isEmpty
              ? coordLabel
              : _ctx.homeLocation.city,
        );
        if (_homeCityController.text.trim().isEmpty) {
          _homeCityController.text = coordLabel;
        }
        _emit(_ctx.copyWith(homeLocation: nextHome));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.isEn
                ? 'Coordinates captured ($coordLabel).'
                : 'Standort erfasst ($coordLabel).',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  /// Importiert eine `.ics`-Datei (z. B. aus Google/Apple Kalender) rein lokal im Client,
  /// ohne private Termin-Titel zu speichern, und markiert belegte Zeitfenster pro Wochentag.
  Future<void> _importIcsBusySlots() async {
    if (widget.readOnly) return;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['ics'],
      );
      if (files.isEmpty) return;
      final bytes = await files.first.readAsBytes();
      if (bytes.isEmpty) return;

      final content = utf8.decode(bytes, allowMalformed: true);
      final result = CalendarIcsService.parseBusySlotsFromIcs(content);

      final updatedAvail = Map<int, DayAvailability>.from(_ctx.weeklyAvailability);
      for (int d = 1; d <= 7; d++) {
        final busy = result.busyWindowsByWeekday[d] ?? const <String>[];
        updatedAvail[d] = _ctx.availabilityForWeekday(d).copyWith(
              busyWindows: busy,
            );
      }

      _emit(
        _ctx.copyWith(
          weeklyAvailability: updatedAvail,
          icsImportedAtIso: DateTime.now().toIso8601String(),
        ),
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.isEn
                  ? 'Imported ${result.parsedEventsCount} busy time windows locally (no private titles saved).'
                  : '${result.parsedEventsCount} belegte Zeitfenster lokal übernommen (ohne private Termin-Titel).',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.isEn
                  ? 'Could not import .ics file: $e'
                  : 'Kalenderdatei (.ics) konnte nicht gelesen werden: $e',
            ),
          ),
        );
      }
    }
  }

  /// Wählt einen optionalen Zeitraum (Von / Bis) für den alternativen Aufenthaltsort.
  Future<void> _pickAlternativeDateRange() async {
    if (widget.readOnly) return;
    final now = DateTime.now();
    final initialStart =
        DateTime.tryParse(_ctx.alternativeLocation.fromDateIso ?? '') ?? now;
    final initialEnd =
        DateTime.tryParse(_ctx.alternativeLocation.toDateIso ?? '') ??
            initialStart.add(const Duration(days: 7));
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
      initialDateRange: DateTimeRange(
        start: initialStart,
        end: initialEnd.isBefore(initialStart) ? initialStart : initialEnd,
      ),
    );
    if (range == null || !mounted) return;
    String toIso(DateTime dt) =>
        '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    _emit(
      _ctx.copyWith(
        alternativeLocation: _ctx.alternativeLocation.copyWith(
          fromDateIso: toIso(range.start),
          toDateIso: toIso(range.end),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final isEn = widget.isEn;
    final dayNames = isEn
        ? const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
        : const ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
    final totalHours = (_ctx.totalWeeklyAvailableMinutes / 60).toStringAsFixed(1);

    return Container(
      key: const Key('v2_training_context_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Kopfzeile
          Row(
            children: [
              Icon(Icons.event_available_outlined, color: accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isEn
                      ? 'Availability, Facilities & Location'
                      : 'Verfügbarkeit, Trainingsmöglichkeiten & Standort',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: primaryText,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.2 : 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isEn ? '$totalHours h / wk' : '$totalHours h / Wo',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isEn
                ? 'Helps your coach plan realistic sessions around your schedule, equipment and current location.'
                : 'Hilft deinem Trainer, realistische Einheiten passend zu deiner Zeit, Infrastruktur und deinem Standort zu planen.',
            style: TextStyle(fontSize: 12, color: secondaryText),
          ),

          const SizedBox(height: 16),
          // 1. STANDORT & ALTERNATIVER ORT
          Text(
            isEn ? 'Location & Training Camp / Travel' : 'Wohnort & Alternativer Ort',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: primaryText,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('training_context_home_city_field'),
                  controller: _homeCityController,
                  readOnly: widget.readOnly,
                  style: TextStyle(fontSize: 13, color: primaryText),
                  decoration: InputDecoration(
                    labelText: isEn ? 'Home location (city)' : 'Wohnort (Stadt / Region)',
                    hintText: isEn ? 'e.g. Munich' : 'z. B. München',
                    prefixIcon: const Icon(Icons.home_outlined, size: 18),
                    isDense: true,
                  ),
                  onChanged: (val) => _emit(
                    _ctx.copyWith(
                      homeLocation: _ctx.homeLocation.copyWith(city: val),
                    ),
                  ),
                ),
              ),
              if (!widget.readOnly) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: const Key('training_context_locate_home_button'),
                  onPressed: _isLocating
                      ? null
                      : () => _locateUser(forAlternative: false),
                  icon: _isLocating
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.my_location, size: 16, color: accent),
                  label: Text(isEn ? 'Locate' : 'Orten'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            key: const Key('training_context_alt_location_switch'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              isEn
                  ? 'Currently at an alternative location (camp / travel)'
                  : 'Aktuell an einem alternativen Ort (Trainingslager / Reise)',
              style: TextStyle(fontSize: 12.5, color: primaryText),
            ),
            value: _ctx.useAlternativeLocation,
            activeThumbColor: accent,
            onChanged: widget.readOnly
                ? null
                : (v) => _emit(_ctx.copyWith(useAlternativeLocation: v)),
          ),
          if (_ctx.useAlternativeLocation ||
              _ctx.alternativeLocation.hasValue) ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('training_context_alt_city_field'),
                    controller: _altCityController,
                    readOnly: widget.readOnly,
                    style: TextStyle(fontSize: 13, color: primaryText),
                    decoration: InputDecoration(
                      labelText: isEn
                          ? 'Alternative location'
                          : 'Alternativer Ort (z. B. Mallorca)',
                      prefixIcon:
                          const Icon(Icons.flight_takeoff_outlined, size: 18),
                      isDense: true,
                    ),
                    onChanged: (val) => _emit(
                      _ctx.copyWith(
                        alternativeLocation:
                            _ctx.alternativeLocation.copyWith(city: val),
                      ),
                    ),
                  ),
                ),
                if (!widget.readOnly) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    icon: Icon(Icons.my_location, size: 18, color: accent),
                    tooltip: isEn ? 'Locate current position' : 'Aktuellen Ort erfassen',
                    onPressed: _isLocating
                        ? null
                        : () => _locateUser(forAlternative: true),
                  ),
                  IconButton(
                    icon: Icon(Icons.date_range_outlined, size: 18, color: accent),
                    tooltip: isEn ? 'Select date range' : 'Zeitraum wählen',
                    onPressed: _pickAlternativeDateRange,
                  ),
                ],
              ],
            ),
            if (_ctx.alternativeLocation.fromDateIso != null &&
                _ctx.alternativeLocation.toDateIso != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _ctx.alternativeLocation.displayLabel(includeDates: true),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
          ],

          const SizedBox(height: 16),
          Divider(color: borderColor),
          const SizedBox(height: 12),

          // 2. TRAININGSMÖGLICHKEITEN / INFRASTRUKTUR
          Text(
            isEn ? 'Available Training Facilities' : 'Trainingsmöglichkeiten',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: primaryText,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: TrainingFacility.values.map((facility) {
              final selected = _ctx.facilities.contains(facility);
              return FilterChip(
                key: Key('facility_chip_${facility.code}'),
                avatar: Icon(
                  facility.icon,
                  size: 15,
                  color: selected ? onAccent : secondaryText,
                ),
                label: Text(
                  facility.label(isEn: isEn),
                  style: TextStyle(
                    fontSize: 12,
                    color: selected ? onAccent : primaryText,
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                selected: selected,
                selectedColor: accent,
                backgroundColor: subtleBg,
                showCheckmark: false,
                onSelected: widget.readOnly
                    ? null
                    : (val) {
                        final next = List<TrainingFacility>.from(_ctx.facilities);
                        if (val && !next.contains(facility)) {
                          next.add(facility);
                        } else {
                          next.remove(facility);
                        }
                        _emit(_ctx.copyWith(facilities: next));
                      },
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('training_context_equipment_notes_field'),
            controller: _equipmentNotesController,
            readOnly: widget.readOnly,
            maxLines: 2,
            style: TextStyle(fontSize: 12.5, color: primaryText),
            decoration: InputDecoration(
              labelText: isEn
                  ? 'Additional equipment / club times (optional)'
                  : 'Zusatzhinweise zu Material / Vereinszeiten (optional)',
              hintText: isEn
                  ? 'e.g. Powermeter on road bike, club swim Tue/Thu 19:00'
                  : 'z. B. Powermeter am Rennrad, Vereinsschwimmen Di/Do 19:00',
              isDense: true,
            ),
            onChanged: (val) => _emit(_ctx.copyWith(equipmentNotes: val)),
          ),

          const SizedBox(height: 16),
          Divider(color: borderColor),
          const SizedBox(height: 12),

          // 3. WOCHEN-VERFÜGBARKEIT (MO–SO) + GOOGLE/APPLE .ICS-IMPORT
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                isEn
                    ? 'Weekly Availability (Mon–Sun)'
                    : 'Wöchentliche Verfügbarkeit (Mo–So)',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: primaryText,
                ),
              ),
              if (!widget.readOnly)
                OutlinedButton.icon(
                  key: const Key('training_context_import_ics_button'),
                  onPressed: _importIcsBusySlots,
                  icon: Icon(Icons.upload_file_outlined, size: 16, color: accent),
                  label: Text(
                    isEn
                        ? 'Import Google/Apple (.ics)'
                        : 'Kalender importieren (.ics)',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (int d = 1; d <= 7; d++) ...[
            _buildDayAvailabilityRow(
              weekday: d,
              dayLabel: dayNames[d - 1],
              day: _ctx.availabilityForWeekday(d),
              isDark: isDark,
              accent: accent,
              subtleBg: subtleBg,
              borderColor: borderColor,
              primaryText: primaryText,
              secondaryText: secondaryText,
              isEn: isEn,
            ),
          ],
        ],
      ),
    );
  }

  /// Rendert eine kompakte Wochentags-Zeile (Verfügbar, max. Minuten, Zeitfenster & Belegt-Info).
  Widget _buildDayAvailabilityRow({
    required int weekday,
    required String dayLabel,
    required DayAvailability day,
    required bool isDark,
    required Color accent,
    required Color subtleBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required bool isEn,
  }) {
    const minuteOptions = [30, 45, 60, 90, 120, 150, 180, 240, 300];
    final currentMin = minuteOptions.contains(day.maxMinutes)
        ? day.maxMinutes
        : 90;

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: subtleBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 34,
                child: Text(
                  dayLabel,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                    color: day.available ? primaryText : secondaryText,
                  ),
                ),
              ),
              Switch(
                key: Key('availability_day_switch_$weekday'),
                value: day.available,
                activeThumbColor: accent,
                onChanged: widget.readOnly
                    ? null
                    : (val) {
                        final nextMap = Map<int, DayAvailability>.from(
                          _ctx.weeklyAvailability,
                        );
                        nextMap[weekday] = day.copyWith(
                          available: val,
                          maxMinutes: val && day.maxMinutes == 0 ? 60 : null,
                        );
                        _emit(_ctx.copyWith(weeklyAvailability: nextMap));
                      },
              ),
              if (!day.available)
                Expanded(
                  child: Text(
                    isEn ? 'Rest day / unavailable' : 'Ruhetag / nicht verfügbar',
                    style: TextStyle(fontSize: 12, color: secondaryText),
                  ),
                )
              else ...[
                DropdownButton<int>(
                  value: currentMin,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: primaryText,
                  ),
                  items: minuteOptions
                      .map(
                        (m) => DropdownMenuItem<int>(
                          value: m,
                          child: Text('$m min'),
                        ),
                      )
                      .toList(),
                  onChanged: widget.readOnly
                      ? null
                      : (val) {
                          if (val == null) return;
                          final nextMap = Map<int, DayAvailability>.from(
                            _ctx.weeklyAvailability,
                          );
                          nextMap[weekday] = day.copyWith(maxMinutes: val);
                          _emit(_ctx.copyWith(weeklyAvailability: nextMap));
                        },
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButton<AvailabilityTimeSlot>(
                    value: day.preferredSlot,
                    isDense: true,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    style: TextStyle(fontSize: 12, color: secondaryText),
                    items: AvailabilityTimeSlot.values
                        .map(
                          (slot) => DropdownMenuItem<AvailabilityTimeSlot>(
                            value: slot,
                            child: Text(slot.label(isEn: isEn)),
                          ),
                        )
                        .toList(),
                    onChanged: widget.readOnly
                        ? null
                        : (val) {
                            if (val == null) return;
                            final nextMap = Map<int, DayAvailability>.from(
                              _ctx.weeklyAvailability,
                            );
                            nextMap[weekday] = day.copyWith(preferredSlot: val);
                            _emit(_ctx.copyWith(weeklyAvailability: nextMap));
                          },
                  ),
                ),
              ],
            ],
          ),
          if (day.busyWindows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 34, top: 2, bottom: 2),
              child: Text(
                '${isEn ? 'Calendar busy:' : 'Kalender belegt:'} ${day.busyWindows.take(4).join(', ')}',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.statusWarning(isDark: isDark),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
