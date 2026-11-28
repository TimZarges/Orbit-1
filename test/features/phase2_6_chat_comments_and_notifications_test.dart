/// Datei-Header: `test/features/phase2_6_chat_comments_and_notifications_test.dart`
/// Zweck: Automatisierte Unit- und Widget-Tests für ORBIT V2.0.0 Phase 2.6
/// (1:1 Chat inkl. eingebetteter Aktivitäten & geplanter Einheiten, Einheits-Kommentare
/// mit „Im Chat teilen“, In-App-Mitteilungscenter inkl. Ungelesen-Badge &
/// „Alle gelesen“, Design-System-Treue Light/Dark sowie strikte V1-Kapselung).
/// Architektur-Einordnung: Test-Suite (`test/features/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/config/release_config.dart';
import 'package:orbit/core/design/app_colors.dart';
import 'package:orbit/features/activities/providers/activities_provider.dart';
import 'package:orbit/features/auth/providers/user_provider.dart';
import 'package:orbit/features/calendar/providers/calendar_provider.dart';
import 'package:orbit/features/calendar/screens/calendar_screen.dart';
import 'package:orbit/features/chat/models/chat_message.dart';
import 'package:orbit/features/chat/models/training_comment.dart';
import 'package:orbit/features/chat/screens/chat_screen.dart';
import 'package:orbit/features/chat/widgets/v2_training_comments_section.dart';
import 'package:orbit/features/coach_link/providers/athlete_context_provider.dart';
import 'package:orbit/features/dashboard/screens/dashboard_screen.dart';
import 'package:orbit/features/home/models/home_dashboard_data.dart';
import 'package:orbit/features/home/providers/home_dashboard_provider.dart';
import 'package:orbit/features/notifications/models/app_notification.dart';
import 'package:orbit/features/notifications/providers/notifications_provider.dart';
import 'package:orbit/features/notifications/widgets/notification_bell_icon_button.dart';
import 'package:orbit/features/notifications/widgets/notification_center_sheet.dart';
import 'package:orbit/features/settings/models/app_settings.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';

/// Deterministischer Settings-Controller für DE/EN Widget-Tests.
class _FixedSettingsController extends SettingsController {
  final AppSettings _fixed;

  _FixedSettingsController(this._fixed);

  @override
  AppSettings build() => _fixed;
}

/// Aufzeichnender NotificationsController für Widget-Tests.
class _RecordingNotificationsController extends NotificationsController {
  final List<String> readIds = [];
  int markAllCount = 0;

  @override
  Future<void> markAsRead(String notificationId) async {
    readIds.add(notificationId);
  }

  @override
  Future<void> markAllAsRead() async {
    markAllCount++;
  }
}

void main() {
  group('Phase 2.6 — Modelle: ChatMessage, TrainingComment, AppNotification',
      () {
    test(
        'ChatMessage serialisiert Aktivitäts- & geplante Einheits-Snapshots inkl. dd.mm.yy',
        () {
      const actSnap = ActivityShareSnapshot(
        activityId: 'act_1',
        title: 'Schwellen-Intervalle Rad',
        sport: 'BIKE',
        date: '2026-11-26',
        durationSec: 3600,
        distanceM: 34200,
        avgPowerW: 256,
        avgHr: 158,
      );
      expect(actSnap.formattedDateDdMmYy, '26.11.26');
      expect(actSnap.primaryMetric, '256 W');

      final msg = ChatMessage(
        id: 'm1',
        chatId: 'ath_coach',
        senderId: 'ath',
        type: MessageType.activityShare,
        text: 'Wie fandest du Block 3?',
        activityShare: actSnap,
        createdAt: DateTime(2026, 11, 27, 9, 15),
      );
      final map = msg.toMap();
      expect(map['attachedActivityId'], 'act_1');
      expect(map['type'], 'ACTIVITY_SHARE');
      expect(map['text'], 'Wie fandest du Block 3?');

      final roundtrip = ChatMessage.fromMap('m1', 'ath_coach', map);
      expect(roundtrip.attachedActivityId, 'act_1');
      expect(roundtrip.activityShare?.title, 'Schwellen-Intervalle Rad');
      expect(roundtrip.hasAttachedTraining, isTrue);

      const workoutSnap = PlannedWorkoutShareSnapshot(
        plannedWorkoutId: 'pw_1',
        title: '4×4 min Schwelle',
        sport: 'BIKE',
        date: '2026-11-28',
        plannedDurationSec: 3600,
        plannedLoad: 78,
      );
      expect(workoutSnap.formattedDateDdMmYy, '28.11.26');
      expect(workoutSnap.primaryMetric, '78 Load');

      final wMsg = ChatMessage(
        id: 'm2',
        chatId: 'ath_coach',
        senderId: 'coach',
        type: MessageType.workoutShare,
        text: 'Bitte ab Minute 20 verpflegen.',
        plannedWorkoutShare: workoutSnap,
        createdAt: DateTime(2026, 11, 27, 10, 0),
      );
      final wRoundtrip = ChatMessage.fromMap('m2', 'ath_coach', wMsg.toMap());
      expect(wRoundtrip.type, MessageType.workoutShare);
      expect(wRoundtrip.attachedPlannedWorkoutId, 'pw_1');
      expect(wRoundtrip.plannedWorkoutShare?.title, '4×4 min Schwelle');
    });

    test(
        'TrainingComment & AppNotification serialisieren zweisprachig & synchron',
        () {
      final comment = TrainingComment(
        id: 'c1',
        authorId: 'coach_1',
        authorName: 'Coach Test',
        authorRole: 'TRAINER',
        text: 'Sauberes Pacing!',
        sharedToChat: true,
        chatId: 'ath_1_coach_1',
        createdAt: DateTime(2026, 11, 27, 14, 30),
      );
      final parsedComment = TrainingComment.fromMap('c1', comment.toMap());
      expect(parsedComment.sharedToChat, isTrue);
      expect(parsedComment.authorRole, 'TRAINER');
      expect(parsedComment.chatId, 'ath_1_coach_1');

      final notif = AppNotification(
        id: 'n1',
        title: 'Neue Nachricht',
        titleEn: 'New message',
        body: 'Hallo Athlet',
        bodyEn: 'Hello athlete',
        type: NotificationType.chatMessage,
        route: '/chat/ath_1_coach_1',
        targetId: 'ath_1_coach_1',
        targetType: 'CHAT',
        read: false,
        createdAt: DateTime(2026, 11, 27, 14, 35),
      );
      final nMap = notif.toMap();
      expect(nMap['type'], 'CHAT_MESSAGE');
      expect(nMap['read'], isFalse);
      expect(nMap['isRead'], isFalse);

      final parsedNotif = AppNotification.fromMap('n1', nMap);
      expect(parsedNotif.localizedTitle(isEn: false), 'Neue Nachricht');
      expect(parsedNotif.localizedTitle(isEn: true), 'New message');
      expect(parsedNotif.isRead, isFalse);
    });
  });

  group('Phase 2.6 — 1:1 ChatScreen inkl. eingebetteter Einheits-Karten', () {
    final sampleMessages = [
      ChatMessage(
        id: 'msg_workout',
        chatId: 'ath_1_coach_1',
        senderId: 'coach_1',
        type: MessageType.workoutShare,
        text: 'Morgen locker einrollen!',
        plannedWorkoutShare: const PlannedWorkoutShareSnapshot(
          plannedWorkoutId: 'pw_today',
          title: '4×4 min Schwelle (Z4)',
          sport: 'BIKE',
          date: '2026-11-28',
          plannedDurationSec: 3600,
          plannedLoad: 78,
        ),
        createdAt: DateTime(2026, 11, 27, 15, 10),
      ),
      ChatMessage(
        id: 'msg_act',
        chatId: 'ath_1_coach_1',
        senderId: 'ath_1',
        type: MessageType.activityShare,
        text: 'Puls war super stabil.',
        activityShare: const ActivityShareSnapshot(
          activityId: 'act_bike_01',
          title: 'Schwellen-Intervalle Rad',
          sport: 'BIKE',
          date: '2026-11-26',
          durationSec: 3600,
          distanceM: 34200,
          avgPowerW: 256,
          avgHr: 158,
        ),
        createdAt: DateTime(2026, 11, 27, 14, 5),
      ),
    ];

    testWidgets(
        'zeigt Text + eingebettete Aktivitäts- & Workout-Karte und löst Deep-Link-Callbacks aus',
        (tester) async {
      String? tappedActivityId;
      String? tappedWorkoutId;
      String? sentText;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsControllerProvider.overrideWith(
              () => _FixedSettingsController(
                const AppSettings(languageCode: 'de'),
              ),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData.light(),
            home: ChatScreen(
              chatId: 'ath_1_coach_1',
              athleteId: 'ath_1',
              otherUserName: 'Coach Test',
              currentUidOverride: 'ath_1',
              isRevokedOverride: false,
              messagesOverride: sampleMessages,
              onSendTextOverride: (t) => sentText = t,
              onActivityTapOverride: (id) => tappedActivityId = id,
              onPlannedWorkoutTapOverride: (id) => tappedWorkoutId = id,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Coach Test'), findsOneWidget);
      expect(find.text('Schwellen-Intervalle Rad'), findsOneWidget);
      expect(find.text('Puls war super stabil.'), findsOneWidget);
      expect(find.text('4×4 min Schwelle (Z4)'), findsOneWidget);
      expect(find.text('Morgen locker einrollen!'), findsOneWidget);
      expect(find.textContaining('27.11.26 • 14:05'), findsOneWidget);

      // Tipp auf eingebettete Aktivitäts-Karte -> Detailansicht
      await tester.tap(find.byKey(const Key('chat_activity_card_act_bike_01')));
      await tester.pumpAndSettle();
      expect(tappedActivityId, 'act_bike_01');

      // Tipp auf eingebettete geplante Einheit -> WorkoutDetailSheet
      await tester.tap(find.byKey(const Key('chat_workout_card_pw_today')));
      await tester.pumpAndSettle();
      expect(tappedWorkoutId, 'pw_today');

      // Neue Textnachricht senden
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Alles klar, bis morgen!',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat_send_button')));
      await tester.pumpAndSettle();
      expect(sentText, 'Alles klar, bis morgen!');
    });

    testWidgets('zeigt bei REVOKED-Status das Archiv-Banner statt Eingabefeld',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsControllerProvider.overrideWith(
              () => _FixedSettingsController(
                const AppSettings(languageCode: 'de'),
              ),
            ),
          ],
          child: MaterialApp(
            home: ChatScreen(
              chatId: 'ath_1_coach_1',
              otherUserName: 'Ex-Coach',
              currentUidOverride: 'ath_1',
              isRevokedOverride: true,
              messagesOverride: sampleMessages,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chat_revoked_banner')), findsOneWidget);
      expect(find.byKey(const Key('chat_input_field')), findsNothing);
    });
  });

  group('Phase 2.6 — V2TrainingCommentsSection („Im Chat teilen“)', () {
    testWidgets(
        'zeigt Kommentare an und übermittelt neuen Kommentar mit shareToChat=true',
        (tester) async {
      String? submittedText;
      bool? submittedShare;

      final existingComments = [
        TrainingComment(
          id: 'c1',
          authorId: 'coach_1',
          authorName: 'Coach Test',
          authorRole: 'TRAINER',
          text: 'Sehr konstante Wattwerte im letzten Block!',
          sharedToChat: true,
          createdAt: DateTime(2026, 11, 27, 11, 20),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: V2TrainingCommentsSection(
                  parentCollection: 'activities',
                  parentId: 'act_bike_01',
                  athleteId: 'ath_1',
                  languageCode: 'de',
                  commentsOverride: existingComments,
                  onSubmitOverride: (text, {required bool shareToChat}) async {
                    submittedText = text;
                    submittedShare = shareToChat;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kommentare zur Einheit'), findsOneWidget);
      expect(
        find.text('Sehr konstante Wattwerte im letzten Block!'),
        findsOneWidget,
      );
      expect(find.text('Im 1:1-Chat geteilt'), findsOneWidget);
      expect(find.text('27.11.26 • 11:20'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('comment_input_field')),
        'Beine waren am Ende noch frisch!',
      );
      await tester.tap(find.byKey(const Key('comment_share_to_chat_checkbox')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('comment_submit_button')));
      await tester.pumpAndSettle();

      expect(submittedText, 'Beine waren am Ende noch frisch!');
      expect(submittedShare, isTrue);
    });
  });

  group('Phase 2.6 — Mitteilungscenter, Badge & strikte V1-Kapselung', () {
    testWidgets(
        'NotificationBellIconButton nutzt Light=Navy und Dark=Volt; Sheet markiert alle gelesen',
        (tester) async {
      final controller = _RecordingNotificationsController();
      final items = [
        AppNotification(
          id: 'n_chat',
          title: 'Neue Nachricht von Coach',
          body: 'Gutes Training!',
          type: NotificationType.chatMessage,
          route: '/chat/ath_coach',
          read: false,
          createdAt: DateTime(2026, 11, 27, 16, 0),
        ),
        AppNotification(
          id: 'n_pr',
          title: 'Neuer PR erkannt',
          body: '10 km Bestzeit',
          type: NotificationType.prAchieved,
          route: '/activities/act_run_01',
          read: false,
          createdAt: DateTime(2026, 11, 27, 15, 0),
        ),
      ];

      // 1) Light Mode Badge == Logo-Navy (kein Volt auf Hell!)
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('bell_light'),
          overrides: [
            notificationsStreamProvider
                .overrideWith((ref) => Stream.value(items)),
            notificationsControllerProvider.overrideWith((ref) => controller),
          ],
          child: MaterialApp(
            theme: ThemeData.light(),
            home: Scaffold(
              appBar: AppBar(actions: const [NotificationBellIconButton()]),
              body: const NotificationCenterSheet(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final lightBadge = tester.widget<Container>(
        find.byKey(const Key('notification_unread_badge')),
      );
      expect((lightBadge.decoration as BoxDecoration).color, AppColors.navy);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Neue Nachricht von Coach'), findsOneWidget);
      expect(find.text('Neuer PR erkannt'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('mark_all_notifications_read_button')),
      );
      await tester.pumpAndSettle();
      expect(controller.markAllCount, 1);

      // 2) Dark Mode Badge == Logo-Volt (#CDFB17)
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('bell_dark'),
          overrides: [
            notificationsStreamProvider
                .overrideWith((ref) => Stream.value(items)),
            notificationsControllerProvider.overrideWith((ref) => controller),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              appBar: AppBar(actions: const [NotificationBellIconButton()]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final darkBadge = tester.widget<Container>(
        find.byKey(const Key('notification_unread_badge')),
      );
      expect((darkBadge.decoration as BoxDecoration).color, AppColors.volt);
    });

    testWidgets(
        'V1-Kapselung: DashboardScreen blendet Chat- und Mitteilungs-Icons in V1 aus und in V2 ein',
        (tester) async {
      // 1) Striktes V1 (isV2Enabled == false)
      ReleaseConfig.overrideForTesting(v2: false, v3: false);
      addTearDown(ReleaseConfig.resetTestingOverrides);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('dash_v1'),
          overrides: [
            currentAthleteIdProvider.overrideWithValue('ath_1'),
            viewedAthleteIdProvider.overrideWith((ref) => 'ath_1'),
            userDocumentProvider
                .overrideWith((ref) => Stream.value({'role': 'ATHLETE'})),
            homeDashboardProvider('ath_1').overrideWith(
              (ref) => Future.value(
                const HomeDashboardData(todayLocalDate: '2026-11-27'),
              ),
            ),
            athleteCurrentWeekWorkoutsProvider('ath_1')
                .overrideWith((ref) => Stream.value(const [])),
            athleteCurrentMonthWorkoutsProvider('ath_1')
                .overrideWith((ref) => Stream.value(const [])),
            activitiesProvider.overrideWith((ref) => Stream.value(const [])),
            notificationsStreamProvider
                .overrideWith((ref) => Stream.value(const [])),
          ],
          child: const MaterialApp(home: DashboardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('dashboard_chat_icon_button')), findsNothing);
      expect(find.byKey(const Key('notification_bell_button')), findsNothing);

      // 2) V2 aktiviert (isV2Enabled == true)
      ReleaseConfig.overrideForTesting(v2: true, v3: false);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('dash_v2'),
          overrides: [
            currentAthleteIdProvider.overrideWithValue('ath_1'),
            viewedAthleteIdProvider.overrideWith((ref) => 'ath_1'),
            userDocumentProvider
                .overrideWith((ref) => Stream.value({'role': 'ATHLETE'})),
            homeDashboardProvider('ath_1').overrideWith(
              (ref) => Future.value(
                const HomeDashboardData(todayLocalDate: '2026-11-27'),
              ),
            ),
            athleteCurrentWeekWorkoutsProvider('ath_1')
                .overrideWith((ref) => Stream.value(const [])),
            athleteCurrentMonthWorkoutsProvider('ath_1')
                .overrideWith((ref) => Stream.value(const [])),
            activitiesProvider.overrideWith((ref) => Stream.value(const [])),
            notificationsStreamProvider
                .overrideWith((ref) => Stream.value(const [])),
          ],
          child: const MaterialApp(home: DashboardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('dashboard_chat_icon_button')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('notification_bell_button')), findsOneWidget);
    });

    testWidgets(
        'V1-Kapselung: CalendarScreen blendet Chat- & Mitteilungsglocke in V1 aus und in V2 ein',
        (tester) async {
      // 1) V1.0.x -> ausgeblendet
      ReleaseConfig.overrideForTesting(v2: false, v3: false);
      addTearDown(ReleaseConfig.resetTestingOverrides);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('cal_v1'),
          overrides: [
            currentAthleteIdProvider.overrideWithValue('ath_1'),
            viewedAthleteIdProvider.overrideWith((ref) => 'ath_1'),
            activitiesProvider.overrideWith((ref) => Stream.value(const [])),
            athleteCurrentWeekWorkoutsProvider('ath_1')
                .overrideWith((ref) => Stream.value(const [])),
            athleteCurrentMonthWorkoutsProvider('ath_1')
                .overrideWith((ref) => Stream.value(const [])),
            notificationsStreamProvider
                .overrideWith((ref) => Stream.value(const [])),
          ],
          child: const MaterialApp(home: CalendarScreen(athleteId: 'ath_1')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('calendar_chat_icon_button')), findsNothing);
      expect(find.byKey(const Key('notification_bell_button')), findsNothing);

      // 2) V2.0.0 -> eingeblendet
      ReleaseConfig.overrideForTesting(v2: true, v3: false);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('cal_v2'),
          overrides: [
            currentAthleteIdProvider.overrideWithValue('ath_1'),
            viewedAthleteIdProvider.overrideWith((ref) => 'ath_1'),
            activitiesProvider.overrideWith((ref) => Stream.value(const [])),
            athleteCurrentWeekWorkoutsProvider('ath_1')
                .overrideWith((ref) => Stream.value(const [])),
            athleteCurrentMonthWorkoutsProvider('ath_1')
                .overrideWith((ref) => Stream.value(const [])),
            notificationsStreamProvider
                .overrideWith((ref) => Stream.value(const [])),
          ],
          child: const MaterialApp(home: CalendarScreen(athleteId: 'ath_1')),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('calendar_chat_icon_button')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('notification_bell_button')), findsOneWidget);
    });
  });
}
