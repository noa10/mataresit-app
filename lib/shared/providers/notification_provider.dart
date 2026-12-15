import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/app_logger.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../models/notification_model.dart';
import '../services/notification_service.dart';
import '../services/local_notification_service.dart';

/// Notification state
class NotificationState {
  final List<NotificationModel> notifications;
  final int totalUnreadCount;
  final NotificationStats? stats;
  final String connectionStatus;
  final bool isLoading;
  final String? error;

  const NotificationState({
    this.notifications = const [],
    this.totalUnreadCount = 0,
    this.stats,
    this.connectionStatus = 'disconnected',
    this.isLoading = false,
    this.error,
  });

  NotificationState copyWith({
    List<NotificationModel>? notifications,
    int? totalUnreadCount,
    NotificationStats? stats,
    String? connectionStatus,
    bool? isLoading,
    String? error,
  }) {
    return NotificationState(
      notifications: notifications ?? this.notifications,
      totalUnreadCount: totalUnreadCount ?? this.totalUnreadCount,
      stats: stats ?? this.stats,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      isLoading: isLoading ?? this.isLoading,
      error: error ?? this.error,
    );
  }

  /// Number of unread notifications in the currently loaded page.
  int get unreadCount => notifications.where((n) => n.isUnread).length;

  /// Get high priority unread count
  int get highPriorityUnreadCount => notifications
      .where((n) => n.isUnread && n.priority == NotificationPriority.high)
      .length;

  /// Check if connected to real-time
  bool get isConnected => connectionStatus == 'connected';

  /// Check if reconnecting
  bool get isReconnecting => connectionStatus == 'reconnecting';
}

/// Notification provider
class NotificationNotifier extends StateNotifier<NotificationState> {
  final NotificationService _notificationService;
  final LocalNotificationService _localNotificationService;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Future<void>? _unreadRefresh;
  bool _unreadCountDirty = false;

  NotificationNotifier({
    required NotificationService notificationService,
    LocalNotificationService? localNotificationService,
  }) : _notificationService = notificationService,
       _localNotificationService =
           localNotificationService ?? LocalNotificationService(),
       super(const NotificationState()) {
    if (_notificationService.hasRecipient) unawaited(_initialize());
  }

  /// Initialize the notification provider
  Future<void> _initialize() async {
    try {
      state = state.copyWith(isLoading: true, error: null);

      _subscriptions.addAll([
        _notificationService.notificationsStream.listen((notifications) {
          state = state.copyWith(
            notifications: notifications,
            isLoading: false,
            error: null,
          );
        }),
        _notificationService.connectionStatusStream.listen((status) {
          state = state.copyWith(connectionStatus: status, error: state.error);
          // Changes might have been missed while disconnected.
          if (status == 'connected') unawaited(_refreshUnreadCount());
        }),
        _notificationService.notificationChanges.listen((_) {
          // Realtime changes also affect rows outside the loaded page.
          unawaited(_refreshUnreadCount());
        }),
        _notificationService.newNotificationStream.listen(
          _handleNewNotification,
        ),
      ]);

      // A platform notification error should not prevent loading the inbox.
      unawaited(_initializeLocalNotifications());
      await _notificationService.initialize();

      // Initialization deliberately sets isLoading before the first fetch.
      if (mounted) await fetchNotifications(forceRefresh: true);
    } catch (e) {
      if (mounted) {
        state = state.copyWith(isLoading: false, error: e.toString());
      }
    }
  }

  Future<void> _initializeLocalNotifications() async {
    try {
      await _localNotificationService.initialize();
    } catch (e, stack) {
      AppLogger.error('Could not initialize local notifications', e, stack);
    }
  }

  Future<void> _refreshUnreadCount() {
    if (!mounted) return Future<void>.value();
    _unreadCountDirty = true;
    // One request at a time; don't publish a snapshot invalidated in flight.
    return _unreadRefresh ??= Future<void>.microtask(() async {
      try {
        while (mounted && _unreadCountDirty) {
          _unreadCountDirty = false;
          try {
            final count = await _notificationService.fetchUnreadCount();
            if (mounted &&
                !_unreadCountDirty &&
                count != state.totalUnreadCount) {
              state = state.copyWith(
                totalUnreadCount: count,
                error: state.error,
              );
            }
          } catch (e, stack) {
            // Keep the last confirmed count if the count-only read fails.
            AppLogger.error(
              'Could not refresh unread notification count',
              e,
              stack,
            );
          }
        }
      } finally {
        _unreadRefresh = null;
      }
    });
  }

  /// Fetch notifications with optional filters
  Future<void> fetchNotifications({
    NotificationFilters? filters,
    int limit = 50,
    int offset = 0,
    bool forceRefresh = false,
  }) async {
    if (!mounted || (!forceRefresh && state.isLoading)) return;
    final refreshUnread = _refreshUnreadCount();
    try {
      state = state.copyWith(isLoading: true, error: null);

      final notifications = await _notificationService.fetchNotifications(
        filters: filters,
        limit: limit,
        offset: offset,
        forceRefresh: forceRefresh,
      );

      if (mounted) {
        state = state.copyWith(
          notifications: notifications,
          isLoading: false,
          error: null,
        );
      }
    } catch (e) {
      if (mounted) {
        state = state.copyWith(isLoading: false, error: e.toString());
      }
    } finally {
      await refreshUnread;
    }
  }

  /// Fetch notification statistics
  Future<void> fetchStats({String? teamId, bool forceRefresh = false}) async {
    try {
      final stats = await _notificationService.getNotificationStats(
        teamId: teamId,
        forceRefresh: forceRefresh,
      );

      if (mounted) state = state.copyWith(stats: stats);
    } catch (e) {
      // Don't update error state for stats failure
      // Silently fail for stats
    }
  }

  /// Mark notification as read
  Future<void> markAsRead(String notificationId) async {
    try {
      await _notificationService.markAsRead(notificationId);
      await _refreshUnreadCount();
    } catch (e) {
      if (mounted) state = state.copyWith(error: e.toString());
    }
  }

  /// Mark all notifications as read
  Future<void> markAllAsRead({String? teamId}) async {
    try {
      await _notificationService.markAllAsRead(teamId: teamId);
      await _refreshUnreadCount();
    } catch (e) {
      if (mounted) state = state.copyWith(error: e.toString());
    }
  }

  /// Archive notification
  Future<void> archiveNotification(String notificationId) async {
    try {
      await _notificationService.archiveNotification(notificationId);
      await _refreshUnreadCount();
    } catch (e) {
      if (mounted) state = state.copyWith(error: e.toString());
    }
  }

  /// Delete notification
  Future<void> deleteNotification(String notificationId) async {
    try {
      await _notificationService.deleteNotification(notificationId);
      await _refreshUnreadCount();
    } catch (e) {
      if (mounted) state = state.copyWith(error: e.toString());
    }
  }

  /// Refresh notifications
  Future<void> refreshNotifications() async {
    await fetchNotifications(forceRefresh: true);
  }

  /// Reconnect to real-time
  Future<void> reconnect() async {
    try {
      await _notificationService.reconnect();
      await _refreshUnreadCount();
    } catch (e) {
      if (mounted) state = state.copyWith(error: e.toString());
    }
  }

  /// Handle new notification
  void _handleNewNotification(NotificationModel notification) {
    // Trigger local notification for new notifications
    _localNotificationService.showNotificationFromModel(notification);
  }

  /// Clear error
  void clearError() {
    state = state.copyWith(error: null);
  }

  /// Get notifications filtered by team
  List<NotificationModel> getNotificationsForTeam(String? teamId) {
    if (teamId == null) return state.notifications;
    return state.notifications.where((n) => n.teamId == teamId).toList();
  }

  /// Get unread notifications
  List<NotificationModel> get unreadNotifications =>
      state.notifications.where((n) => n.isUnread).toList();

  /// Get high priority notifications
  List<NotificationModel> get highPriorityNotifications => state.notifications
      .where((n) => n.priority == NotificationPriority.high)
      .toList();

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _notificationService.dispose();
    super.dispose();
  }
}

/// Notification provider
final notificationProvider =
    StateNotifierProvider<NotificationNotifier, NotificationState>((ref) {
      final recipientId = ref.watch(
        currentUserProvider.select((user) => user?.id),
      );
      return NotificationNotifier(
        notificationService: NotificationService(recipientId: recipientId),
      );
    });

/// Exact unread count for this account; independent of the inbox page size.
final unreadNotificationCountProvider = Provider<int>((ref) {
  return ref.watch(
    notificationProvider.select((state) => state.totalUnreadCount),
  );
});

/// High priority unread notification count provider
final highPriorityUnreadCountProvider = Provider<int>((ref) {
  final state = ref.watch(notificationProvider);
  return state.highPriorityUnreadCount;
});

/// Connection status provider
final notificationConnectionStatusProvider = Provider<String>((ref) {
  final state = ref.watch(notificationProvider);
  return state.connectionStatus;
});

/// Notifications for specific team provider
final teamNotificationsProvider =
    Provider.family<List<NotificationModel>, String?>((ref, teamId) {
      final notifier = ref.watch(notificationProvider.notifier);
      return notifier.getNotificationsForTeam(teamId);
    });

/// Unread notifications provider
final unreadNotificationsProvider = Provider<List<NotificationModel>>((ref) {
  final notifier = ref.watch(notificationProvider.notifier);
  return notifier.unreadNotifications;
});

/// High priority notifications provider
final highPriorityNotificationsProvider = Provider<List<NotificationModel>>((
  ref,
) {
  final notifier = ref.watch(notificationProvider.notifier);
  return notifier.highPriorityNotifications;
});
