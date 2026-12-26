/// Datei-Header: `lib/core/widgets/responsive_content_frame.dart`
/// Zweck: Fluider Inhaltsrahmen für Web, Desktop, Tablet und Mobilgeräte ohne
/// künstliche Mittelspalten-Begrenzung, sodass sich der Inhalt nahtlos an jede
/// Bildschirmbreite anpasst.
/// Architektur-Einordnung: Core-UI-Baustein (`lib/core/widgets/`), nutzt
/// `const`-Konstruktoren und verursacht keinen Rebuild-Overhead (`AGENTS.md` Regel 10).
library;

import 'package:flutter/material.dart';

/// Fluider Inhaltsrahmen für Web, Tablet, Desktop und Mobile.
///
/// Was: Nutzt standardmäßig (`maxWidth = double.infinity`) die gesamte verfügbare
/// Bildschirmbreite ohne künstlich sichtbare Mittelspalten-Ränder. Eine optionale
/// Maximalbreite wird nur angewendet, wenn sie explizit endlich gesetzt wird.
/// Warum: Auf großen Desktop-Monitoren passt sich ORBIT nahtlos an die gesamte
/// Fensterbreite an, statt einen starren schmalen Mittelbereich anzuzeigen.
class ResponsiveContentFrame extends StatelessWidget {
  /// Schwellenwert für das Umschalten auf das Web-/Desktop-Layout.
  static const double desktopBreakpoint = 900.0;

  /// Schwellenwert für eine ausgeklappte (`extended`) Seitenleiste.
  static const double extendedRailBreakpoint = 1160.0;

  /// Das einzubettende Child-Widget.
  final Widget child;

  /// Optionale maximale Breite in logischen Pixeln (Standard: `double.infinity` = volle Breite).
  final double maxWidth;

  /// Erstellt einen [ResponsiveContentFrame].
  const ResponsiveContentFrame({
    super.key,
    required this.child,
    this.maxWidth = double.infinity,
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
