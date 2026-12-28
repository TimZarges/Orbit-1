/// Datei-Header: `lib/core/widgets/responsive_content_frame.dart`
/// Zweck: Responsiver Inhaltsrahmen für Web, Desktop, Tablet und Mobilgeräte.
/// Begrenzt Profile, Formulare, Diagnostik und Detailansichten auf großen
/// Desktop-Monitoren auf `1280 px` (zentriert), während Studio-Ansichten
/// (Kalender-Board und Workout-Builder) explizit `double.infinity` (Full-Width)
/// verwenden.
/// Architektur-Einordnung: Core-UI-Baustein (`lib/core/widgets/`), nutzt
/// `const`-Konstruktoren und verursacht keinen Rebuild-Overhead (`AGENTS.md` Regel 10).
library;

import 'package:flutter/material.dart';

/// Responsiver Inhaltsrahmen für Web, Tablet, Desktop und Mobile.
///
/// Was: Zentriert Inhalte auf Desktop-Monitoren (`>= 900 px`) standardmäßig auf
/// maximal `1280 px` ([contentMaxWidth]). Vollbreiten-Studios (Kalender-Board,
/// Workout-Builder) übergeben explizit `maxWidth: double.infinity`.
/// Warum: Verhindert überbreite Formulare und zerfaserte Lesezeilen auf
/// 1440px-/4K-Monitoren, ohne den Arbeitsbereich von Kalender und Builder einzuschränken.
class ResponsiveContentFrame extends StatelessWidget {
  /// Schwellenwert für das Umschalten auf das Web-/Desktop-Layout.
  static const double desktopBreakpoint = 900.0;

  /// Schwellenwert für eine ausgeklappte (`extended`) Seitenleiste.
  static const double extendedRailBreakpoint = 1160.0;

  /// Verbindliche Standard-Maximalbreite für Profile, Formulare, Diagnostik & Details.
  static const double contentMaxWidth = 1280.0;

  /// Das einzubettende Child-Widget.
  final Widget child;

  /// Maximale Breite in logischen Pixeln (Standard: `1280.0`, Studio: `double.infinity`).
  final double maxWidth;

  /// Erstellt einen [ResponsiveContentFrame].
  const ResponsiveContentFrame({
    super.key,
    required this.child,
    this.maxWidth = contentMaxWidth,
  });

  @override
  Widget build(BuildContext context) {
    if (!maxWidth.isFinite) {
      return SizedBox(width: double.infinity, child: child);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < desktopBreakpoint) {
          return child;
        }
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        );
      },
    );
  }
}
