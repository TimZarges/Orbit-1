/// Datei-Header: `test/features/v2_topbar_avatar_and_desktop_logo_test.dart`
/// Zweck: Widget-Tests für V2.0.10:
/// 1. Gemeinsames Top-Bar-Profilbild (`UserAvatarCircle`) in der Kalender-AppBar
///    (inkl. Initialen-Fallback, >= 48x48 dp Tippfläche & Navigation zu `/profile`).
/// 2. Theme-sicheres ORBIT-Logo über der Desktop-`NavigationRail` (`900–1.159 px`
///    kompakt & `>= 1.160 px` erweitert) inkl. Klick-Navigation zurück zu „Heute“.
/// Architektur-Einordnung: Automatisierte Widget-Test-Suite (`test/features/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit/core/config/release_config.dart';
import 'package:orbit/features/activities/providers/activities_provider.dart';
import 'package:orbit/features/auth/providers/auth_provider.dart';
import 'package:orbit/features/auth/providers/user_provider.dart';
import 'package:orbit/features/calendar/providers/calendar_provider.dart';
import 'package:orbit/features/calendar/screens/calendar_screen.dart';
import 'package:orbit/features/coach_link/providers/athlete_context_provider.dart';
import 'package:orbit/features/dashboard/screens/dashboard_screen.dart';
import 'package:orbit/features/home/models/home_dashboard_data.dart';
import 'package:orbit/features/home/providers/home_dashboard_provider.dart';
import 'package:orbit/features/profile/widgets/user_avatar_circle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    ReleaseConfig.overrideForTesting(v2: true, v3: false);
  });

  tearDown(() {
    ReleaseConfig.resetTestingOverrides();
  });

  group('V2.0.10 — Top-Bar-Avatar im Kalender & Desktop-ORBIT-Logo', () {
    testWidgets(
      'Kalender-Top-Bar zeigt UserAvatarCircle mit Initialen-Fallback (>= 48x48) und navigiert zu /profile',
      (tester) async {
        String? pushedRoute;
        final router = GoRouter(
          initialLocation: '/calendar',
          routes: [
            GoRoute(
              path: '/calendar',
              builder: (_, __) => const CalendarScreen(),
            ),
            GoRoute(
              path: '/profile',
              builder: (_, __) {
                pushedRoute = '/profile';
                return const Scaffold(
                  key: Key('mock_profile_route'),
                  body: Text('Profil-Ziel'),
                );
              },
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
              userDocumentProvider.overrideWith(
                (ref) => Stream.value({
                  'uid': 'athlete_1',
                  'role': 'ATHLETE',
                  'firstName': 'Tim',
                  'lastName': 'Zarges',
                }),
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        final avatarBtnFinder = find.byKey(const Key('calendar_avatar_button'));
        expect(avatarBtnFinder, findsOneWidget);
        expect(find.byType(UserAvatarCircle), findsOneWidget);
        expect(find.text('TZ'), findsOneWidget);

        // Mobile-Tippfläche >= 48x48 dp
        final btnSize = tester.getSize(avatarBtnFinder);
        expect(btnSize.width, greaterThanOrEqualTo(48));
        expect(btnSize.height, greaterThanOrEqualTo(48));

        // Klick öffnet /profile
        await tester.tap(avatarBtnFinder);
        await tester.pumpAndSettle();
        expect(pushedRoute, '/profile');
        expect(find.byKey(const Key('mock_profile_route')), findsOneWidget);
      },
    );

    testWidgets(
      'Desktop-NavigationRail (>= 900 px kompakt & >= 1.160 px erweitert) zeigt ORBIT-Logo und Klick navigiert zurück zu Heute',
      (tester) async {
        // 1. Kompakter Desktop-Breakpoint (960x800): kompakte Bildmarke
        tester.view.physicalSize = const Size(960, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
              currentAthleteIdProvider.overrideWithValue('athlete_1'),
              viewedAthleteIdProvider.overrideWith((ref) => 'athlete_1'),
              userDocumentProvider.overrideWith(
                (ref) => Stream.value({
                  'uid': 'athlete_1',
                  'role': 'ATHLETE',
                  'displayName': 'Tim Zarges',
                }),
              ),
              homeDashboardProvider('athlete_1').overrideWith(
                (ref) => Future.value(
                  const HomeDashboardData(todayLocalDate: '2026-12-30'),
                ),
              ),
              athleteCurrentWeekWorkoutsProvider('athlete_1')
                  .overrideWith((ref) => Stream.value(const [])),
              athleteCurrentMonthWorkoutsProvider('athlete_1')
                  .overrideWith((ref) => Stream.value(const [])),
              activitiesProvider.overrideWith((ref) => Stream.value(const [])),
            ],
            child: const MaterialApp(home: DashboardScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('dashboard_rail_brand_badge')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('dashboard_rail_brand_logo_compact')),
          findsOneWidget,
        );

        // 2. Erweiterter Desktop-Breakpoint (1280x800): horizontale Bild- + Wortmarke
        tester.view.physicalSize = const Size(1280, 800);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('dashboard_rail_brand_logo_extended')),
          findsOneWidget,
        );

        // Auf Kalender-Tab (Index 1) wechseln
        final railBefore = tester.widget<NavigationRail>(
          find.byKey(const Key('dashboard_web_navigation_rail')),
        );
        expect(railBefore.selectedIndex, 0);

        railBefore.onDestinationSelected?.call(1);
        await tester.pumpAndSettle();

        final railOnCalendar = tester.widget<NavigationRail>(
          find.byKey(const Key('dashboard_web_navigation_rail')),
        );
        expect(railOnCalendar.selectedIndex, 1);

        // Klick auf das ORBIT-Logo oben links navigiert zuverlässig zurück zu Heute (Index 0)
        await tester.tap(find.byKey(const Key('dashboard_rail_brand_badge')));
        await tester.pumpAndSettle();

        final railAfterLogoTap = tester.widget<NavigationRail>(
          find.byKey(const Key('dashboard_web_navigation_rail')),
        );
        expect(railAfterLogoTap.selectedIndex, 0);
      },
    );
  });
}
