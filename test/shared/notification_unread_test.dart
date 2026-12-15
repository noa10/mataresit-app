import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mataresit_app/shared/models/notification_model.dart';
import 'package:mataresit_app/shared/providers/notification_provider.dart';
import 'package:mataresit_app/shared/services/local_notification_service.dart';
import 'package:mataresit_app/shared/services/notification_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _recipient = 'test-account';
const _timestamp = '2026-01-01T00:00:00Z';

Map<String, dynamic> _row(String id, {bool unread = false}) => {
  'id': id,
  'recipient_id': _recipient,
  'type': 'receipt_ready_for_review',
  'priority': 'medium',
  'title': 'Test notification',
  'message': 'A fixture; never loaded from a real account',
  'created_at': _timestamp,
  'read_at': unread ? null : _timestamp,
};

/// Only Realtime's transport is faked; queries use the installed SDK against
/// MockClient, including its exact-count header and Content-Range parsing.
class _RealtimeChannel extends Fake implements RealtimeChannel {
  final _callbacks =
      <PostgresChangeEvent, void Function(PostgresChangePayload)>{};
  void Function(RealtimeSubscribeStatus, Object?)? _status;

  @override
  RealtimeChannel onPostgresChanges({
    required PostgresChangeEvent event,
    String? schema,
    String? table,
    PostgresChangeFilter? filter,
    required void Function(PostgresChangePayload payload) callback,
  }) {
    expect(schema, 'public');
    expect(table, 'notifications');
    expect(filter.toString(), 'recipient_id=eq.$_recipient');
    _callbacks[event] = callback;
    return this;
  }

  @override
  RealtimeChannel subscribe([
    void Function(RealtimeSubscribeStatus, Object?)? callback,
    Duration? timeout,
  ]) {
    _status = callback;
    return this;
  }

  void connected() => _status!(RealtimeSubscribeStatus.subscribed, null);

  void emit(PostgresChangeEvent event, Map<String, dynamic> row) {
    _callbacks[event]!(
      PostgresChangePayload(
        schema: 'public',
        table: 'notifications',
        commitTimestamp: DateTime.parse(_timestamp),
        eventType: event,
        newRecord: event == PostgresChangeEvent.delete ? {} : row,
        oldRecord: {'id': row['id']},
        errors: null,
      ),
    );
  }
}

class _TestSupabase extends SupabaseClient {
  _TestSupabase(http.Client client)
    : super(
        'https://test-notifications.invalid',
        'test-key',
        httpClient: client,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );

  final changes = _RealtimeChannel();

  @override
  RealtimeChannel channel(
    String name, {
    RealtimeChannelConfig opts = const RealtimeChannelConfig(),
  }) => changes;

  @override
  Future<String> removeChannel(RealtimeChannel channel) async => 'ok';
}

class _NoLocalNotifications extends Fake implements LocalNotificationService {
  @override
  Future<void> initialize() async {}

  @override
  Future<void> showNotificationFromModel(
    NotificationModel notification,
  ) async {}
}

class _Backend {
  final rows = [
    for (var i = 0; i < 50; i++) _row('newer-$i'),
    _row('older', unread: true),
  ];
  final countRequests = <http.Request>[];
  final pageRequests = <http.Request>[];
  Completer<void>? blockNextCount;

  Future<http.Response> send(http.Request request) async {
    expect(request.url.path, '/rest/v1/notifications');
    final filters = request.url.queryParameters;
    expect(filters['recipient_id'], 'eq.$_recipient');
    if (request.method == 'HEAD') {
      countRequests.add(request);
      final count = rows.where((row) => row['read_at'] == null).length;
      final gate = blockNextCount;
      blockNextCount = null;
      if (gate != null) await gate.future;
      return http.Response(
        '',
        200,
        headers: {'content-range': '*/$count'},
        request: request,
      );
    }
    if (request.method == 'GET') {
      pageRequests.add(request);
      final limit = int.parse(filters['limit']!);
      return http.Response(
        jsonEncode(rows.take(limit).toList()),
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    }
    final id = filters['id']?.substring(3);
    if (request.method == 'PATCH') {
      final update = jsonDecode(request.body) as Map<String, dynamic>;
      final unreadOnly = filters['read_at'] == 'is.null';
      for (final row in rows) {
        if ((id == null || row['id'] == id) &&
            (!unreadOnly || row['read_at'] == null)) {
          row.addAll(update);
        }
      }
    } else if (request.method == 'DELETE') {
      rows.removeWhere((row) => row['id'] == id);
    } else {
      fail('Unexpected mock request: ${request.method}');
    }
    return http.Response('', 204, request: request);
  }
}

Future<void> _waitUntil(bool Function() matches) async {
  for (var i = 0; i < 100 && !matches(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(matches(), isTrue);
}

void main() {
  late _Backend backend;
  late _TestSupabase client;
  late ProviderContainer container;

  int unread() => container.read(unreadNotificationCountProvider);
  NotificationState state() => container.read(notificationProvider);
  NotificationNotifier notifier() =>
      container.read(notificationProvider.notifier);

  setUp(() async {
    backend = _Backend();
    client = _TestSupabase(MockClient(backend.send));
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': 'offline-test-token',
        'token_type': 'bearer',
        'user': {
          'id': _recipient,
          'aud': 'authenticated',
          'created_at': _timestamp,
        },
      }),
    );
    container = ProviderContainer(
      overrides: [
        notificationProvider.overrideWith(
          (ref) => NotificationNotifier(
            notificationService: NotificationService(
              recipientId: _recipient,
              client: client,
            ),
            localNotificationService: _NoLocalNotifications(),
          ),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await client.dispose();
  });

  test(
    'cold start fetches only the first page but counts the older unread row',
    () async {
      expect(unread(), 0);
      await _waitUntil(
        () => unread() == 1 && state().notifications.length == 50,
      );

      expect(state().unreadCount, 0);
      expect(state().isLoading, isFalse);
      expect(backend.pageRequests.single.url.queryParameters['limit'], '50');
      final count = backend.countRequests.single;
      expect(count.headers['prefer'], 'count=exact');
      expect(count.url.queryParameters['read_at'], 'is.null');
      expect(count.url.queryParameters.containsKey('limit'), isFalse);
    },
  );

  test(
    'local read and delivered realtime changes reconcile the full count',
    () async {
      await _waitUntil(
        () => unread() == 1 && state().notifications.length == 50,
      );
      final older = backend.rows.last;

      await notifier().markAsRead('older');
      expect(unread(), 0);

      // An older row read/unread on another client cannot be found in our cache.
      older['read_at'] = null;
      client.changes.emit(PostgresChangeEvent.update, older);
      await _waitUntil(() => unread() == 1);
      expect(state().unreadCount, 0);

      final incoming = _row('incoming', unread: true);
      backend.rows.insert(0, incoming);
      client.changes.emit(PostgresChangeEvent.insert, incoming);
      await _waitUntil(() => unread() == 2);

      backend.rows.remove(incoming);
      client.changes.emit(PostgresChangeEvent.delete, incoming);
      await _waitUntil(() => unread() == 1);

      await notifier().markAllAsRead();
      expect(unread(), 0);
      expect(backend.pageRequests, hasLength(1));
    },
  );

  test('refresh discards an in-flight count invalidated by realtime', () async {
    await _waitUntil(() => unread() == 1 && state().notifications.length == 50);
    final published = <int>[];
    container.listen(unreadNotificationCountProvider, (_, next) {
      published.add(next);
    });
    final blocked = Completer<void>();
    backend.blockNextCount = blocked;
    backend.rows.add(_row('another-older', unread: true));
    final refresh = notifier().refreshNotifications();
    await _waitUntil(() => backend.countRequests.length == 2);

    final older = backend.rows.firstWhere((row) => row['id'] == 'older');
    older['read_at'] = _timestamp;
    client.changes.emit(PostgresChangeEvent.update, older);
    // Let the stream deliver the invalidation before the old count resolves.
    await Future<void>.delayed(Duration.zero);
    blocked.complete();
    await refresh;

    expect(backend.countRequests, hasLength(3));
    expect(unread(), 1);
    expect(published, isNot(contains(2)));
  });

  test(
    'on connection, recounts changes which arrived while disconnected',
    () async {
      await _waitUntil(
        () => unread() == 1 && state().notifications.length == 50,
      );
      backend.rows.removeLast();
      client.changes.connected();
      await _waitUntil(() => unread() == 0);
    },
  );
}
