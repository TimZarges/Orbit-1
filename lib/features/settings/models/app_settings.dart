/// Datei-Header: `lib/features/settings/models/app_settings.dart`
/// Zweck: Datenmodell für benutzerspezifische App-Einstellungen (Sprache DE/EN,
/// Wohnland für `dd.mm.yy` & 24h-Format, Maßsystem, Theme-Modus Hell/Dunkel/System,
/// Erfahrungsstufe sowie DSGVO-Karten-Zustimmung und bevorzugter GPX-Kartenstil).
/// Architektur-Einordnung: Modellschicht des Settings-Features (`lib/features/settings/models/`).
library;

import 'package:flutter/material.dart';
import '../../../core/metrics/term_resolver.dart';
import '../../coach_link/models/coach_global_mode.dart';

/// Das Maßsystem für Einheiten (Metrisch vs. Imperial).
enum MeasurementSystem {
  /// Metrisches Einheitensystem (km, m, kg, km/h, min/km).
  metric,

  /// Imperiales Einheitensystem (miles, ft, lbs, mph, min/mi).
  imperial,
}

/// Wählbarer Kartenstil für die interaktive GPX-Streckenkarte (`V2GpxTrackCard`).
enum MapTileStyle {
  /// Helle Topografie-Karte mit Landschafts- & Höhenlinien (Standard nach Opt-in).
  topography('TOPOGRAPHY', 'Topografie', 'Topography'),

  /// Helle Standard-Straßen- und Landschaftskarte (OpenStreetMap).
  lightMap('LIGHT_MAP', 'Karte (Hell)', 'Map (Light)'),

  /// DSGVO-sparsame Minimal-Ansicht ohne externe Kachel-Anfragen (Offline).
  minimalOffline('MINIMAL_OFFLINE', 'Minimal (Offline)', 'Minimal (Offline)');

  /// Stabiler Serialisierungscode für Firestore & lokales Setting.
  final String code;

  /// Deutsche Bezeichnung für den kompakten Stil-Umschalter.
  final String labelDe;

  /// Englische Bezeichnung für den kompakten Stil-Umschalter.
  final String labelEn;

  const MapTileStyle(this.code, this.labelDe, this.labelEn);

  /// Liefert die lokalisierte Beschriftung des Kartenstils.
  String label({required bool isEn}) => isEn ? labelEn : labelDe;

  /// Parst einen gespeicherten Code fehlertolerant auf einen [MapTileStyle].
  static MapTileStyle fromCode(String? raw) {
    final upper = (raw ?? '').trim().toUpperCase();
    for (final style in values) {
      if (style.code == upper || style.name.toUpperCase() == upper) {
        return style;
      }
    }
    return MapTileStyle.topography;
  }
}

/// Datenmodell für benutzerspezifische App-Einstellungen.
class AppSettings {
  /// ISO-Sprachcode (Standard: `'de'`, unterstützt `'de'` und `'en'`).
  final String languageCode;

  /// ISO-Ländercode des Wohnlands (Standard: `'DE'`), steuert das Datumsformat
  /// `dd.mm.yy` und das 24h-Uhrzeitformat über `CountryDateTimeFormatter`.
  final String countryCode;

  /// Gewähltes Maßsystem [MeasurementSystem.metric] oder [MeasurementSystem.imperial].
  final MeasurementSystem measurementSystem;

  /// Aktueller Theme-Modus (System, Hell oder Dunkel).
  final ThemeMode themeMode;

  /// Gewählte Erfahrungsstufe zur Steuerung der sichtbaren Datendichte (Athleten).
  final ExperienceLevel experienceLevel;

  /// Gewählter Ansichtsmodus für Trainer (`simpleDownload` vs. `fullAnalysis`).
  final CoachGlobalMode coachMode;

  /// DSGVO-Opt-in für externe Kartenkacheln (Standard `false`: keine externen Tile-Requests).
  final bool mapTilesConsentGranted;

  /// Bevorzugter GPX-Kartenstil nach erteilter Zustimmung (Standard: helle Topografie-Karte).
  final MapTileStyle preferredMapStyle;

  /// Erstellt eine neue Instanz von [AppSettings].
  const AppSettings({
    this.languageCode = 'de',
    this.countryCode = 'DE',
    this.measurementSystem = MeasurementSystem.metric,
    this.themeMode = ThemeMode.system,
    this.experienceLevel = ExperienceLevel.advanced,
    this.coachMode = CoachGlobalMode.fullAnalysis,
    this.mapTilesConsentGranted = false,
    this.preferredMapStyle = MapTileStyle.topography,
  });

  /// Erstellt eine kopierte Instanz von [AppSettings] mit aktualisierten Feldern.
  ///
  /// [languageCode]: Neuer Sprachcode (`'de'` oder `'en'`).
  /// [countryCode]: Neuer ISO-Ländercode des Wohnlands (z. B. `'DE'`, `'AT'`, `'CH'`).
  /// [measurementSystem]: Neues Einheitensystem.
  /// [themeMode]: Neuer Darstellungsmodus (`ThemeMode.system`, `light`, `dark`).
  /// [experienceLevel]: Neue Erfahrungsstufe.
  /// [coachMode]: Neuer Trainer-Ansichtsmodus (`simpleDownload` vs. `fullAnalysis`).
  /// [mapTilesConsentGranted]: DSGVO-Zustimmung für externe Kartenkacheln.
  /// [preferredMapStyle]: Gewählter GPX-Kartenstil.
  /// Rückgabewert: Aktualisierte [AppSettings]-Instanz.
  AppSettings copyWith({
    String? languageCode,
    String? countryCode,
    MeasurementSystem? measurementSystem,
    ThemeMode? themeMode,
    ExperienceLevel? experienceLevel,
    CoachGlobalMode? coachMode,
    bool? mapTilesConsentGranted,
    MapTileStyle? preferredMapStyle,
  }) {
    // Erzeugt unveränderliches Einstellungs-Objekt
    return AppSettings(
      languageCode: languageCode ?? this.languageCode,
      countryCode: countryCode ?? this.countryCode,
      measurementSystem: measurementSystem ?? this.measurementSystem,
      themeMode: themeMode ?? this.themeMode,
      experienceLevel: experienceLevel ?? this.experienceLevel,
      coachMode: coachMode ?? this.coachMode,
      mapTilesConsentGranted:
          mapTilesConsentGranted ?? this.mapTilesConsentGranted,
      preferredMapStyle: preferredMapStyle ?? this.preferredMapStyle,
    );
  }
}
