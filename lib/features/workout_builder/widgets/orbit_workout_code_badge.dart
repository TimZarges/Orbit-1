/// Datei-Header: `lib/features/workout_builder/widgets/orbit_workout_code_badge.dart`
/// Zweck: Kontrastreiches, auf den ersten Blick lesbares Option-A+-Code-Badge
/// für offizielle ORBIT-Vorlagen-Kürzel (`R01`–`R41`, `L01`–`L32`) in der
/// Workout-Datenbank, Kalender-Seitenleiste, Kalender-Tageskarten und im
/// Detail-Header geplanter Einheiten.
/// Architektur-Einordnung: Wiederverwendbare UI-Komponente (`lib/features/workout_builder/widgets/`).
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';

/// Kontrastreiches Code-Badge für Trainingskürzel (`R01`, `L11`, …) gemäß `COLOR_SYSTEM_V1`.
///
/// Was: Rendert das normalisierte Kürzel exakt 1× fett (`11.5 pt`) in einem
/// soliden Marken-Badge (Light Mode: Logo-Navy `#001F47` mit weißer Schrift;
/// Dark Mode: Logo-Volt `#CDFB17` mit tiefdunkler Navy-Schrift).
/// Warum: Garantiert WCAG-Kontrast > 12:1 und sofortige Erkennbarkeit auf den
/// ersten Blick in Datenbank und Kalender, ohne den Titel daneben zu belasten.
class OrbitWorkoutCodeBadge extends StatelessWidget {
  /// Bereits normalisiertes Kürzel (z. B. `'R01'`, `'L11'`).
  final String code;

  /// Optional kompaktere Innenabstände für schmale Kalender-Spalten.
  final bool compact;

  /// Erstellt ein [OrbitWorkoutCodeBadge].
  const OrbitWorkoutCodeBadge({
    super.key,
    required this.code,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Option-A+-Farbgesetz: Light = Navy + Weiß (kein Volt auf Hell), Dark = Volt + Navy
    final bgColor = isDark ? AppColors.volt : AppColors.navy;
    final fgColor = isDark ? AppColors.navy : AppColors.white;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        code,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
          color: fgColor,
          height: 1.15,
        ),
      ),
    );
  }
}
