/// Datei-Header: `lib/core/design/app_typography.dart`
/// Zweck: Zentrale typografische Hierarchie der ORBIT-Applikation auf Basis der
/// lokal gebündelten Schriftfamilie `Inter` (kein CDN, DSGVO-konform).
/// Aktiviert `FontFeature.tabularFigures()` für alle KPI-, Tabellen- und
/// Chart-Zahlen, damit laufende Werte und Spalten zitterfrei ausgerichtet bleiben.
/// Architektur-Einordnung: Design-System (`lib/core/design/`).
library;

import 'package:flutter/material.dart';

/// Definiert die typografische Hierarchie für ORBIT.
///
/// Was: Stellt einheitliche [TextStyle]-Tokens für Überschriften, Fließtext,
/// Labels, Tabellenwerte, Chart-Beschriftungen und große KPI-Metriken bereit.
/// Warum: Nutzt die lokal gebündelte Schriftart `Inter` (400–800) für maximale
/// Lesbarkeit hochfrequenter Telemetrie- und Belastungsdaten sowie
/// [FontFeature.tabularFigures] für zitterfreie Ziffernausrichtung.
class AppTypography {
  /// Primäre lokal gebündelte serifenlose Schriftart (`Inter`) für UI, Tabellen und Metriken.
  static const String fontFamilyInter = 'Inter';

  /// Serifenschriftart (`Playfair Display Italic`) für Zitate und emotionale Akzente.
  static const String fontFamilyPlayfair = 'Playfair Display Italic';

  /// Wiederverwendbare OpenType-Tabellenziffern für KPI-, Tabellen- und Chart-Werte.
  static const List<FontFeature> tabularFontFeatures = [
    FontFeature.tabularFigures(),
  ];

  /// Große Display-Schrift (32pt, w800 ExtraBold) für Screen-Titel und Hero-Überschriften.
  static const TextStyle display = TextStyle(
    fontFamily: fontFamilyInter,
    fontSize: 32,
    fontWeight: FontWeight.w800,
    height: 1.2,
  );

  /// Headline-Schrift (24pt, w800 ExtraBold) für Sektionsüberschriften und Modaltitel.
  static const TextStyle headline = TextStyle(
    fontFamily: fontFamilyInter,
    fontSize: 24,
    fontWeight: FontWeight.w800,
    height: 1.2,
  );

  /// Titel-Schrift (18pt, w600 SemiBold) für Kartentitel und Dialogköpfe.
  static const TextStyle title = TextStyle(
    fontFamily: fontFamilyInter,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );

  /// Standard-Fließtext (16pt, w400 Regular) für Beschreibungen und Feed-Einträge.
  static const TextStyle body = TextStyle(
    fontFamily: fontFamilyInter,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.5,
  );

  /// Kleinerer Fließtext (14pt, w400 Regular) für sekundäre Hinweise und Formular-Labels.
  static const TextStyle bodySmall = TextStyle(
    fontFamily: fontFamilyInter,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.5,
  );

  /// Kompakte Beschriftung (12pt, w500 Medium) mit Tabellenziffern für Badges,
  /// Einheiten, Achsen und kompakte Kennzahlen.
  static const TextStyle label = TextStyle(
    fontFamily: fontFamilyInter,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.2,
    fontFeatures: tabularFontFeatures,
  );

  /// Tabellen- und Listen-Kennzahl (14pt, w600 SemiBold) mit Tabellenziffern
  /// für Rundenlisten, Zonen-Tabellen und Vergleichswerte.
  static const TextStyle tableNumber = TextStyle(
    fontFamily: fontFamilyInter,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.25,
    fontFeatures: tabularFontFeatures,
  );

  /// Kompakte Diagramm-Beschriftung (11pt, w700 Bold) mit Tabellenziffern
  /// für Balken-, Achsen- und Zonen-Labels in Charts.
  static const TextStyle chartLabel = TextStyle(
    fontFamily: fontFamilyInter,
    fontSize: 11.5,
    fontWeight: FontWeight.w700,
    height: 1.15,
    fontFeatures: tabularFontFeatures,
  );

  /// Große Ziffernanzeige (32pt, w700 Bold) mit Tabellenziffern für Watt, Pace, Puls und Distanz.
  static const TextStyle metric = TextStyle(
    fontFamily: fontFamilyInter,
    fontSize: 32,
    fontWeight: FontWeight.w700,
    fontFeatures: tabularFontFeatures,
  );

  /// Kursive Serifenschrift (18pt, italic) für Zitate oder Coaching-Motti.
  static const TextStyle quote = TextStyle(
    fontFamily: fontFamilyPlayfair,
    fontSize: 18,
    fontStyle: FontStyle.italic,
  );
}
