import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/dashboard/screens/dashboard_screen.dart';
import '../../features/profile/screens/profile_screen.dart';
import '../../features/calendar/screens/calendar_screen.dart';
import '../../features/profile/screens/thresholds_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../../features/integrations/models/garmin_status.dart';
import '../../features/integrations/screens/garmin_connection_screen.dart';
import '../../features/beta_feedback/screens/admin_feedback_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/onboarding/screens/onboarding_screen.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/providers/user_provider.dart';
import '../../features/workout_builder/screens/workout_builder_screen.dart';
import '../../features/workout_builder/screens/workout_template_library_screen.dart';
import '../../features/analysis/screens/analysis_tab_screen.dart';
import '../../features/diagnostics/screens/diagnostics_screen.dart';
import '../../features/chat/screens/chat_screen.dart';
import '../../features/chat/screens/chat_list_screen.dart';
import '../../features/health/screens/health_cockpit_screen.dart';
import '../../features/activities/screens/activity_detail_loader.dart';
import '../../features/coach_link/screens/trainer_athletes_tab_screen.dart';
import '../../features/auth/screens/email_verification_waiting_screen.dart';
import '../../features/auth/services/auth_guard_service.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Globaler Root-Navigator-Key für Dialoge, Overlays und den globalen Bug-Käfer.
final rootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'orbitRootNavigator');

/// Zentraler Router-Provider der ORBIT-Applikation auf Basis von GoRouter.
///
/// Verwaltet die Navigation, Deep-Link-Normalisierung (z. B. `orbit://oauth/garmin`),
/// Authentifizierungs-Guards und den automatischen Onboarding-First-Flow für Neunutzer.
final goRouterProvider = Provider<GoRouter>((ref) {
  // Stabiler Refresh-Trigger statt Neu-Erzeugung der GoRouter-Instanz bei jedem
  // Auth-/Firestore-Event (verhindert Flacker-Redirects auf `/login` mitten im Signup).
  final refreshNotifier = ValueNotifier<int>(0);
  void triggerRefresh() {
    refreshNotifier.value = refreshNotifier.value + 1;
  }

  ref.listen<AsyncValue<User?>>(
    authStateChangesProvider,
    (_, __) => triggerRefresh(),
  );
  ref.listen<AsyncValue<Map<String, dynamic>?>>(
    userDocumentProvider,
    (_, __) => triggerRefresh(),
  );
  ref.listen<bool>(
    registrationInProgressProvider,
    (_, __) => triggerRefresh(),
  );
  ref.onDispose(refreshNotifier.dispose);

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/login',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      // 1. Eigene Scheme-Deep-Links (z. B. orbit://oauth/garmin?oauth_token=...&oauth_verifier=...) normalisieren
      if (state.uri.scheme == 'orbit') {
        final host = state.uri.host;
        final path = state.uri.path;
        final cleanPath = host.isNotEmpty ? '/$host$path' : path;
        final query = state.uri.hasQuery ? '?${state.uri.query}' : '';
        return '$cleanPath$query';
      }

      // Während des aktiven Registrierungs-Abschlusses (`createUser` -> `setInitialRole`)
      // keinerlei Zwischen-Redirects auslösen; der Wizard navigiert am Ende genau 1× direkt.
      if (ref.read(registrationInProgressProvider)) {
        return null;
      }

      final authState = ref.read(authStateChangesProvider);
      final userDocState = ref.read(userDocumentProvider);

      // Wenn der AuthState noch lädt, bleiben wir erst mal stehen
      if (authState.isLoading) return null;

      final isAuth = authState.valueOrNull != null;
      final isLoggingIn = state.matchedLocation == '/login';
      final isGarminCallback = state.matchedLocation == '/callback/garmin' ||
          state.matchedLocation == '/oauth/garmin';
      final isRegisterPath = state.matchedLocation == '/register' ||
          (isLoggingIn && state.uri.queryParameters['mode'] == 'register');

      if (!isAuth) {
        // OAuth-2.0-Same-Tab-Callback nicht während Auth-Wiederherstellung auf /login verwerfen
        if (isGarminCallback) return null;
        if (isRegisterPath) return '/onboarding';
        final isOnboarding = state.matchedLocation == '/onboarding';
        return (isLoggingIn || isOnboarding) ? null : '/login';
      }

      final currentUser = authState.valueOrNull;
      final isVerifyEmail = state.matchedLocation == '/verify-email';
      final isOnboardingPath = state.matchedLocation == '/onboarding' ||
          state.matchedLocation == '/register';

      // Harte E-Mail-Schranke nur durchsetzen, wenn nicht im Beta-Modus und
      // nicht mitten im aktiven Registrierungs-/Onboarding-Abschluss (verhindert
      // Race-Condition direkt nach createUserWithEmailAndPassword vor setInitialRole).
      if (currentUser != null &&
          !AuthGuardService.canAccessApp(currentUser) &&
          !isOnboardingPath) {
        return isVerifyEmail ? null : '/verify-email';
      }

      // Wenn eingeloggt und Zugriff erlaubt, prüfe das Onboarding
      if (isAuth && userDocState.valueOrNull != null) {
        final userData = userDocState.valueOrNull!;
        final hasCompletedOnboarding =
            userData['role'] != null && userData['profile'] != null;

        final isOnboarding = state.matchedLocation == '/onboarding';

        if (!hasCompletedOnboarding) {
          return isOnboarding ? null : '/onboarding';
        } else if (isLoggingIn ||
            isOnboarding ||
            (isVerifyEmail && (currentUser?.emailVerified ?? false))) {
          return '/';
        }
      } else if (isAuth &&
          userDocState.valueOrNull == null &&
          !userDocState.isLoading) {
        // Dokument existiert nicht -> Onboarding
        final isOnboarding = state.matchedLocation == '/onboarding';
        return isOnboarding ? null : '/onboarding';
      }

      return null;
    },
    errorBuilder: (context, state) {
      // Fallback für ungematchte Garmin-OAuth-Callbacks (inkl. bereinigter Parameter)
      final uri = state.uri;
      final uriStr = uri.toString();
      if (uri.scheme == 'orbit' ||
          uri.path.contains('garmin') ||
          uriStr.contains('oauth_verifier') ||
          (uri.queryParameters.containsKey('code') &&
              uriStr.contains('garmin'))) {
        final params = parseGarminCallbackUri(uri);
        return GarminConnectionScreen(
          initialCode: params.code,
          initialState: params.state,
          initialVerifier: params.verifier,
          initialToken: params.token,
          initialError: params.error,
        );
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Seite nicht gefunden')),
        body: Center(
          child: Text(state.error?.toString() ?? 'Fehler beim Laden'),
        ),
      );
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/verify-email',
        builder: (context, state) => const EmailVerificationWaitingScreen(),
      ),
      GoRoute(
        path: '/',
        builder: (context, state) => const DashboardScreen(),
        routes: [
          GoRoute(
            path: 'profile',
            builder: (context, state) => const ProfileScreen(),
          ),
          GoRoute(
            path: 'thresholds',
            builder: (context, state) => const ThresholdsScreen(),
          ),
          GoRoute(
            path: 'diagnostics',
            builder: (context, state) {
              final athleteId = state.uri.queryParameters['athleteId'] ??
                  FirebaseAuth.instance.currentUser?.uid ??
                  '';
              return DiagnosticsScreen(athleteId: athleteId);
            },
          ),
          GoRoute(
            path: 'calendar',
            builder: (context, state) => const CalendarScreen(),
          ),
          GoRoute(
            path: 'templates',
            builder: (context, state) => const WorkoutTemplateLibraryScreen(),
          ),
          GoRoute(
            path: 'analysis',
            builder: (context, state) => AnalysisTabScreen(
              athleteId: state.uri.queryParameters['athleteId'],
              athleteName: state.uri.queryParameters['athleteName'],
            ),
          ),
          GoRoute(
            path: 'health',
            builder: (context, state) => HealthCockpitScreen(
              athleteId: state.uri.queryParameters['athleteId'],
              athleteName: state.uri.queryParameters['athleteName'],
            ),
          ),
          GoRoute(
            path: 'activities/:id',
            builder: (context, state) {
              final activityId = state.pathParameters['id'] ?? '';
              return ActivityDetailLoader(activityId: activityId);
            },
          ),
          GoRoute(
            path: 'workout-builder',
            builder: (context, state) => WorkoutBuilderScreen(
              sport: state.uri.queryParameters['sport'] ?? 'BIKE',
              targetLocalDate: state.uri.queryParameters['date'],
            ),
          ),
          GoRoute(
            path: 'chat/:chatId',
            builder: (context, state) {
              final chatId = state.pathParameters['chatId'] ?? '';
              final athleteId = state.uri.queryParameters['athleteId'];
              final name = state.uri.queryParameters['name'] ?? 'Coach';
              return ChatScreen(
                chatId: chatId,
                athleteId: athleteId,
                otherUserName: name,
              );
            },
          ),
          GoRoute(
            path: 'chats',
            builder: (context, state) => const ChatListScreen(),
          ),
          GoRoute(
            path: 'settings',
            builder: (context, state) => const SettingsScreen(),
            routes: [
              GoRoute(
                path: 'garmin',
                builder: (context, state) {
                  final params = parseGarminCallbackUri(state.uri);
                  return GarminConnectionScreen(
                    initialGarminResult: state.uri.queryParameters['garmin'],
                    initialReason: state.uri.queryParameters['reason'],
                    initialCode: params.code,
                    initialState: params.state,
                    initialVerifier: params.verifier,
                    initialToken: params.token,
                    initialError: params.error,
                  );
                },
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/oauth/garmin',
        builder: (context, state) {
          final params = parseGarminCallbackUri(state.uri);
          return GarminConnectionScreen(
            initialCode: params.code,
            initialState: params.state,
            initialVerifier: params.verifier,
            initialToken: params.token,
            initialError: params.error,
          );
        },
      ),
      GoRoute(
        path: '/callback/garmin',
        builder: (context, state) {
          final params = parseGarminCallbackUri(state.uri);
          return GarminConnectionScreen(
            initialCode: params.code,
            initialState: params.state,
            initialVerifier: params.verifier,
            initialToken: params.token,
            initialError: params.error,
          );
        },
      ),
      GoRoute(
        path: '/admin/feedback',
        builder: (context, state) => const AdminFeedbackScreen(),
      ),
      GoRoute(
        path: '/feedback',
        builder: (context, state) => const AdminFeedbackScreen(),
      ),
      GoRoute(
        path: '/my-feedback',
        builder: (context, state) => const AdminFeedbackScreen(),
      ),
      GoRoute(
        path: '/trainer',
        builder: (context, state) => Scaffold(
          appBar: AppBar(title: const Text('Trainer Dashboard')),
          body: const TrainerAthletesTabScreen(),
        ),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
