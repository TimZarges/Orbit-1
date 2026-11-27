/// Datei-Header: `lib/features/activities/screens/activity_detail_loader.dart`
/// Zweck: Lädt eine Aktivität anhand ihrer Firestore-ID für Deep-Links (`/activities/:id`)
/// und öffnet die passende Detailansicht gemäß aktivem Theme (`COLOR_SYSTEM_V1.md`).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/activities/screens/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../../core/config/release_config.dart';
import '../../../core/design/app_colors.dart';
import '../models/activity.dart';
import 'activity_detail_screen.dart';
import 'v2_activity_detail_cockpit_screen.dart';

/// Lädt eine Aktivität anhand ihrer ID für Deep-Links (z. B. aus Push-Benachrichtigungen `/activities/:id`).
class ActivityDetailLoader extends StatelessWidget {
  /// Die eindeutige Firestore-Dokument-ID der gesuchten Aktivität.
  final String activityId;

  /// Erstellt den [ActivityDetailLoader] für die angegebene [activityId].
  const ActivityDetailLoader({super.key, required this.activityId});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (activityId.isEmpty) {
      return Scaffold(
        backgroundColor: AppColors.scaffoldBg(isDark: isDark),
        appBar: AppBar(title: const Text('Aktivität')),
        body: const Center(child: Text('Ungültige Aktivitäts-ID')),
      );
    }

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('activities')
          .doc(activityId)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            backgroundColor: AppColors.scaffoldBg(isDark: isDark),
            body: Center(
              child: CircularProgressIndicator(
                color: AppColors.primaryAccent(isDark: isDark),
              ),
            ),
          );
        }

        if (snapshot.hasError || !snapshot.hasData || !snapshot.data!.exists) {
          return Scaffold(
            backgroundColor: AppColors.scaffoldBg(isDark: isDark),
            appBar: AppBar(title: const Text('Aktivität')),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 48,
                    color: AppColors.secondaryText(isDark: isDark),
                  ),
                  const SizedBox(height: 12),
                  const Text('Aktivität nicht gefunden oder gelöscht.'),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Zurück'),
                  ),
                ],
              ),
            ),
          );
        }

        final activity = Activity.fromDocument(snapshot.data!);
        if (ReleaseConfig.isV2Enabled) {
          return V2ActivityDetailCockpitScreen(activity: activity);
        }
        return ActivityDetailScreen(activity: activity);
      },
    );
  }
}
