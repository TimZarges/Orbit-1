/// Datei-Header: `lib/features/profile/screens/profile_screen.dart`
/// Zweck: Zentraler Einstiegspunkt für den Profil-Bildschirm in ORBIT.
/// Schaltet sauber zwischen „Profil Einfach“ (`V1SimpleProfileView` für V1.0.3)
/// und „Profil Fortgeschritten“ (`V2AdvancedProfileView` hinter
/// `ReleaseConfig.isV2Enabled` ab ORBIT V2.0.0 Phase 2.1).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/profile/screens/`),
/// strikt zustandsfrei (`StatelessWidget`) ohne ungenutzte Controller.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/release_config.dart';
import '../widgets/v1_simple_profile_view.dart';
import '../widgets/v2_advanced_profile_view.dart';

/// Zentraler Profil-Bildschirm für Athleten und Coaches.
///
/// Was: Delegiert an [V1SimpleProfileView] im V1.0.3-Betrieb und an
/// [V2AdvancedProfileView] im V2.0.0-Betrieb (`ReleaseConfig.isV2Enabled`).
/// Warum: Hält V1- und V2-Logik vollständig getrennt und abwärtskompatibel.
class ProfileScreen extends StatelessWidget {
  /// Erstellt den [ProfileScreen].
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Prüft, ob bereits ein Riverpod-ProviderScope im Widget-Baum vorhanden ist
    bool hasProviderScope = true;
    try {
      ProviderScope.containerOf(context, listen: false);
    } catch (_) {
      hasProviderScope = false;
    }

    final Widget activeView = ReleaseConfig.isV2Enabled
        ? const V2AdvancedProfileView()
        : const V1SimpleProfileView();

    return hasProviderScope ? activeView : ProviderScope(child: activeView);
  }
}
