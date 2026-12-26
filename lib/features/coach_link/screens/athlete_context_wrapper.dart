import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/release_config.dart';
import '../../../core/design/app_colors.dart';
import '../../diagnostics/screens/v2_zones_diagnostics_screen.dart';
import '../providers/athlete_context_provider.dart';

/// Wrapper-Widget, das einem Trainer erlaubt, temporär in die Ansicht
/// eines verknüpften Athleten zu schlüpfen (Athleten-Kontext).
///
/// Überschreibt [viewedAthleteIdProvider] via [ProviderScope] und zeigt
/// eine kontraststarke Kopfleiste nach `COLOR_SYSTEM_V1.md` (Light: Weiß auf Navy,
/// Dark: Navy auf Volt) mit Schließen-Button und Athletenname.
class AthleteContextWrapper extends ConsumerWidget {
  /// Die ID des betrachteten Athleten.
  final String athleteId;

  /// Der Anzeigename des betrachteten Athleten.
  final String athleteName;

  /// Das eingebettete Inhalts-Widget (z. B. Dashboard, Kalender oder Analyse).
  final Widget child;

  /// Erstellt einen [AthleteContextWrapper].
  const AthleteContextWrapper({
    super.key,
    required this.athleteId,
    required this.athleteName,
    required this.child,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Maximaler Kontrast nach COLOR_SYSTEM_V1.md: Light = Weiß auf Navy, Dark = Navy auf Volt
    final bannerBg = isDark ? AppColors.volt : AppColors.navy;
    final bannerFg = isDark ? AppColors.navy : AppColors.white;

    // Wenn dieser Wrapper gebaut wird, überschreiben wir den Provider-Wert für den Baum darunter
    return ProviderScope(
      overrides: [
        viewedAthleteIdProvider.overrideWith((ref) => athleteId),
      ],
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: bannerBg,
          foregroundColor: bannerFg,
          iconTheme: IconThemeData(color: bannerFg),
          leading: IconButton(
            icon: Icon(Icons.close, color: bannerFg),
            tooltip: 'Athleten-Ansicht schließen',
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Text(
            'Du siehst: $athleteName',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: bannerFg,
            ),
          ),
          centerTitle: true,
          actions: [
            if (ReleaseConfig.isV2Enabled)
              IconButton(
                key: const Key('athlete_context_open_zones_btn'),
                tooltip: 'Leistungsdiagnostik & Zonen',
                icon: Icon(Icons.speed_rounded, color: bannerFg),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => V2ZonesDiagnosticsScreen(
                        athleteId: athleteId,
                        athleteName: athleteName,
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
        body: child,
      ),
    );
  }
}
