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
import '../../../core/config/feature_flags.dart';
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
  static const List<String> _supportedCountries = [
    'DE',
    'AT',
    'CH',
    'ES',
    'IT',
    'FR',
    'NL',
    'BE',
    'LU',
    'GB',
    'US',
  ];

  late AthleteTrainingContext _ctx;
  late final TextEditingController _homeCityController;
  late final TextEditingController _homePostalCodeController;
  late final TextEditingController _altCityController;
  late final TextEditingController _equipmentNotesController;
  bool _isLocating = false;

  @override
  void initState() {
    super.initState();
    _ctx = widget.initialContext;
    _homeCityController = TextEditingController(text: _ctx.homeLocation.city);
    _homePostalCodeController =
        TextEditingController(text: _ctx.homeLocation.postalCode);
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
      if (_homePostalCodeController.text != _ctx.homeLocation.postalCode) {
        _homePostalCodeController.text = _ctx.homeLocation.postalCode;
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
    _homePostalCodeController.dispose();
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

      final updatedAvail =
          Map<int, DayAvailability>.from(_ctx.weeklyAvailability);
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

  /// Öffnet den Dialog zum Hinzufügen oder Bearbeiten eines zusätzlichen Aufenthaltsorts
  /// (Ort/Bezeichnung, Zeitraum `dd.mm.yy`, optional abweichende Trainingsmöglichkeiten & Notiz).
  Future<void> _addOrEditAwayLocation({AwayLocationEntry? existing}) async {
    if (widget.readOnly) return;
    final isEn = widget.isEn;
    final now = DateTime.now();
    String toIso(DateTime dt) =>
        '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    String fmtDdMmYy(String iso) {
      final dt = DateTime.tryParse(iso);
      if (dt == null) return iso;
      return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${(dt.year % 100).toString().padLeft(2, '0')}';
    }

    final cityCtrl = TextEditingController(text: existing?.city ?? '');
    final postalCodeCtrl =
        TextEditingController(text: existing?.postalCode ?? '');
    String selectedCountryCode = TrainingLocationInfo.normalizeCountryCode(
      existing?.countryCode,
    );
    StayLocationContext? selectedContextTag = existing?.contextTag;
    final contextCustomCtrl =
        TextEditingController(text: existing?.contextCustomText ?? '');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    String fromIso = existing?.fromDateIso.isNotEmpty == true
        ? existing!.fromDateIso
        : toIso(now);
    String toIsoVal = existing?.toDateIso.isNotEmpty == true
        ? existing!.toDateIso
        : toIso(now.add(const Duration(days: 4)));
    final selectedFacilities =
        List<TrainingFacility>.from(existing?.facilities ?? const []);

    try {
      final saved = await showDialog<AwayLocationEntry>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final accent = AppColors.primaryAccent(isDark: isDark);
            final onAccent = isDark ? AppColors.navy : AppColors.white;
            final primaryText = AppColors.primaryText(isDark: isDark);
            final secondaryText = AppColors.secondaryText(isDark: isDark);
            final subtleBg = AppColors.subtleSurface(isDark: isDark);

            return AlertDialog(
              title: Text(
                existing == null
                    ? (isEn ? 'Add Away Location' : 'Aufenthaltsort hinzufügen')
                    : (isEn
                        ? 'Edit Away Location'
                        : 'Aufenthaltsort bearbeiten'),
              ),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const Key('away_location_city_field'),
                        controller: cityCtrl,
                        decoration: InputDecoration(
                          labelText:
                              isEn ? 'Location / Name' : 'Ort / Bezeichnung',
                          hintText: isEn
                              ? 'e.g. Mallorca Training Camp'
                              : 'z. B. Mallorca Trainingslager',
                          prefixIcon: const Icon(
                            Icons.flight_takeoff_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              key: const Key('away_location_postal_code_field'),
                              controller: postalCodeCtrl,
                              decoration: InputDecoration(
                                labelText: isEn ? 'Postal Code' : 'PLZ',
                                hintText: '50667',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: DropdownButtonFormField<String>(
                              key: const Key('away_location_country_dropdown'),
                              initialValue: _supportedCountries
                                      .contains(selectedCountryCode)
                                  ? selectedCountryCode
                                  : 'DE',
                              decoration: InputDecoration(
                                labelText: isEn ? 'Country' : 'Land',
                                isDense: true,
                              ),
                              items: _supportedCountries
                                  .map(
                                    (code) => DropdownMenuItem<String>(
                                      value: code,
                                      child: Text(code),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setDialogState(
                                    () => selectedCountryCode = val,
                                  );
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Freiwilliger Anlass (Trainingslager, Urlaub, Dienstreise, Sonstiges)
                      Text(
                        isEn
                            ? 'Context / Occasion (optional)'
                            : 'Anlass / Kontext (freiwillig)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: secondaryText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: StayLocationContext.values.map((tag) {
                          final sel = selectedContextTag == tag;
                          return ChoiceChip(
                            key: Key('away_location_context_chip_${tag.code}'),
                            label: Text(
                              tag.label(isEn: isEn),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: sel ? onAccent : primaryText,
                              ),
                            ),
                            selected: sel,
                            selectedColor: accent,
                            backgroundColor: subtleBg,
                            showCheckmark: false,
                            onSelected: (v) {
                              setDialogState(() {
                                selectedContextTag = v ? tag : null;
                              });
                            },
                          );
                        }).toList(),
                      ),
                      if (selectedContextTag == StayLocationContext.other) ...[
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('away_location_context_custom_field'),
                          controller: contextCustomCtrl,
                          decoration: InputDecoration(
                            labelText: isEn
                                ? 'Custom occasion (optional)'
                                : 'Eigener Anlass (optional)',
                            hintText: isEn
                                ? 'e.g. Family visit'
                                : 'z. B. Familienbesuch',
                            isDense: true,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        key: const Key('away_location_date_range_button'),
                        icon: Icon(
                          Icons.date_range_outlined,
                          size: 18,
                          color: accent,
                        ),
                        label: Text(
                          '${fmtDdMmYy(fromIso)} – ${fmtDdMmYy(toIsoVal)}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: primaryText,
                          ),
                        ),
                        onPressed: () async {
                          final startDt = DateTime.tryParse(fromIso) ?? now;
                          final endDt = DateTime.tryParse(toIsoVal) ??
                              startDt.add(const Duration(days: 4));
                          final range = await showDateRangePicker(
                            context: ctx,
                            firstDate: DateTime(now.year - 1),
                            lastDate: DateTime(now.year + 2),
                            initialDateRange: DateTimeRange(
                              start: startDt,
                              end: endDt.isBefore(startDt) ? startDt : endDt,
                            ),
                          );
                          if (range != null) {
                            setDialogState(() {
                              fromIso = toIso(range.start);
                              toIsoVal = toIso(range.end);
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      Text(
                        isEn
                            ? 'Local facilities (optional override)'
                            : 'Abweichende Trainingsmöglichkeiten vor Ort (optional)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: secondaryText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: TrainingFacility.values.map((f) {
                          final sel = selectedFacilities.contains(f);
                          return FilterChip(
                            label: Text(
                              f.label(isEn: isEn),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: sel ? onAccent : primaryText,
                              ),
                            ),
                            selected: sel,
                            selectedColor: accent,
                            backgroundColor: subtleBg,
                            showCheckmark: false,
                            onSelected: (v) {
                              setDialogState(() {
                                if (v && !selectedFacilities.contains(f)) {
                                  selectedFacilities.add(f);
                                } else {
                                  selectedFacilities.remove(f);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('away_location_note_field'),
                        controller: noteCtrl,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText:
                              isEn ? 'Note (optional)' : 'Notiz (optional)',
                          hintText: isEn
                              ? 'e.g. Rental road bike, no pool'
                              : 'z. B. Mietrad vor Ort, kein Hallenbad',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(isEn ? 'Cancel' : 'Abbrechen'),
                ),
                ElevatedButton(
                  key: const Key('away_location_save_button'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                  ),
                  onPressed: () {
                    final city = cityCtrl.text.trim();
                    if (city.isEmpty) return;
                    Navigator.of(ctx).pop(
                      AwayLocationEntry(
                        id: existing?.id ??
                            'away_${DateTime.now().millisecondsSinceEpoch}',
                        city: city,
                        postalCode: postalCodeCtrl.text.trim(),
                        countryCode: selectedCountryCode,
                        contextTag: selectedContextTag,
                        contextCustomText:
                            selectedContextTag == StayLocationContext.other
                                ? contextCustomCtrl.text.trim()
                                : '',
                        fromDateIso: fromIso,
                        toDateIso: toIsoVal,
                        facilities: List<TrainingFacility>.from(
                          selectedFacilities,
                        ),
                        note: noteCtrl.text.trim(),
                      ),
                    );
                  },
                  child: Text(isEn ? 'Save' : 'Speichern'),
                ),
              ],
            );
          },
        ),
      );

      if (saved == null || !mounted) return;
      final nextList = List<AwayLocationEntry>.from(_ctx.awayLocations);
      final idx = nextList.indexWhere((e) => e.id == saved.id);
      if (idx >= 0) {
        nextList[idx] = saved;
      } else {
        nextList.add(saved);
      }
      nextList.sort((a, b) => a.fromDateIso.compareTo(b.fromDateIso));
      _emit(_ctx.copyWith(awayLocations: nextList));
    } finally {
      cityCtrl.dispose();
      postalCodeCtrl.dispose();
      contextCustomCtrl.dispose();
      noteCtrl.dispose();
    }
  }

  /// Entfernt einen zusätzlichen Aufenthaltsort aus der Liste.
  void _deleteAwayLocation(String id) {
    if (widget.readOnly) return;
    final nextList = _ctx.awayLocations.where((e) => e.id != id).toList();
    _emit(_ctx.copyWith(awayLocations: nextList));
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
    final totalHours =
        (_ctx.totalWeeklyAvailableMinutes / 60).toStringAsFixed(1);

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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.2 : 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  isEn ? '$totalHours h / wk' : '$totalHours h / Wo',
                  style: TextStyle(
                    fontSize: 11.5,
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
            isEn
                ? 'Location & Training Camp / Travel'
                : 'Wohnort & Alternativer Ort',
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
                    labelText: isEn
                        ? 'Home location (city)'
                        : 'Wohnort (Stadt / Region)',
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
          const SizedBox(height: 8),
          // Strukturierte PLZ + ISO-Land für den Haupt-Wohnort (V2.0.1)
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  key: const Key('training_context_home_postal_code_field'),
                  controller: _homePostalCodeController,
                  readOnly: widget.readOnly,
                  style: TextStyle(fontSize: 13, color: primaryText),
                  decoration: InputDecoration(
                    labelText: isEn ? 'Home postal code' : 'Wohnort PLZ',
                    hintText: '80331',
                    isDense: true,
                  ),
                  onChanged: (val) => _emit(
                    _ctx.copyWith(
                      homeLocation: _ctx.homeLocation.copyWith(postalCode: val),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  key: const Key('training_context_home_country_dropdown'),
                  initialValue: _supportedCountries
                          .contains(_ctx.homeLocation.countryCode)
                      ? _ctx.homeLocation.countryCode
                      : 'DE',
                  decoration: InputDecoration(
                    labelText: isEn ? 'Country' : 'Land',
                    isDense: true,
                  ),
                  items: _supportedCountries
                      .map(
                        (code) => DropdownMenuItem<String>(
                          value: code,
                          child: Text(code),
                        ),
                      )
                      .toList(),
                  onChanged: widget.readOnly
                      ? null
                      : (val) {
                          if (val != null) {
                            _emit(
                              _ctx.copyWith(
                                homeLocation: _ctx.homeLocation.copyWith(
                                  countryCode: val,
                                ),
                              ),
                            );
                          }
                        },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Beliebig viele zusätzliche Aufenthaltsorte (Trainingslager, Reisen, …)
          Row(
            children: [
              Expanded(
                child: Text(
                  isEn
                      ? 'Other Locations (Camps, Travel, …)'
                      : 'Andere Aufenthaltsorte (Trainingslager, Reisen, …)',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: primaryText,
                  ),
                ),
              ),
              if (!widget.readOnly)
                TextButton.icon(
                  key: const Key('training_context_add_away_location_button'),
                  onPressed: () => _addOrEditAwayLocation(),
                  icon: Icon(Icons.add, size: 16, color: accent),
                  label: Text(
                    isEn ? 'Add location' : 'Ort hinzufügen',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: accent,
                    ),
                  ),
                ),
            ],
          ),
          if (_ctx.awayLocations.isEmpty)
            Text(
              isEn
                  ? 'No additional locations scheduled.'
                  : 'Keine weiteren Aufenthaltsorte eingetragen.',
              style: TextStyle(fontSize: 11.5, color: secondaryText),
            )
          else
            for (final away in _ctx.awayLocations)
              Container(
                key: Key('away_location_card_${away.id}'),
                margin: const EdgeInsets.only(top: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.flight_takeoff_outlined,
                      size: 16,
                      color: accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            away.displayLabel(),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: primaryText,
                            ),
                          ),
                          if (away.contextDisplayLabel(isEn: isEn) != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: borderColor),
                                ),
                                child: Text(
                                  away.contextDisplayLabel(isEn: isEn)!,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: secondaryText,
                                  ),
                                ),
                              ),
                            ),
                          if (away.formattedDateRange().isNotEmpty)
                            Text(
                              away.formattedDateRange(),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: accent,
                              ),
                            ),
                          if (away.note.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                away.note,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: secondaryText,
                                ),
                              ),
                            ),
                          if (away.facilities.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                children: away.facilities
                                    .map(
                                      (f) => Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: cardBg,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border:
                                              Border.all(color: borderColor),
                                        ),
                                        child: Text(
                                          f.label(isEn: isEn),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: primaryText,
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!widget.readOnly) ...[
                      IconButton(
                        key: Key('away_location_edit_${away.id}'),
                        icon:
                            Icon(Icons.edit_outlined, size: 17, color: accent),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        tooltip: isEn ? 'Edit' : 'Bearbeiten',
                        onPressed: () => _addOrEditAwayLocation(existing: away),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        key: Key('away_location_delete_${away.id}'),
                        icon: Icon(
                          Icons.delete_outline,
                          size: 17,
                          color: AppColors.statusError(isDark: isDark),
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        tooltip: isEn ? 'Delete' : 'Löschen',
                        onPressed: () => _deleteAwayLocation(away.id),
                      ),
                    ],
                  ],
                ),
              ),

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
                        final next =
                            List<TrainingFacility>.from(_ctx.facilities);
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
              if (!widget.readOnly && FeatureFlags.enableCalendarTransfer)
                OutlinedButton.icon(
                  key: const Key('training_context_import_ics_button'),
                  onPressed: _importIcsBusySlots,
                  icon:
                      Icon(Icons.upload_file_outlined, size: 16, color: accent),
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
    final currentMin =
        minuteOptions.contains(day.maxMinutes) ? day.maxMinutes : 90;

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
                    isEn
                        ? 'Rest day / unavailable'
                        : 'Ruhetag / nicht verfügbar',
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
                  fontSize: 11.5,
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
