import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mataresit_app/app/router/app_router.dart';
import 'package:mataresit_app/features/auth/providers/auth_provider.dart';
import 'package:mataresit_app/features/profile/providers/profile_provider.dart';
import 'package:mataresit_app/features/settings/screens/settings_screen.dart';
import 'package:mataresit_app/features/subscription/providers/subscription_provider.dart';
import 'package:mataresit_app/shared/models/notification_model.dart';
import 'package:mataresit_app/shared/models/subscription_model.dart';
import 'package:mataresit_app/shared/providers/currency_provider.dart';
import 'package:mataresit_app/shared/providers/notification_provider.dart';
import 'package:mataresit_app/shared/providers/theme_provider.dart';
import 'package:mataresit_app/shared/services/local_notification_service.dart';
import 'package:mataresit_app/shared/services/notification_service.dart';
import 'package:mataresit_app/shared/widgets/adaptive_navigation_wrapper.dart';
import 'package:mataresit_app/shared/widgets/notification_center.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _unread = StateProvider<int>((ref) => 0);
const _overviewContent = Key('overview-content');

class _LocalTranslations extends AssetLoader {
  const _LocalTranslations();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    return jsonDecode(
          File('$path/${locale.languageCode}.json').readAsStringSync(),
        )
        as Map<String, dynamic>;
  }
}

class _OfflineSubscription extends SubscriptionNotifier {
  @override
  Future<void> loadSubscriptionData() async {
    state = SubscriptionState(subscription: SubscriptionModel.free());
  }
}

class _ColdStartNotifications extends NotificationService {
  _ColdStartNotifications() : super(recipientId: 'test-account');

  int pageReads = 0;
  int countReads = 0;

  @override
  Future<void> initialize() async {}

  @override
  Future<List<NotificationModel>> fetchNotifications({
    NotificationFilters? filters,
    int limit = 50,
    int offset = 0,
    bool forceRefresh = false,
  }) async {
    pageReads++;
    return const [];
  }

  @override
  Future<int> fetchUnreadCount() async {
    countReads++;
    return 1;
  }
}

class _LocalNotifications extends Fake implements LocalNotificationService {
  @override
  Future<void> initialize() async {}
}

Finder _settingsBadgeLabel(String label) => find.descendant(
  of: find.widgetWithText(InkWell, 'Settings'),
  matching: find.descendant(of: find.byType(Badge), matching: find.text(label)),
);

GoRoute _destination(String path, String name) => GoRoute(
  path: path,
  builder: (context, state) => Scaffold(body: Text(name)),
);

Future<ProviderContainer> _pumpShell(
  WidgetTester tester, {
  int unread = 0,
  NotificationService? notificationService,
}) async {
  final router = GoRouter(
    initialLocation: AppRoutes.dashboard,
    routes: [
      ShellRoute(
        builder: (context, state, child) =>
            AdaptiveNavigationWrapper(child: child),
        routes: [
          GoRoute(
            path: AppRoutes.dashboard,
            builder: (context, state) => Scaffold(
              key: _overviewContent,
              appBar: AppBar(title: const Text('Overview page app bar')),
              body: const Text('Overview content'),
            ),
          ),
          _destination(AppRoutes.receipts, 'Receipts destination'),
          _destination(AppRoutes.claims, 'Claims destination'),
          _destination(AppRoutes.teams, 'Teams destination'),
          GoRoute(
            path: AppRoutes.settings,
            builder: (context, state) => const SettingsScreen(),
            routes: [
              GoRoute(
                path: 'notifications',
                builder: (context, state) => Scaffold(
                  appBar: AppBar(),
                  body: const Text('Preferences destination'),
                ),
              ),
            ],
          ),
          GoRoute(
            path: AppRoutes.notifications,
            builder: (context, state) => Scaffold(
              appBar: AppBar(
                leading: IconButton(
                  tooltip: 'Back from inbox',
                  onPressed: () => context.pop(),
                  icon: const Icon(Icons.arrow_back),
                ),
              ),
              body: const Text('Inbox destination'),
            ),
          ),
          _destination(AppRoutes.profile, 'Profile destination'),
        ],
      ),
    ],
  );
  final container = ProviderContainer(
    overrides: [
      _unread.overrideWith((ref) => unread),
      if (notificationService == null)
        unreadNotificationCountProvider.overrideWith(
          (ref) => ref.watch(_unread),
        )
      else
        notificationProvider.overrideWith(
          (ref) => NotificationNotifier(
            notificationService: notificationService,
            localNotificationService: _LocalNotifications(),
          ),
        ),
      currentUserProvider.overrideWithValue(null),
      profileProvider.overrideWith((ref) => ProfileNotifier()),
      currencyProvider.overrideWith((ref) => CurrencyNotifier()),
      themeProvider.overrideWith((ref) => ThemeNotifier()),
      subscriptionProvider.overrideWith((ref) => _OfflineSubscription()),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(container.dispose);

  Widget app() => UncontrolledProviderScope(
    container: container,
    child: EasyLocalization(
      supportedLocales: const [Locale('en')],
      startLocale: const Locale('en'),
      fallbackLocale: const Locale('en'),
      path: 'assets/translations',
      assetLoader: const _LocalTranslations(),
      saveLocale: false,
      child: Builder(
        builder: (context) => MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
        ),
      ),
    ),
  );

  await tester.pumpWidget(app());
  await tester.pumpAndSettle();
  await tester.pumpWidget(app());
  await tester.pumpAndSettle();
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets(
    'removes only the shared header, preserves safe areas and shows the Settings badge',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 600);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetPadding);
      final container = await _pumpShell(tester);

      expect(find.byType(NotificationCenter), findsNothing);
      expect(find.byTooltip('Switch workspace'), findsNothing);
      expect(find.text('Overview page app bar'), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(_overviewContent)).dy, 24);
      for (final label in [
        'Overview',
        'Receipts',
        'Claims',
        'Teams',
        'Settings',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.byType(Badge), findsNothing);

      container.read(_unread.notifier).state = 1;
      await tester.pumpAndSettle();
      expect(_settingsBadgeLabel('1'), findsOneWidget);

      container.read(_unread.notifier).state = 100;
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      final cappedCount = _settingsBadgeLabel('99+');
      expect(cappedCount, findsOneWidget);
      expect(tester.getRect(cappedCount).right, lessThanOrEqualTo(320));

      tester.view.physicalSize = const Size(680, 350);
      await tester.pumpAndSettle();
      expect(_settingsBadgeLabel('99+'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Receipts'));
      await tester.pumpAndSettle();
      expect(find.text('Receipts destination'), findsOneWidget);
      await tester.tap(find.text('Teams'));
      await tester.pumpAndSettle();
      expect(find.text('Teams destination'), findsOneWidget);

      container.read(_unread.notifier).state = 0;
      await tester.pumpAndSettle();
      expect(find.byType(Badge), findsNothing);
    },
  );

  testWidgets(
    'a cold start loads the Settings badge without opening Settings',
    (tester) async {
      final service = _ColdStartNotifications();
      await _pumpShell(tester, notificationService: service);

      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.text('Overview content'), findsOneWidget);
      expect(service.pageReads, 1);
      expect(service.countReads, 1);
      expect(_settingsBadgeLabel('1'), findsOneWidget);
    },
  );

  testWidgets(
    'Settings opens the inbox separately from notification preferences',
    (tester) async {
      await _pumpShell(tester, unread: 3);

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      Future<Finder> revealRow(String label) async {
        final row = find.ancestor(
          of: find.text(label),
          matching: find.byType(ListTile),
        );
        await tester.scrollUntilVisible(
          row,
          160,
          scrollable: find.descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          ),
        );
        await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
        await tester.pumpAndSettle();
        expect(row.hitTestable(), findsOneWidget);
        return row;
      }

      final inbox = await revealRow('Notifications inbox');
      expect(find.text('3 unread notifications'), findsOneWidget);
      await tester.tap(inbox);
      await tester.pumpAndSettle();
      expect(find.text('Inbox destination'), findsOneWidget);
      await tester.tap(find.byTooltip('Back from inbox'));
      await tester.pumpAndSettle();

      final preferences = await revealRow('Notification settings');
      await tester.tap(preferences);
      await tester.pumpAndSettle();
      expect(find.text('Preferences destination'), findsOneWidget);
      expect(find.text('Inbox destination'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      final profile = await revealRow('Profile');
      await tester.tap(profile);
      await tester.pumpAndSettle();
      expect(find.text('Profile destination'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
