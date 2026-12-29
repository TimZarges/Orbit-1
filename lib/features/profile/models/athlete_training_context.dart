/// Datei-Header: `lib/features/profile/models/athlete_training_context.dart`
/// Zweck: Datenmodell für Athleten-Verfügbarkeiten (Mo–So), Trainingsmöglichkeiten
/// (Rolle, Becken, Bahn, Studio etc.), Wohnort sowie optionalen alternativen Standort
/// (z. B. Trainingslager/Reise) inkl. DSGVO-sparsamer Kalender-Blocker aus `.ics`-Import.
/// Architektur-Einordnung: Domänen- & Datenschicht (`lib/features/profile/models/`),
/// gespeichert unter `users/{uid}.trainingContext` für direkte Coach-Sicht im Kalender.
library;

import 'package:flutter/material.dart';

/// Bevorzugtes Tageszeitfenster für das Training an einem Wochentag.
enum AvailabilityTimeSlot {
  /// Morgens (ca. 05:30–10:00 Uhr).
  morning('MORNING', 'Morgens', 'Morning'),

  /// Mittags (ca. 11:00–14:30 Uhr).
  midday('MIDDAY', 'Mittags', 'Midday'),

  /// Abends (ca. 17:00–21:30 Uhr).
  evening('EVENING', 'Abends', 'Evening'),

  /// Flexibel über den Tag verteilt.
  flexible('FLEXIBLE', 'Flexibel', 'Flexible');

  /// Stabiler Firestore-Schlüssel.
  final String code;

  /// Deutsche Bezeichnung.
  final String labelDe;

  /// Englische Bezeichnung.
  final String labelEn;

  const AvailabilityTimeSlot(this.code, this.labelDe, this.labelEn);

  /// Liefert die lokalisierte Bezeichnung.
  String label({required bool isEn}) => isEn ? labelEn : labelDe;

  /// Parst einen Firestore-Code sicher auf ein [AvailabilityTimeSlot].
  static AvailabilityTimeSlot fromCode(String? raw) {
    final upper = (raw ?? '').trim().toUpperCase();
    for (final slot in values) {
      if (slot.code == upper) return slot;
    }
    return AvailabilityTimeSlot.flexible;
  }
}

/// Verfügbare Trainingsmöglichkeiten & Infrastruktur eines Athleten.
enum TrainingFacility {
  /// Indoor-Rolle / Smart-Trainer (Zwift, MyWhoosh, icTrainer).
  indoorTrainer(
    'INDOOR_TRAINER',
    'Rolle / Smart-Trainer',
    'Indoor Trainer',
    Icons.pedal_bike,
  ),

  /// Rennrad / Zeitfahrrad draußen.
  roadBike(
    'ROAD_BIKE',
    'Rennrad / TT',
    'Road / TT Bike',
    Icons.directions_bike,
  ),

  /// Gravelbike oder Mountainbike.
  gravelMtb('GRAVEL_MTB', 'Gravel / MTB', 'Gravel / MTB', Icons.terrain),

  /// 25-Meter-Schwimmbecken.
  pool25m('POOL_25M', '25m Becken', '25m Pool', Icons.pool),

  /// 50-Meter-Langbahn.
  pool50m('POOL_50M', '50m Becken', '50m Pool', Icons.waves),

  /// Freiwasser (See / Meer).
  openWater('OPEN_WATER', 'Freiwasser', 'Open Water', Icons.water),

  /// 400m Laufbahn / Stadion.
  runningTrack(
    'RUNNING_TRACK',
    '400m Laufbahn',
    'Running Track',
    Icons.directions_run,
  ),

  /// Laufband indoor.
  treadmill('TREADMILL', 'Laufband', 'Treadmill', Icons.speed),

  /// Fitnessstudio / Kraftraum.
  gymStrength(
    'GYM_STRENGTH',
    'Kraftraum / Studio',
    'Gym / Strength',
    Icons.fitness_center,
  ),

  /// Berge / längere Anstiege in der Umgebung.
  hillsMountains(
    'HILLS_MOUNTAINS',
    'Berge / Anstiege',
    'Hills / Mountains',
    Icons.landscape,
  );

  /// Stabiler Firestore-Schlüssel.
  final String code;

  /// Deutsche Bezeichnung.
  final String labelDe;

  /// Englische Bezeichnung.
  final String labelEn;

  /// Passendes Material-Icon.
  final IconData icon;

  const TrainingFacility(this.code, this.labelDe, this.labelEn, this.icon);

  /// Liefert die lokalisierte Bezeichnung.
  String label({required bool isEn}) => isEn ? labelEn : labelDe;

  /// Löst einen Firestore-Code sicher auf ein [TrainingFacility] auf.
  static TrainingFacility? fromCode(String? raw) {
    final upper = (raw ?? '').trim().toUpperCase();
    for (final f in values) {
      if (f.code == upper) return f;
    }
    return null;
  }
}

/// Trainingsverfügbarkeit für einen einzelnen Wochentag (`1 = Mo` bis `7 = So`).
class DayAvailability {
  /// ISO-Wochentag (`1 = Montag` .. `7 = Sonntag`).
  final int weekday;

  /// Gibt an, ob an diesem Tag grundsätzlich trainiert werden kann.
  final bool available;

  /// Maximal verfügbare Trainingszeit in Minuten (0 bei Ruhetag).
  final int maxMinutes;

  /// Bevorzugtes Tageszeitfenster.
  final AvailabilityTimeSlot preferredSlot;

  /// Optionale kurze Notiz (z. B. „Vereinsschwimmen 19:00“).
  final String note;

  /// Aus `.ics`-Import erkannte belegte Zeitfenster (ohne private Termin-Titel).
  final List<String> busyWindows;

  /// Erstellt eine [DayAvailability].
  const DayAvailability({
    required this.weekday,
    this.available = true,
    this.maxMinutes = 90,
    this.preferredSlot = AvailabilityTimeSlot.flexible,
    this.note = '',
    this.busyWindows = const [],
  });

  /// Erstellt eine Kopie mit gezielt geänderten Feldern.
  DayAvailability copyWith({
    bool? available,
    int? maxMinutes,
    AvailabilityTimeSlot? preferredSlot,
    String? note,
    List<String>? busyWindows,
  }) {
    return DayAvailability(
      weekday: weekday,
      available: available ?? this.available,
      maxMinutes: maxMinutes ?? this.maxMinutes,
      preferredSlot: preferredSlot ?? this.preferredSlot,
      note: note ?? this.note,
      busyWindows: busyWindows ?? this.busyWindows,
    );
  }

  /// Serialisiert die Tagesverfügbarkeit für Firestore.
  Map<String, dynamic> toMap() {
    return {
      'weekday': weekday,
      'available': available,
      'maxMinutes': available ? maxMinutes : 0,
      'preferredSlot': preferredSlot.code,
      if (note.trim().isNotEmpty) 'note': note.trim(),
      if (busyWindows.isNotEmpty) 'busyWindows': busyWindows,
    };
  }

  /// Deserialisiert eine Tagesverfügbarkeit aus Firestore.
  factory DayAvailability.fromMap(Map<String, dynamic> map, int fallbackDay) {
    final day = (map['weekday'] as num?)?.toInt() ?? fallbackDay;
    final avail = map['available'] as bool? ?? true;
    final mins = (map['maxMinutes'] as num?)?.toInt() ?? (avail ? 90 : 0);
    final rawBusy = (map['busyWindows'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        const <String>[];
    return DayAvailability(
      weekday: day.clamp(1, 7),
      available: avail,
      maxMinutes: mins.clamp(0, 600),
      preferredSlot:
          AvailabilityTimeSlot.fromCode(map['preferredSlot'] as String?),
      note: (map['note'] as String?) ?? '',
      busyWindows: rawBusy,
    );
  }
}

/// Ortsangabe (Wohnort oder alternativer Trainingsort wie Trainingslager/Reise).
class TrainingLocationInfo {
  /// Ortsname / Region (z. B. „München“ oder „Mallorca“).
  final String city;

  /// Optionale Postleitzahl (z. B. `"50667"`).
  final String postalCode;

  /// ISO-3166-1 alpha-2 Ländercode (z. B. `"DE"`, `"AT"`, `"CH"`, Standard `"DE"`).
  final String countryCode;

  /// Optionale geografische Breite (nur nach explizitem Ortungs-Opt-in).
  final double? lat;

  /// Optionale geografische Länge (nur nach explizitem Ortungs-Opt-in).
  final double? lng;

  /// Optionaler Starttag für alternativen Ort (`yyyy-MM-dd`).
  final String? fromDateIso;

  /// Optionaler Endtag für alternativen Ort (`yyyy-MM-dd`).
  final String? toDateIso;

  /// Erstellt eine [TrainingLocationInfo].
  const TrainingLocationInfo({
    this.city = '',
    this.postalCode = '',
    this.countryCode = 'DE',
    this.lat,
    this.lng,
    this.fromDateIso,
    this.toDateIso,
  });

  /// Normalisiert einen ISO-3166-1 alpha-2 Ländercode (z. B. `"de"` → `"DE"`).
  static String normalizeCountryCode(String? raw, {String fallback = 'DE'}) {
    final cleaned = (raw ?? '').trim().toUpperCase();
    if (RegExp(r'^[A-Z]{2}$').hasMatch(cleaned)) {
      return cleaned;
    }
    return fallback;
  }

  /// Gibt `true` zurück, wenn Ortsname, PLZ oder Koordinaten vorhanden sind.
  bool get hasValue =>
      city.trim().isNotEmpty ||
      postalCode.trim().isNotEmpty ||
      (lat != null && lng != null);

  /// Formatiert den Ort kompakt inkl. optionaler PLZ, Land und Datum.
  String displayLabel({bool includeDates = false}) {
    final cleanCity = city.trim();
    final cleanPlz = postalCode.trim();
    final cleanCountry = countryCode.trim().toUpperCase();
    final parts = <String>[
      if (cleanPlz.isNotEmpty) cleanPlz,
      if (cleanCity.isNotEmpty) cleanCity,
    ];
    String base = parts.isNotEmpty
        ? parts.join(' ')
        : (lat != null && lng != null
            ? '${lat!.toStringAsFixed(2)}° N, ${lng!.toStringAsFixed(2)}° E'
            : '');
    if (base.isNotEmpty && cleanPlz.isNotEmpty && cleanCountry.isNotEmpty) {
      base = '$base ($cleanCountry)';
    }
    if (!includeDates || base.isEmpty) return base;
    if (fromDateIso != null &&
        fromDateIso!.isNotEmpty &&
        toDateIso != null &&
        toDateIso!.isNotEmpty) {
      return '$base (${_fmtDdMmYy(fromDateIso!)}–${_fmtDdMmYy(toDateIso!)})';
    }
    return base;
  }

  /// Wandelt `yyyy-MM-dd` in `dd.mm.yy` um.
  static String _fmtDdMmYy(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = (dt.year % 100).toString().padLeft(2, '0');
    return '$d.$m.$y';
  }

  /// Erstellt eine Kopie mit gezielt aktualisierten Feldern.
  TrainingLocationInfo copyWith({
    String? city,
    String? postalCode,
    String? countryCode,
    double? lat,
    double? lng,
    bool clearCoordinates = false,
    String? fromDateIso,
    String? toDateIso,
  }) {
    return TrainingLocationInfo(
      city: city ?? this.city,
      postalCode: postalCode ?? this.postalCode,
      countryCode: countryCode != null
          ? normalizeCountryCode(countryCode, fallback: this.countryCode)
          : this.countryCode,
      lat: clearCoordinates ? null : (lat ?? this.lat),
      lng: clearCoordinates ? null : (lng ?? this.lng),
      fromDateIso: fromDateIso ?? this.fromDateIso,
      toDateIso: toDateIso ?? this.toDateIso,
    );
  }

  /// Serialisiert die Ortsangabe für Firestore.
  Map<String, dynamic> toMap() {
    return {
      if (city.trim().isNotEmpty) 'city': city.trim(),
      if (postalCode.trim().isNotEmpty) 'postalCode': postalCode.trim(),
      if (countryCode.trim().isNotEmpty)
        'countryCode': normalizeCountryCode(countryCode),
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      if (fromDateIso != null && fromDateIso!.isNotEmpty)
        'fromDateIso': fromDateIso,
      if (toDateIso != null && toDateIso!.isNotEmpty) 'toDateIso': toDateIso,
    };
  }

  /// Deserialisiert eine Ortsangabe abwärtskompatibel aus Firestore
  /// (bestehende Freitext-Einträge ohne `postalCode`/`countryCode` bleiben lesbar).
  factory TrainingLocationInfo.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const TrainingLocationInfo();
    return TrainingLocationInfo(
      city: (map['city'] as String?) ?? '',
      postalCode: (map['postalCode'] as String?) ?? '',
      countryCode: normalizeCountryCode(map['countryCode'] as String?),
      lat: (map['lat'] as num?)?.toDouble(),
      lng: (map['lng'] as num?)?.toDouble(),
      fromDateIso: map['fromDateIso'] as String?,
      toDateIso: map['toDateIso'] as String?,
    );
  }
}

/// Freiwilliger Anlass / Kontext eines alternativen Aufenthaltsorts (V2.0.1).
enum StayLocationContext {
  /// Trainingslager.
  trainingCamp('TRAINING_CAMP'),

  /// Urlaub.
  vacation('VACATION'),

  /// Dienstreise.
  businessTrip('BUSINESS_TRIP'),

  /// Sonstiges (optional mit eigenem Freitext).
  other('OTHER');

  /// Stabiler Firestore-Code.
  final String code;

  const StayLocationContext(this.code);

  /// Lokalisiertes Anzeige-Label (DE/EN).
  String label({required bool isEn}) {
    switch (this) {
      case StayLocationContext.trainingCamp:
        return isEn ? 'Training camp' : 'Trainingslager';
      case StayLocationContext.vacation:
        return isEn ? 'Vacation' : 'Urlaub';
      case StayLocationContext.businessTrip:
        return isEn ? 'Business trip' : 'Dienstreise';
      case StayLocationContext.other:
        return isEn ? 'Other' : 'Sonstiges';
    }
  }

  /// Parst einen gespeicherten Code fehlertolerant.
  static StayLocationContext? fromCode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final upper = raw.trim().toUpperCase();
    for (final v in StayLocationContext.values) {
      if (v.code == upper) return v;
    }
    return null;
  }
}

/// Einzelner zusätzlicher Aufenthaltsort (z. B. Trainingslager oder Dienstreise)
/// mit strukturierter Postleitzahl (`postalCode`), ISO-3166-1 alpha-2 Land (`countryCode`),
/// freiwilligem Anlass (`contextTag`/`contextCustomText`), Zeitraum (`dd.mm.yy`),
/// optional abweichenden Trainingsmöglichkeiten und Notiz.
class AwayLocationEntry {
  /// Eindeutige lokale/Firestore-ID des Eintrags.
  final String id;

  /// Ort oder Bezeichnung (z. B. „Mallorca“ oder „München“).
  final String city;

  /// Strukturierte Postleitzahl (optional, abwärtskompatibel zu Freitext-Alt-Daten).
  final String postalCode;

  /// ISO-3166-1 alpha-2 Ländercode (z. B. `DE`, `AT`, `CH`, `ES`; Standard `DE`).
  final String countryCode;

  /// Freiwilliger Anlass-Tag (Trainingslager, Urlaub, Dienstreise, Sonstiges).
  final StayLocationContext? contextTag;

  /// Optionaler Freitext-Anlass (z. B. bei [StayLocationContext.other]).
  final String contextCustomText;

  /// Startdatum des Aufenthalts (`yyyy-MM-dd`).
  final String fromDateIso;

  /// Enddatum des Aufenthalts (`yyyy-MM-dd`).
  final String toDateIso;

  /// Optional abweichende Trainingsmöglichkeiten vor Ort (leer = Heim-Ausstattung).
  final List<TrainingFacility> facilities;

  /// Optionale kurze Notiz (z. B. „Mietrad vor Ort, kein Hallenbad“).
  final String note;

  /// Optionale geografische Breite.
  final double? lat;

  /// Optionale geografische Länge.
  final double? lng;

  /// Erstellt einen [AwayLocationEntry].
  const AwayLocationEntry({
    required this.id,
    required this.city,
    this.postalCode = '',
    this.countryCode = 'DE',
    this.contextTag,
    this.contextCustomText = '',
    required this.fromDateIso,
    required this.toDateIso,
    this.facilities = const [],
    this.note = '',
    this.lat,
    this.lng,
  });

  /// Liefert den lokalisierten freiwilligen Anlass (oder `null`, falls nicht gesetzt).
  String? contextDisplayLabel({required bool isEn}) {
    final custom = contextCustomText.trim();
    if (contextTag == StayLocationContext.other && custom.isNotEmpty) {
      return custom;
    }
    if (contextTag != null) {
      return contextTag!.label(isEn: isEn);
    }
    return custom.isNotEmpty ? custom : null;
  }

  /// Formatiert den Aufenthaltsort inkl. optionaler PLZ & ISO-Ländercode.
  String displayLabel() {
    final cleanCity = city.trim();
    final cleanPlz = postalCode.trim();
    final cleanCountry = countryCode.trim().toUpperCase();
    if (cleanPlz.isNotEmpty) {
      return cleanCity.isNotEmpty
          ? '$cleanPlz $cleanCity ($cleanCountry)'
          : '$cleanPlz ($cleanCountry)';
    }
    return cleanCity;
  }

  /// Prüft, ob [day] innerhalb von `[fromDateIso, toDateIso]` liegt.
  bool containsDay(DateTime day) {
    if (city.trim().isEmpty && postalCode.trim().isEmpty) return false;
    final target = DateTime(day.year, day.month, day.day);
    final startRaw = DateTime.tryParse(fromDateIso);
    final endRaw = DateTime.tryParse(toDateIso);
    if (startRaw != null && endRaw != null) {
      final start = DateTime(startRaw.year, startRaw.month, startRaw.day);
      final end = DateTime(endRaw.year, endRaw.month, endRaw.day);
      return !target.isBefore(start) && !target.isAfter(end);
    }
    if (startRaw != null) {
      final start = DateTime(startRaw.year, startRaw.month, startRaw.day);
      return target == start;
    }
    return false;
  }

  /// Formatiert den Zeitraum im ORBIT-Format `dd.mm.yy–dd.mm.yy`.
  String formattedDateRange() {
    String fmt(String iso) {
      final dt = DateTime.tryParse(iso);
      if (dt == null) return iso;
      final d = dt.day.toString().padLeft(2, '0');
      final m = dt.month.toString().padLeft(2, '0');
      final y = (dt.year % 100).toString().padLeft(2, '0');
      return '$d.$m.$y';
    }

    if (fromDateIso.isEmpty && toDateIso.isEmpty) return '';
    if (toDateIso.isEmpty || fromDateIso == toDateIso) return fmt(fromDateIso);
    return '${fmt(fromDateIso)}–${fmt(toDateIso)}';
  }

  /// Erstellt eine Kopie mit gezielt aktualisierten Feldern.
  AwayLocationEntry copyWith({
    String? id,
    String? city,
    String? postalCode,
    String? countryCode,
    StayLocationContext? contextTag,
    bool clearContextTag = false,
    String? contextCustomText,
    String? fromDateIso,
    String? toDateIso,
    List<TrainingFacility>? facilities,
    String? note,
    double? lat,
    double? lng,
  }) {
    return AwayLocationEntry(
      id: id ?? this.id,
      city: city ?? this.city,
      postalCode: postalCode ?? this.postalCode,
      countryCode: countryCode != null
          ? TrainingLocationInfo.normalizeCountryCode(
              countryCode,
              fallback: this.countryCode,
            )
          : this.countryCode,
      contextTag: clearContextTag ? null : (contextTag ?? this.contextTag),
      contextCustomText: contextCustomText ?? this.contextCustomText,
      fromDateIso: fromDateIso ?? this.fromDateIso,
      toDateIso: toDateIso ?? this.toDateIso,
      facilities: facilities ?? this.facilities,
      note: note ?? this.note,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
    );
  }

  /// Serialisiert den Aufenthaltsort für Firestore.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'city': city.trim(),
      if (postalCode.trim().isNotEmpty) 'postalCode': postalCode.trim(),
      'countryCode': TrainingLocationInfo.normalizeCountryCode(countryCode),
      if (contextTag != null) 'contextTag': contextTag!.code,
      if (contextCustomText.trim().isNotEmpty)
        'contextCustomText': contextCustomText.trim(),
      'fromDateIso': fromDateIso,
      'toDateIso': toDateIso,
      if (facilities.isNotEmpty)
        'facilities': facilities.map((f) => f.code).toList(),
      if (note.trim().isNotEmpty) 'note': note.trim(),
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
    };
  }

  /// Deserialisiert einen Aufenthaltsort fehlertolerant und abwärtskompatibel aus Firestore
  /// (Freitext-Alt-Daten ohne `postalCode` / `countryCode` / `contextTag` crashen niemals).
  factory AwayLocationEntry.fromMap(Map<String, dynamic> map) {
    final rawFacilities = map['facilities'] as List<dynamic>? ?? const [];
    final parsedFacilities = <TrainingFacility>[];
    for (final raw in rawFacilities) {
      final f = TrainingFacility.fromCode(raw?.toString());
      if (f != null && !parsedFacilities.contains(f)) {
        parsedFacilities.add(f);
      }
    }
    return AwayLocationEntry(
      id: (map['id'] as String?) ??
          'away_${DateTime.now().millisecondsSinceEpoch}',
      city: (map['city'] as String?) ?? '',
      postalCode: (map['postalCode'] as String?) ?? '',
      countryCode: TrainingLocationInfo.normalizeCountryCode(
        map['countryCode'] as String?,
      ),
      contextTag: StayLocationContext.fromCode(map['contextTag'] as String?),
      contextCustomText: (map['contextCustomText'] as String?) ?? '',
      fromDateIso: (map['fromDateIso'] as String?) ?? '',
      toDateIso: (map['toDateIso'] as String?) ?? '',
      facilities: parsedFacilities,
      note: (map['note'] as String?) ?? '',
      lat: (map['lat'] as num?)?.toDouble(),
      lng: (map['lng'] as num?)?.toDouble(),
    );
  }
}

/// Vollständiger Planungskontext eines Athleten (`users/{uid}.trainingContext`).
///
/// Was: Bündelt Wochentags-Verfügbarkeiten (Mo–So), Trainingsmöglichkeiten,
/// Wohnort/alternativen Standort sowie Zeitpunkt des letzten `.ics`-Imports.
/// Warum: Ermöglicht Trainern eine realistische, lebensnahe Trainingsplanung
/// ohne externe Kalender-Vollzugriffe und strikt datensparsam (DSGVO).
class AthleteTrainingContext {
  /// Verfügbarkeiten je Wochentag (`1 = Mo` .. `7 = So`).
  final Map<int, DayAvailability> weeklyAvailability;

  /// Ausgewählte Trainingsmöglichkeiten (z. B. Rolle, 25m-Becken, Laufbahn).
  final List<TrainingFacility> facilities;

  /// Optionale Zusatzhinweise zu Equipment, Vereinszeiten oder Besonderheiten.
  final String equipmentNotes;

  /// Regulärer Wohnort des Athleten.
  final TrainingLocationInfo homeLocation;

  /// Optionaler einzelner alternativer Aufenthaltsort (abwärtskompatibel für ältere Dokumente).
  final TrainingLocationInfo alternativeLocation;

  /// Abwärtskompatibles Flag für den einzelnen alternativen Ort.
  final bool useAlternativeLocation;

  /// Beliebig viele individuelle zusätzliche Aufenthaltsorte mit eigenem Zeitraum
  /// (z. B. Trainingslager, Dienstreisen, Urlaube) inkl. optional abweichender Ausstattung.
  final List<AwayLocationEntry> awayLocations;

  /// Optionaler ISO-Zeitstempel des letzten lokalen `.ics`-Kalenderimports.
  final String? icsImportedAtIso;

  /// Erstellt einen [AthleteTrainingContext].
  const AthleteTrainingContext({
    required this.weeklyAvailability,
    this.facilities = const [],
    this.equipmentNotes = '',
    this.homeLocation = const TrainingLocationInfo(),
    this.alternativeLocation = const TrainingLocationInfo(),
    this.useAlternativeLocation = false,
    this.awayLocations = const [],
    this.icsImportedAtIso,
  });

  /// Erstellt sinnvolle Standard-Verfügbarkeiten (Mo–Fr 60–90 min, Sa/So 120–180 min).
  factory AthleteTrainingContext.defaults() {
    return const AthleteTrainingContext(
      weeklyAvailability: {
        1: DayAvailability(
          weekday: 1,
          available: true,
          maxMinutes: 60,
          preferredSlot: AvailabilityTimeSlot.evening,
        ),
        2: DayAvailability(
          weekday: 2,
          available: true,
          maxMinutes: 90,
          preferredSlot: AvailabilityTimeSlot.evening,
        ),
        3: DayAvailability(
          weekday: 3,
          available: true,
          maxMinutes: 90,
          preferredSlot: AvailabilityTimeSlot.evening,
        ),
        4: DayAvailability(
          weekday: 4,
          available: true,
          maxMinutes: 90,
          preferredSlot: AvailabilityTimeSlot.evening,
        ),
        5: DayAvailability(
          weekday: 5,
          available: true,
          maxMinutes: 60,
          preferredSlot: AvailabilityTimeSlot.evening,
        ),
        6: DayAvailability(
          weekday: 6,
          available: true,
          maxMinutes: 180,
          preferredSlot: AvailabilityTimeSlot.morning,
        ),
        7: DayAvailability(
          weekday: 7,
          available: true,
          maxMinutes: 150,
          preferredSlot: AvailabilityTimeSlot.morning,
        ),
      },
    );
  }

  /// Liefert die aktuelle aktive Ortsbezeichnung:
  /// - Zuhause: `"Zuhause, <Ort>"` (EN: `"Home, <City>"`)
  /// - Alternativer Ort aktiv: nur der reine Ortsname (z. B. `"Mallorca"`),
  ///   da der Zeitraum separat als Termin im Kalender gekennzeichnet wird.
  String activeLocationLabel({required bool isEn}) {
    if (useAlternativeLocation && alternativeLocation.hasValue) {
      return alternativeLocation.displayLabel(includeDates: false);
    }
    if (homeLocation.hasValue) {
      final home = homeLocation.displayLabel(includeDates: false);
      return isEn ? 'Home, $home' : 'Zuhause, $home';
    }
    return '';
  }

  /// Liefert den am Kalendertag [day] aktiven alternativen Aufenthaltsort (falls vorhanden).
  AwayLocationEntry? activeAwayLocationOnDay(DateTime day) {
    for (final entry in awayLocations) {
      if (entry.containsDay(day)) return entry;
    }
    if (useAlternativeLocation && alternativeLocation.hasValue) {
      final legacyEntry = AwayLocationEntry(
        id: 'legacy_alt',
        city: alternativeLocation.displayLabel(includeDates: false),
        fromDateIso: alternativeLocation.fromDateIso ?? '',
        toDateIso: alternativeLocation.toDateIso ?? '',
        lat: alternativeLocation.lat,
        lng: alternativeLocation.lng,
      );
      if (legacyEntry.fromDateIso.isNotEmpty) {
        if (legacyEntry.containsDay(day)) return legacyEntry;
      } else {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final target = DateTime(day.year, day.month, day.day);
        if (target == today) return legacyEntry;
      }
    }
    return null;
  }

  /// Prüft, ob am gegebenen Kalendertag [day] ein aktiver alternativer Aufenthaltsort
  /// (z. B. Trainingslager/Reise) als Termin im Kalender angezeigt werden soll.
  bool isAlternativeLocationOnDay(DateTime day) =>
      activeAwayLocationOnDay(day) != null;

  /// Liefert die am Tag [day] gültigen Trainingsmöglichkeiten (vor Ort überschrieben oder Heim-Ausstattung).
  List<TrainingFacility> effectiveFacilitiesForDay(DateTime day) {
    final away = activeAwayLocationOnDay(day);
    if (away != null && away.facilities.isNotEmpty) {
      return away.facilities;
    }
    return facilities;
  }

  /// Liefert die exakte Ortsbezeichnung für einen ausgewählten Kalendertag [day]:
  /// - Liegt [day] im Zeitraum eines alternativen Aufenthaltsorts: nur der Ortsname (z. B. `"Mallorca"`).
  /// - Sonst (Zuhause): `"Zuhause, <Ort>"` (EN: `"Home, <City>"`).
  String locationLabelForDay(DateTime day, {required bool isEn}) {
    final away = activeAwayLocationOnDay(day);
    if (away != null && away.city.trim().isNotEmpty) {
      return away.city.trim();
    }
    if (homeLocation.hasValue) {
      final home = homeLocation.displayLabel(includeDates: false);
      return isEn ? 'Home, $home' : 'Zuhause, $home';
    }
    return '';
  }

  /// Summiert die insgesamt verfügbare Wochen-Trainingszeit in Minuten.
  int get totalWeeklyAvailableMinutes {
    var sum = 0;
    for (final day in weeklyAvailability.values) {
      if (day.available) sum += day.maxMinutes;
    }
    return sum;
  }

  /// Liefert die Verfügbarkeit für einen Wochentag (`1..7`).
  DayAvailability availabilityForWeekday(int weekday) {
    return weeklyAvailability[weekday] ?? DayAvailability(weekday: weekday);
  }

  /// Prüft, ob überhaupt Planungskontext gepflegt wurde.
  bool get hasAnyConfiguredData =>
      facilities.isNotEmpty ||
      equipmentNotes.trim().isNotEmpty ||
      homeLocation.hasValue ||
      alternativeLocation.hasValue ||
      awayLocations.isNotEmpty ||
      weeklyAvailability.isNotEmpty;

  /// Erstellt eine Kopie mit gezielt aktualisierten Feldern.
  AthleteTrainingContext copyWith({
    Map<int, DayAvailability>? weeklyAvailability,
    List<TrainingFacility>? facilities,
    String? equipmentNotes,
    TrainingLocationInfo? homeLocation,
    TrainingLocationInfo? alternativeLocation,
    bool? useAlternativeLocation,
    List<AwayLocationEntry>? awayLocations,
    String? icsImportedAtIso,
  }) {
    return AthleteTrainingContext(
      weeklyAvailability: weeklyAvailability ?? this.weeklyAvailability,
      facilities: facilities ?? this.facilities,
      equipmentNotes: equipmentNotes ?? this.equipmentNotes,
      homeLocation: homeLocation ?? this.homeLocation,
      alternativeLocation: alternativeLocation ?? this.alternativeLocation,
      useAlternativeLocation:
          useAlternativeLocation ?? this.useAlternativeLocation,
      awayLocations: awayLocations ?? this.awayLocations,
      icsImportedAtIso: icsImportedAtIso ?? this.icsImportedAtIso,
    );
  }

  /// Serialisiert den Planungskontext für Firestore (`users/{uid}.trainingContext`).
  Map<String, dynamic> toMap() {
    final availMap = <String, dynamic>{};
    for (int d = 1; d <= 7; d++) {
      final entry = availabilityForWeekday(d);
      availMap['$d'] = entry.toMap();
    }
    return {
      'weeklyAvailability': availMap,
      'facilities': facilities.map((f) => f.code).toList(),
      if (equipmentNotes.trim().isNotEmpty)
        'equipmentNotes': equipmentNotes.trim(),
      'homeLocation': homeLocation.toMap(),
      'alternativeLocation': alternativeLocation.toMap(),
      'useAlternativeLocation': useAlternativeLocation,
      'awayLocations': awayLocations.map((e) => e.toMap()).toList(),
      if (icsImportedAtIso != null) 'icsImportedAtIso': icsImportedAtIso,
    };
  }

  /// Deserialisiert den Planungskontext fehlertolerant aus Firestore.
  factory AthleteTrainingContext.fromMap(Map<String, dynamic>? map) {
    if (map == null || map.isEmpty) {
      return AthleteTrainingContext.defaults();
    }
    final defaults = AthleteTrainingContext.defaults();
    final rawAvail = map['weeklyAvailability'] as Map<String, dynamic>?;
    final parsedAvail = <int, DayAvailability>{
      for (int d = 1; d <= 7; d++) d: defaults.availabilityForWeekday(d),
    };
    if (rawAvail != null) {
      for (final entry in rawAvail.entries) {
        final dayInt = int.tryParse(entry.key);
        if (dayInt != null &&
            dayInt >= 1 &&
            dayInt <= 7 &&
            entry.value is Map<String, dynamic>) {
          parsedAvail[dayInt] = DayAvailability.fromMap(
            entry.value as Map<String, dynamic>,
            dayInt,
          );
        }
      }
    }

    final rawFacilities = map['facilities'] as List<dynamic>? ?? const [];
    final parsedFacilities = <TrainingFacility>[];
    for (final raw in rawFacilities) {
      final f = TrainingFacility.fromCode(raw?.toString());
      if (f != null && !parsedFacilities.contains(f)) {
        parsedFacilities.add(f);
      }
    }

    final parsedAlt = TrainingLocationInfo.fromMap(
      map['alternativeLocation'] as Map<String, dynamic>?,
    );
    final useAlt = map['useAlternativeLocation'] as bool? ?? false;

    final rawAway = map['awayLocations'] as List<dynamic>? ?? const [];
    final parsedAway = <AwayLocationEntry>[];
    for (final item in rawAway) {
      if (item is Map<String, dynamic>) {
        final e = AwayLocationEntry.fromMap(item);
        if (e.city.trim().isNotEmpty) parsedAway.add(e);
      }
    }
    // Abwärtskompatible Übernahme eines einzelnen Alt-Orts, falls noch keine Liste existiert
    if (parsedAway.isEmpty && useAlt && parsedAlt.hasValue) {
      parsedAway.add(
        AwayLocationEntry(
          id: 'migrated_alt',
          city: parsedAlt.displayLabel(includeDates: false),
          fromDateIso: parsedAlt.fromDateIso ?? '',
          toDateIso: parsedAlt.toDateIso ?? '',
          lat: parsedAlt.lat,
          lng: parsedAlt.lng,
        ),
      );
    }

    return AthleteTrainingContext(
      weeklyAvailability: parsedAvail,
      facilities: parsedFacilities,
      equipmentNotes: (map['equipmentNotes'] as String?) ?? '',
      homeLocation: TrainingLocationInfo.fromMap(
        map['homeLocation'] as Map<String, dynamic>?,
      ),
      alternativeLocation: parsedAlt,
      useAlternativeLocation: useAlt,
      awayLocations: parsedAway,
      icsImportedAtIso: map['icsImportedAtIso'] as String?,
    );
  }
}
