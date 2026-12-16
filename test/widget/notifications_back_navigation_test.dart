import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mataresit_app/app/router/app_router.dart';
import 'package:mataresit_app/features/notifications/screens/notifications_screen.dart';
import 'package:mataresit_app/shared/providers/notification_provider.dart';
import 'package:mataresit_app/shared/services/local_notification_service.dart';
import 'package:mataresit_app/shared/services/notification_service.dart';

class _LocalNotifications extends Fake implements LocalNotificationService {}

class _OfflineNotifications extends NotificationNotifier {
  _OfflineNotifications()
    : super(
        notificationService: NotificationService(recipientId: null),
        localNotificationService: _LocalNotifications(),
      );

  @override
  Future<void> refreshNotifications() async {}
}

Future<void> _pumpApp(WidgetTester tester, String initialLocation) async {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      ShellRoute(
        builder: (context, state, child) => Scaffold(body: child),
        routes: [
          GoRoute(
            path: AppRoutes.dashboard,
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => context.push(AppRoutes.notifications),
                child: const Text('Open inbox'),
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.settings,
            builder: (context, state) =>
                const Scaffold(body: Text('Settings destination')),
          ),
          GoRoute(
            path: AppRoutes.notifications,
            builder: (context, state) => const NotificationsScreen(),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notificationProvider.overrideWith((ref) => _OfflineNotifications()),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('inbox opened directly can return to Settings', (tester) async {
    await _pumpApp(tester, AppRoutes.notifications);
    expect(find.byType(NotificationsScreen), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Settings destination'), findsOneWidget);
  });

  testWidgets('inbox pushed from another screen returns there', (tester) async {
    await _pumpApp(tester, AppRoutes.dashboard);
    await tester.tap(find.text('Open inbox'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Open inbox'), findsOneWidget);
    expect(find.text('Settings destination'), findsNothing);
  });
}
