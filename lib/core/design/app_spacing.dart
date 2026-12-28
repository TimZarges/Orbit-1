/// Datei-Header: `lib/core/design/app_spacing.dart`
/// Zweck: Zentrales 4er-/8er-Abstandsraster, Breakpoints und die exakt 3
/// verbindlichen Eckenradien der ORBIT-Applikation (`16.0`, `10.0`, `999.0`).
/// Architektur-Einordnung: Design-System (`lib/core/design/`).
library;

/// Definiert das zentrale 4er-/8er-Abstandsraster und Layout-Konstanten für ORBIT.
///
/// Was: Stellt einheitliche Abstände, Breakpoints und exakt 3 Eckenradien
/// ([radiusCard], [radiusControl], [radiusPill]) bereit.
/// Warum: Verhindert visuellen Radien-Wildwuchs und sorgt für ein ruhiges,
/// konsistentes Layout auf Mobile und Desktop.
class AppSpacing {
  /// 4 Pixel Abstand (sehr kompakt, z. B. Badge-Padding oder Icon-Spacing).
  static const double p4 = 4.0;

  /// 8 Pixel Abstand (kompakt, z. B. Chip-Abstände oder vertikales Zeilen-Padding).
  static const double p8 = 8.0;

  /// 12 Pixel Abstand (mittlerer Innenabstand für Eingabefelder und Buttons).
  static const double p12 = 12.0;

  /// 16 Pixel Standard-Abstand (Standard-Margin für Mobile-Pages und Cards).
  static const double p16 = 16.0;

  /// 24 Pixel Abstand (großer Trennabstand zwischen Sektionen).
  static const double p24 = 24.0;

  /// 32 Pixel Abstand (sehr großer Trennabstand für Header und Hero-Elemente).
  static const double p32 = 32.0;

  // ===========================================================================
  // Exakt 3 verbindliche Eckenradien (Token-Diät Phase 05B)
  // ===========================================================================

  /// Radius 1: Inhaltskarten, Dialoge, Sheets und Container (`16.0`).
  static const double radiusCard = 16.0;

  /// Radius 2: Buttons, Eingabefelder, FABs, kompakte Chips und Kacheln (`10.0`).
  static const double radiusControl = 10.0;

  /// Radius 3: Pillen, runde Status-Badges und Fortschrittsbalken (`999.0`).
  static const double radiusPill = 999.0;

  // Spezifische Layout-Abstände & abwärtskompatible Aliase
  /// Standardmäßiger horizontaler Seitenrand auf Smartphones (16.0).
  static const double mobilePageMargin = 16.0;

  /// Eckenradius für Inhaltskarten und Panels (Alias für [radiusCard] = `16.0`).
  static const double cardRadius = radiusCard;

  /// Standardmäßiges Innen-Padding für Inhaltskarten (16.0).
  static const double cardPadding = 16.0;

  /// Eckenradius für primäre und sekundäre Aktions-Buttons (Alias für [radiusControl] = `10.0`).
  static const double buttonRadius = radiusControl;

  // Breakpoints
  /// Responsiver Breakpoint für Mobilgeräte (< 600 Pixel).
  static const double breakpointCompact = 600.0;

  /// Responsiver Breakpoint für Tablets und Desktop-Ansichten (>= 1024 Pixel).
  static const double breakpointMedium = 1024.0;
}
