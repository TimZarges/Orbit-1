/// Datei-Header: `lib/features/profile/models/advanced_profile_data.dart`
/// Zweck: Abwärtskompatibles Datenmodell, Validierung und Formatierung für
/// „Profil Fortgeschritten“ in ORBIT Version 2.0.0 (Phase 2.1).
/// Architektur-Einordnung: Domänen- & Modellschicht (`lib/features/profile/models/`),
/// kapselt sportwissenschaftliche Basiswerte (Ruhepuls, Maximalpuls inkl. Quelle,
/// Schwellenwerte mit Messdatum sowie Persönliche Bestleistungen inkl. Herkunft)
/// vollständig frei von UI-Abhängigkeiten.
library;

/// Herkunft des hinterlegten Maximalpulses.
///
/// Was: Unterscheidet explizit zwischen einem manuell gepflegten Profilwert und
/// einem aus einer realen 10-Sekunden-Messreihe ermittelten Maximalpuls.
/// Warum: Sportwissenschaftliche Daten-Integrität — kein blindes `220 - Alter`
/// als vermeintliche Wahrheit (`AGENTS.md` Abschnitt 8.3).
enum MaxHrSource {
  /// Manuell im Profil gepflegter oder getesteter Wert.
  profile('PROFILE'),

  /// Aus einer realen 10-Sekunden-Pulsreihe einer Aktivität ermittelt.
  measured10s('MEASURED_10S');

  /// Kanonischer Persistenz-Schlüssel für Firestore.
  final String firestoreValue;

  /// Erstellt eine [MaxHrSource]-Ausprägung mit Firestore-Schlüssel.
  const MaxHrSource(this.firestoreValue);

  /// Parst einen Firestore-String fehlertolerant in eine [MaxHrSource].
  ///
  /// [raw]: Rohwert aus Firestore (kann `null` oder unbekannt sein).
  /// Rückgabewert: Passende [MaxHrSource], Standard ist [MaxHrSource.profile].
  static MaxHrSource fromFirestore(String? raw) {
    // Abwärtskompatible Zuordnung unbekannter oder leerer Werte auf Profilwert
    if (raw == null) return MaxHrSource.profile;
    final normalized = raw.trim().toUpperCase();
    if (normalized == 'MEASURED_10S') {
      return MaxHrSource.measured10s;
    }
    return MaxHrSource.profile;
  }
}

/// Eindeutige Quellen-Kennzeichnung für sportwissenschaftliche Kennzahlen und PRs.
///
/// Was: Markiert transparent, ob ein Wert direkt vom Messgerät stammt oder von
/// ORBIT aus Zeitreihen berechnet wurde.
/// Warum: Verhindert Vermischung von Geräte- und ORBIT-Werten im UI (`AGENTS.md` 8.3).
enum MetricDataSource {
  /// Direkt vom Messgerät (z. B. Garmin / FIT-Session) übernommener Wert.
  device('DEVICE'),

  /// Durch ORBIT aus Telemetrie-Zeitreihen berechneter Wert.
  calculated('CALCULATED');

  /// Kanonischer Persistenz-Schlüssel für Firestore.
  final String firestoreValue;

  /// Erstellt eine [MetricDataSource]-Ausprägung mit Firestore-Schlüssel.
  const MetricDataSource(this.firestoreValue);

  /// Parst einen Firestore-String fehlertolerant in eine [MetricDataSource].
  ///
  /// [raw]: Rohwert aus Firestore.
  /// Rückgabewert: [MetricDataSource.device] oder [MetricDataSource.calculated].
  static MetricDataSource fromFirestore(String? raw) {
    // Eindeutige Zuordnung mit sicherem Fallback auf CALCULATED
    if (raw != null && raw.trim().toUpperCase() == 'DEVICE') {
      return MetricDataSource.device;
    }
    return MetricDataSource.calculated;
  }
}

/// Unterstützte Standard-Distanzen für Persönliche Bestleistungen (PRs).
///
/// Was: Definiert die 7 festen Lauf-Bestleistungsdistanzen von 400 m bis Marathon.
/// Warum: Einheitlicher Schlüssel für Firestore-Speicherung und DE/EN-Lokalisierung.
enum PrDistance {
  /// 400 Meter.
  d400m('400m'),

  /// 1 Kilometer.
  d1km('1km'),

  /// 5 Kilometer.
  d5km('5km'),

  /// 10 Kilometer.
  d10km('10km'),

  /// 10 Meilen.
  d10mi('10mi'),

  /// Halbmarathon (21,0975 km).
  halfMarathon('halfMarathon'),

  /// Marathon (42,195 km).
  marathon('marathon');

  /// Kanonischer Schlüssel in der Firestore-Map `personalBests`.
  final String key;

  /// Erstellt eine [PrDistance]-Ausprägung mit Persistenz-Schlüssel.
  const PrDistance(this.key);

  /// Liefert die lokalisierte Bezeichnung der Distanz für DE oder EN.
  ///
  /// [isEn]: `true` für Englisch, `false` für Deutsch.
  /// Rückgabewert: Lesbare Distanzbezeichnung für die UI.
  String label({required bool isEn}) {
    // Lokalisierte Namen für Halbmarathon und Marathon, metrische Kurzformen sonst
    switch (this) {
      case PrDistance.d400m:
        return '400m';
      case PrDistance.d1km:
        return '1km';
      case PrDistance.d5km:
        return '5km';
      case PrDistance.d10km:
        return '10km';
      case PrDistance.d10mi:
        return '10mi';
      case PrDistance.halfMarathon:
        return isEn ? 'Half Marathon' : 'Halbmarathon';
      case PrDistance.marathon:
        return 'Marathon';
    }
  }

  /// Sucht eine [PrDistance] anhand ihres Firestore-Schlüssels.
  ///
  /// [key]: Gespeicherter Map-Schlüssel.
  /// Rückgabewert: Gefundene [PrDistance] oder `null` bei unbekanntem Schlüssel.
  static PrDistance? fromKey(String key) {
    for (final distance in PrDistance.values) {
      if (distance.key == key) return distance;
    }
    return null;
  }
}

/// Einzelner Eintrag einer Persönlichen Bestleistung (PR).
///
/// Was: Speichert Distanz, Bestzeit in Sekunden, optionales Datum und Datenquelle
/// ([MetricDataSource.device] vs. [MetricDataSource.calculated]).
/// Warum: Unveränderliches Wertobjekt für abwärtskompatible Firestore-Persistenz.
class PersonalBestEntry {
  /// Zugehörige Standard-Distanz.
  final PrDistance distance;

  /// Bestzeit in ganzen Sekunden (muss > 0 sein).
  final int timeSec;

  /// Optionales Datum, an dem die Bestleistung erzielt wurde.
  final DateTime? achievedAt;

  /// Eindeutige Quellen-Kennzeichnung (Gerät vs. ORBIT berechnet).
  final MetricDataSource source;

  /// Erstellt einen unveränderlichen [PersonalBestEntry].
  const PersonalBestEntry({
    required this.distance,
    required this.timeSec,
    this.achievedAt,
    this.source = MetricDataSource.device,
  });

  /// Erzeugt eine Kopie mit selektiv geänderten Feldern.
  PersonalBestEntry copyWith({
    int? timeSec,
    DateTime? achievedAt,
    bool clearAchievedAt = false,
    MetricDataSource? source,
  }) {
    return PersonalBestEntry(
      distance: distance,
      timeSec: timeSec ?? this.timeSec,
      achievedAt: clearAchievedAt ? null : (achievedAt ?? this.achievedAt),
      source: source ?? this.source,
    );
  }

  /// Wandelt den Eintrag in eine Firestore-kompatible Map um.
  ///
  /// Rückgabewert: Serialisierte Map für `users/{uid}.personalBests.{key}`.
  Map<String, dynamic> toFirestore() {
    return <String, dynamic>{
      'timeSec': timeSec,
      if (achievedAt != null) 'achievedAt': _formatIsoDate(achievedAt!),
      'source': source.firestoreValue,
    };
  }

  /// Liest einen [PersonalBestEntry] fehlertolerant aus einer Firestore-Map.
  ///
  /// [distance]: Zugehörige Distanz aus dem Map-Schlüssel.
  /// [map]: Rohdaten-Map aus Firestore.
  /// Rückgabewert: Validierter [PersonalBestEntry] oder `null` bei ungültiger Zeit.
  static PersonalBestEntry? fromFirestore(
    PrDistance distance,
    Map<String, dynamic> map,
  ) {
    final rawTime = (map['timeSec'] as num?)?.toInt();
    if (rawTime == null || rawTime <= 0) return null;

    final achievedAtRaw = map['achievedAt'] as String?;
    final achievedAt = achievedAtRaw != null && achievedAtRaw.isNotEmpty
        ? DateTime.tryParse(achievedAtRaw)
        : null;

    return PersonalBestEntry(
      distance: distance,
      timeSec: rawTime,
      achievedAt: achievedAt,
      source: MetricDataSource.fromFirestore(map['source'] as String?),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PersonalBestEntry &&
        other.distance == distance &&
        other.timeSec == timeSec &&
        other.achievedAt == achievedAt &&
        other.source == source;
  }

  @override
  int get hashCode => Object.hash(distance, timeSec, achievedAt, source);
}

/// Sportwissenschaftliches Datenmodell für „Profil Fortgeschritten“ (ORBIT V2.0.0).
///
/// Was: Hält alle optionalen physiologischen Basiswerte (Ruhepuls, Maximalpuls inkl.
/// Quelle), Schwellenwerte (LTHR, Schwellentempo Laufen & Schwimmen, FTP) jeweils mit
/// optionalem Messdatum sowie Persönliche Bestleistungen (PRs).
/// Warum: Vollständig abwärtskompatibel zu bestehenden V1-Nutzerdokumenten in
/// `users/{uid}` und konform zur DSGVO-Datenminimierung (alle Felder optional).
class AdvancedProfileData {
  /// Optionaler Ruhepuls in Schlägen pro Minute (bpm).
  final int? restingHrBpm;

  /// Optionaler Maximalpuls in Schlägen pro Minute (bpm).
  final int? maxHrBpm;

  /// Herkunft des Maximalpulses (Profilwert vs. 10-Sekunden-Messreihe).
  final MaxHrSource maxHrSource;

  /// Optionaler Laktat-Schwellenpuls (LTHR) in bpm.
  final int? lthrBpm;

  /// Optionales Messdatum für den Schwellenpuls (LTHR).
  final DateTime? lthrMeasuredAt;

  /// Optionales Schwellentempo beim Laufen in Sekunden pro Kilometer (s/km).
  final int? runThresholdPaceSecPerKm;

  /// Optionales Messdatum für das Lauf-Schwellentempo.
  final DateTime? runThresholdMeasuredAt;

  /// Optionales Schwellentempo beim Schwimmen (CSS) in Sekunden pro 100 m (s/100m).
  final int? swimThresholdPaceSecPer100m;

  /// Optionales Messdatum für das Schwimm-Schwellentempo.
  final DateTime? swimThresholdMeasuredAt;

  /// Optionale funktionelle Schwellenleistung (FTP) beim Radfahren in Watt.
  final int? ftpWatts;

  /// Optionales Messdatum für die Rad-FTP.
  final DateTime? ftpMeasuredAt;

  /// Optionale Persönliche Bestleistungen (PRs) je Standard-Distanz.
  final Map<PrDistance, PersonalBestEntry> personalBests;

  /// Erstellt ein unveränderliches [AdvancedProfileData]-Objekt.
  const AdvancedProfileData({
    this.restingHrBpm,
    this.maxHrBpm,
    this.maxHrSource = MaxHrSource.profile,
    this.lthrBpm,
    this.lthrMeasuredAt,
    this.runThresholdPaceSecPerKm,
    this.runThresholdMeasuredAt,
    this.swimThresholdPaceSecPer100m,
    this.swimThresholdMeasuredAt,
    this.ftpWatts,
    this.ftpMeasuredAt,
    this.personalBests = const {},
  });

  /// Liest [AdvancedProfileData] abwärtskompatibel aus einem Firestore-Nutzerdokument.
  ///
  /// [userDoc]: Vollständiges Dokument aus `users/{uid}`.
  /// Rückgabewert: Geparstes [AdvancedProfileData] mit sicheren Fallbacks für V1-Felder.
  factory AdvancedProfileData.fromUserDoc(Map<String, dynamic> userDoc) {
    final profile = userDoc['profile'] as Map<String, dynamic>? ?? const {};
    final thresholds =
        userDoc['thresholds'] as Map<String, dynamic>? ?? const {};
    final rawBests =
        userDoc['personalBests'] as Map<String, dynamic>? ?? const {};

    // Abwärtskompatibles Auslesen von Ruhepuls, Maximalpuls und FTP aus V1/V2-Pfaden
    final restingHr = (thresholds['restingHrBpm'] as num?)?.toInt() ??
        (profile['restingHrBpm'] as num?)?.toInt();
    final maxHr = (thresholds['maxHrBpm'] as num?)?.toInt() ??
        (profile['maxHrBpm'] as num?)?.toInt();
    final maxHrSource = MaxHrSource.fromFirestore(
      thresholds['maxHrSource'] as String?,
    );

    final lthrBpm = (thresholds['lthrBpm'] as num?)?.toInt();
    final runPace = (thresholds['runThresholdPaceSecPerKm'] as num?)?.toInt();
    final swimPace =
        (thresholds['swimThresholdPaceSecPer100m'] as num?)?.toInt() ??
            (thresholds['swimCssSecPer100m'] as num?)?.toInt();
    final ftpWatts = (thresholds['ftpWatts'] as num?)?.toInt() ??
        (thresholds['ftpW'] as num?)?.toInt();

    // Persönliche Bestleistungen je bekannter Distanz sicher parsen
    final parsedBests = <PrDistance, PersonalBestEntry>{};
    rawBests.forEach((key, value) {
      final distance = PrDistance.fromKey(key);
      if (distance != null && value is Map) {
        final entry = PersonalBestEntry.fromFirestore(
          distance,
          Map<String, dynamic>.from(value),
        );
        if (entry != null) {
          parsedBests[distance] = entry;
        }
      }
    });

    return AdvancedProfileData(
      restingHrBpm: restingHr,
      maxHrBpm: maxHr,
      maxHrSource: maxHrSource,
      lthrBpm: lthrBpm,
      lthrMeasuredAt: _parseIsoDate(thresholds['lthrMeasuredAt']),
      runThresholdPaceSecPerKm: runPace,
      runThresholdMeasuredAt:
          _parseIsoDate(thresholds['runThresholdMeasuredAt']),
      swimThresholdPaceSecPer100m: swimPace,
      swimThresholdMeasuredAt:
          _parseIsoDate(thresholds['swimThresholdMeasuredAt']),
      ftpWatts: ftpWatts,
      ftpMeasuredAt: _parseIsoDate(thresholds['ftpMeasuredAt']),
      personalBests: parsedBests,
    );
  }

  /// Serialisiert die erweiterten Profildaten abwärtskompatibel für `users/{uid}`.
  ///
  /// Warum: Schreibt `thresholds` und `personalBests` so, dass V1-Clients weiterhin
  /// fehlerfrei lesen können und leere optionale Felder sauber als `null` bereinigt werden.
  /// Rückgabewert: Teil-Payload für `SetOptions(merge: true)` auf `users/{uid}`.
  Map<String, dynamic> toFirestorePayload() {
    final bestsMap = <String, dynamic>{};
    for (final entry in personalBests.entries) {
      bestsMap[entry.key.key] = entry.value.toFirestore();
    }

    return <String, dynamic>{
      'thresholds': <String, dynamic>{
        'restingHrBpm': restingHrBpm,
        'maxHrBpm': maxHrBpm,
        'maxHrSource': maxHrSource.firestoreValue,
        'lthrBpm': lthrBpm,
        'lthrMeasuredAt':
            lthrMeasuredAt != null ? _formatIsoDate(lthrMeasuredAt!) : null,
        'runThresholdPaceSecPerKm': runThresholdPaceSecPerKm,
        'runThresholdMeasuredAt': runThresholdMeasuredAt != null
            ? _formatIsoDate(runThresholdMeasuredAt!)
            : null,
        'swimThresholdPaceSecPer100m': swimThresholdPaceSecPer100m,
        'swimThresholdMeasuredAt': swimThresholdMeasuredAt != null
            ? _formatIsoDate(swimThresholdMeasuredAt!)
            : null,
        'ftpWatts': ftpWatts,
        'ftpMeasuredAt':
            ftpMeasuredAt != null ? _formatIsoDate(ftpMeasuredAt!) : null,
      },
      'personalBests': bestsMap,
    };
  }

  /// Erstellt eine Kopie mit selektiv überschriebenen Werten.
  AdvancedProfileData copyWith({
    int? restingHrBpm,
    bool clearRestingHr = false,
    int? maxHrBpm,
    bool clearMaxHr = false,
    MaxHrSource? maxHrSource,
    int? lthrBpm,
    bool clearLthr = false,
    DateTime? lthrMeasuredAt,
    bool clearLthrDate = false,
    int? runThresholdPaceSecPerKm,
    bool clearRunPace = false,
    DateTime? runThresholdMeasuredAt,
    bool clearRunDate = false,
    int? swimThresholdPaceSecPer100m,
    bool clearSwimPace = false,
    DateTime? swimThresholdMeasuredAt,
    bool clearSwimDate = false,
    int? ftpWatts,
    bool clearFtp = false,
    DateTime? ftpMeasuredAt,
    bool clearFtpDate = false,
    Map<PrDistance, PersonalBestEntry>? personalBests,
  }) {
    return AdvancedProfileData(
      restingHrBpm: clearRestingHr ? null : (restingHrBpm ?? this.restingHrBpm),
      maxHrBpm: clearMaxHr ? null : (maxHrBpm ?? this.maxHrBpm),
      maxHrSource: maxHrSource ?? this.maxHrSource,
      lthrBpm: clearLthr ? null : (lthrBpm ?? this.lthrBpm),
      lthrMeasuredAt:
          clearLthrDate ? null : (lthrMeasuredAt ?? this.lthrMeasuredAt),
      runThresholdPaceSecPerKm: clearRunPace
          ? null
          : (runThresholdPaceSecPerKm ?? this.runThresholdPaceSecPerKm),
      runThresholdMeasuredAt: clearRunDate
          ? null
          : (runThresholdMeasuredAt ?? this.runThresholdMeasuredAt),
      swimThresholdPaceSecPer100m: clearSwimPace
          ? null
          : (swimThresholdPaceSecPer100m ?? this.swimThresholdPaceSecPer100m),
      swimThresholdMeasuredAt: clearSwimDate
          ? null
          : (swimThresholdMeasuredAt ?? this.swimThresholdMeasuredAt),
      ftpWatts: clearFtp ? null : (ftpWatts ?? this.ftpWatts),
      ftpMeasuredAt:
          clearFtpDate ? null : (ftpMeasuredAt ?? this.ftpMeasuredAt),
      personalBests: personalBests ?? this.personalBests,
    );
  }
}

/// Pure Validierungs- und Formatierungs-Hilfsklasse für „Profil Fortgeschritten“.
///
/// Was: Prüft alle optionalen Eingaben auf sportwissenschaftlich plausible Grenzen
/// und konvertiert Pace- (`mm:ss`) sowie Bestzeit-Strings (`hh:mm:ss` / `mm:ss`).
/// Warum: Ermöglicht deterministische Unit-Tests ohne Flutter-Kontext und verhindert
/// unplausible Eingaben (z. B. Ruhepuls >= Maximalpuls).
class AdvancedProfileValidator {
  /// Privater Konstruktor zur Verhinderung direkter Instanziierung.
  const AdvancedProfileValidator._();

  /// Validiert den optionalen Ruhepuls (25 bis 120 bpm).
  ///
  /// [raw]: Rohtext aus dem Eingabefeld (leer = gültig, da optional).
  /// [isEn]: `true` für englische, `false` für deutsche Fehlermeldung.
  /// Rückgabewert: Lokalisierte Fehlermeldung oder `null` bei gültiger Eingabe.
  static String? validateRestingHr(String? raw, {required bool isEn}) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    final val = int.tryParse(trimmed);
    if (val == null || val < 25 || val > 120) {
      return isEn
          ? 'Enter a valid resting HR (25–120 bpm).'
          : 'Bitte gültigen Ruhepuls eingeben (25–120 bpm).';
    }
    return null;
  }

  /// Validiert den optionalen Maximalpuls (100 bis 240 bpm) inkl. Plausibilität
  /// gegenüber dem Ruhepuls.
  ///
  /// [raw]: Rohtext aus dem Maximalpuls-Feld.
  /// [restingHrRaw]: Optionaler Rohtext des Ruhepuls-Feldes zur Kreuzprüfung.
  /// [isEn]: `true` für englische, `false` für deutsche Fehlermeldung.
  /// Rückgabewert: Lokalisierte Fehlermeldung oder `null` bei gültiger Eingabe.
  static String? validateMaxHr(
    String? raw, {
    String? restingHrRaw,
    required bool isEn,
  }) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    final val = int.tryParse(trimmed);
    if (val == null || val < 100 || val > 240) {
      return isEn
          ? 'Enter a valid max HR (100–240 bpm).'
          : 'Bitte gültigen Maximalpuls eingeben (100–240 bpm).';
    }
    final resting = int.tryParse((restingHrRaw ?? '').trim());
    if (resting != null && val <= resting) {
      return isEn
          ? 'Max HR must be higher than resting HR.'
          : 'Maximalpuls muss höher als der Ruhepuls sein.';
    }
    return null;
  }

  /// Validiert den optionalen Schwellenpuls / LTHR (80 bis 220 bpm) inkl.
  /// Kreuzprüfung gegen Maximal- und Ruhepuls.
  ///
  /// [raw]: Rohtext aus dem LTHR-Feld.
  /// [maxHrRaw]: Optionaler Maximalpuls-Text.
  /// [restingHrRaw]: Optionaler Ruhepuls-Text.
  /// [isEn]: `true` für Englisch, `false` für Deutsch.
  /// Rückgabewert: Lokalisierte Fehlermeldung oder `null` bei gültiger Eingabe.
  static String? validateLthr(
    String? raw, {
    String? maxHrRaw,
    String? restingHrRaw,
    required bool isEn,
  }) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    final val = int.tryParse(trimmed);
    if (val == null || val < 80 || val > 220) {
      return isEn
          ? 'Enter a valid LTHR (80–220 bpm).'
          : 'Bitte gültigen Schwellenpuls eingeben (80–220 bpm).';
    }
    final maxHr = int.tryParse((maxHrRaw ?? '').trim());
    if (maxHr != null && val > maxHr) {
      return isEn
          ? 'LTHR cannot exceed max HR.'
          : 'Schwellenpuls darf den Maximalpuls nicht überschreiten.';
    }
    final resting = int.tryParse((restingHrRaw ?? '').trim());
    if (resting != null && val <= resting) {
      return isEn
          ? 'LTHR must be higher than resting HR.'
          : 'Schwellenpuls muss höher als der Ruhepuls sein.';
    }
    return null;
  }

  /// Validiert die optionale Rad-FTP in Watt (50 bis 700 W).
  ///
  /// [raw]: Rohtext aus dem FTP-Feld.
  /// [isEn]: `true` für Englisch, `false` für Deutsch.
  /// Rückgabewert: Lokalisierte Fehlermeldung oder `null` bei gültiger Eingabe.
  static String? validateFtpWatts(String? raw, {required bool isEn}) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    final val = int.tryParse(trimmed);
    if (val == null || val < 50 || val > 700) {
      return isEn
          ? 'Enter a valid FTP (50–700 W).'
          : 'Bitte gültige FTP eingeben (50–700 W).';
    }
    return null;
  }

  /// Validiert ein optionales Lauf-Schwellentempo im Format `mm:ss` (2:00–15:00 min/km).
  ///
  /// [raw]: Rohtext (z. B. `4:15`).
  /// [isEn]: `true` für Englisch, `false` für Deutsch.
  /// Rückgabewert: Lokalisierte Fehlermeldung oder `null` bei gültiger Eingabe.
  static String? validateRunThresholdPace(String? raw, {required bool isEn}) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    final sec = parsePaceToSeconds(trimmed);
    if (sec == null || sec < 120 || sec > 900) {
      return isEn
          ? 'Use mm:ss format (2:00–15:00 min/km).'
          : 'Format mm:ss nutzen (2:00–15:00 min/km).';
    }
    return null;
  }

  /// Validiert ein optionales Schwimm-Schwellentempo im Format `mm:ss` (0:40–5:00 min/100m).
  ///
  /// [raw]: Rohtext (z. B. `1:35`).
  /// [isEn]: `true` für Englisch, `false` für Deutsch.
  /// Rückgabewert: Lokalisierte Fehlermeldung oder `null` bei gültiger Eingabe.
  static String? validateSwimThresholdPace(String? raw, {required bool isEn}) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    final sec = parsePaceToSeconds(trimmed);
    if (sec == null || sec < 40 || sec > 300) {
      return isEn
          ? 'Use mm:ss format (0:40–5:00 min/100m).'
          : 'Format mm:ss nutzen (0:40–5:00 min/100m).';
    }
    return null;
  }

  /// Validiert eine optionale PR-Zeit im Format `mm:ss` oder `hh:mm:ss`.
  ///
  /// [raw]: Rohtext (z. B. `19:45` oder `3:12:30`).
  /// [isEn]: `true` für Englisch, `false` für Deutsch.
  /// Rückgabewert: Lokalisierte Fehlermeldung oder `null` bei gültiger Eingabe.
  static String? validatePrDuration(String? raw, {required bool isEn}) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    final sec = parseDurationToSeconds(trimmed);
    if (sec == null || sec <= 0 || sec > 86400) {
      return isEn
          ? 'Use mm:ss or hh:mm:ss (e.g. 19:45 or 3:15:00).'
          : 'Format mm:ss oder hh:mm:ss nutzen (z. B. 19:45 oder 3:15:00).';
    }
    return null;
  }

  /// Parst einen Pace-String (`m:ss` oder `mm:ss`) in ganze Sekunden.
  ///
  /// [raw]: Eingabetext (z. B. `'4:15'`).
  /// Rückgabewert: Sekundenanzahl oder `null` bei ungültigem Format.
  static int? parsePaceToSeconds(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split(':');
    if (parts.length != 2) return null;
    final mins = int.tryParse(parts[0]);
    final secs = int.tryParse(parts[1]);
    if (mins == null || secs == null || mins < 0 || secs < 0 || secs >= 60) {
      return null;
    }
    return mins * 60 + secs;
  }

  /// Formatiert eine Pace in Sekunden in das kompakte Format `m:ss`.
  ///
  /// [totalSec]: Sekunden pro km bzw. pro 100 m.
  /// Rückgabewert: Formatierter String (z. B. `'4:15'`) oder leer bei `null`/<=0.
  static String formatPace(int? totalSec) {
    if (totalSec == null || totalSec <= 0) return '';
    final mins = totalSec ~/ 60;
    final secs = totalSec % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  /// Parst eine PR-Dauer (`mm:ss` oder `hh:mm:ss`) in ganze Sekunden.
  ///
  /// [raw]: Eingabetext (z. B. `'1:25:30'` oder `'19:42'`).
  /// Rückgabewert: Gesamtsekunden oder `null` bei ungültigem Format.
  static int? parseDurationToSeconds(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split(':');
    if (parts.length == 2) {
      return parsePaceToSeconds(trimmed);
    }
    if (parts.length == 3) {
      final hours = int.tryParse(parts[0]);
      final mins = int.tryParse(parts[1]);
      final secs = int.tryParse(parts[2]);
      if (hours == null ||
          mins == null ||
          secs == null ||
          hours < 0 ||
          mins < 0 ||
          mins >= 60 ||
          secs < 0 ||
          secs >= 60) {
        return null;
      }
      return hours * 3600 + mins * 60 + secs;
    }
    return null;
  }

  /// Formatiert eine PR-Zeit in Sekunden als `mm:ss` oder `h:mm:ss`.
  ///
  /// [totalSec]: Bestzeit in Sekunden.
  /// Rückgabewert: Lesbarer Zeitstring oder leer bei `null`/<=0.
  static String formatDuration(int? totalSec) {
    if (totalSec == null || totalSec <= 0) return '';
    final hours = totalSec ~/ 3600;
    final mins = (totalSec % 3600) ~/ 60;
    final secs = totalSec % 60;
    if (hours > 0) {
      return '$hours:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }
}

/// Formatiert ein [DateTime] als ISO-8601-Datum (`YYYY-MM-DD`) für Firestore.
String _formatIsoDate(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Parst ein optionales ISO-8601-Datum sicher in ein [DateTime].
DateTime? _parseIsoDate(dynamic raw) {
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim());
  }
  return null;
}
