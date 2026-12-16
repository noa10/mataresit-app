import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/supabase_client.dart';
import '../../auth/providers/auth_provider.dart';
import '../../teams/providers/teams_provider.dart';

typedef ReceiptHistoryScope = ({
  String receiptId,
  String teamId,
  String userId,
});

class ReceiptHistoryDenied implements Exception {
  const ReceiptHistoryDenied();
}

class ReceiptHistoryEntry {
  final String id;
  final String actorId;
  final DateTime time;
  final Map<String, dynamic> changes;

  const ReceiptHistoryEntry(this.id, this.actorId, this.time, this.changes);

  factory ReceiptHistoryEntry.fromJson(Map<String, dynamic> json) =>
      ReceiptHistoryEntry(
        json['id'].toString(),
        json['actor_id'] as String,
        DateTime.parse(json['recorded_at'] as String),
        Map<String, dynamic>.unmodifiable(json['changes'] as Map),
      );
}

const _limit = 50;

final receiptHistoryProvider = FutureProvider.autoDispose
    .family<List<ReceiptHistoryEntry>, ReceiptHistoryScope>((ref, scope) async {
      final userId = ref.watch(currentUserProvider.select((user) => user?.id));
      final teamId = ref.watch(
        currentTeamModelProvider.select((team) => team?.id),
      );
      if (userId != scope.userId || teamId != scope.teamId) {
        throw const ReceiptHistoryDenied();
      }
      final client = ref.watch(supabaseClientProvider);
      try {
        // A locally cached receipt is not evidence of current read permission.
        final readable = await client
            .from('receipts')
            .select('id')
            .eq('id', scope.receiptId)
            .eq('team_id', scope.teamId)
            .maybeSingle();
        if (readable == null) throw const ReceiptHistoryDenied();

        final rows = await client
            .from('receipt_edit_history')
            .select('id,actor_id,recorded_at,changes')
            .eq('receipt_id', scope.receiptId)
            .eq('team_id', scope.teamId)
            .order('recorded_at', ascending: false)
            .order('id', ascending: false)
            .limit(_limit + 1);
        return rows.map(ReceiptHistoryEntry.fromJson).toList(growable: false);
      } on PostgrestException catch (error) {
        if (error.code == '42501' || error.code == 'PGRST301') {
          throw const ReceiptHistoryDenied();
        }
        rethrow;
      }
    });

class ReceiptHistoryPanel extends ConsumerWidget {
  final ReceiptHistoryScope scope;

  const ReceiptHistoryPanel({super.key, required this.scope});

  static String _value(Object? value) {
    if (value == null) return 'Not set';
    if (value is String) return value.isEmpty ? '(empty)' : value;
    return jsonEncode(value);
  }

  static String _editValue(String field, Object? value) {
    if (field != 'line_items' || value is! List) return _value(value);
    if (value.isEmpty) return 'None';
    return value
        .map(
          (item) => item is Map
              ? '${_value(item['description'])} (${_value(item['amount'])})'
              : _value(item),
        )
        .join('\n');
  }

  static String _fieldLabel(String field) {
    final label = field.replaceAll('_', ' ');
    return label.isEmpty
        ? 'Field'
        : '${label[0].toUpperCase()}${label.substring(1)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(receiptHistoryProvider(scope));
    final dateFormat = DateFormat.yMMMd().add_jm();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Team edit history',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            history.when(
              skipLoadingOnRefresh: false,
              loading: () => const LinearProgressIndicator(
                semanticsLabel: 'Loading team edit history',
              ),
              error: (error, _) => error is ReceiptHistoryDenied
                  ? const Text('You don’t have access to team edit history.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Could not load team edit history.'),
                        TextButton(
                          onPressed: () =>
                              ref.invalidate(receiptHistoryProvider(scope)),
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
              data: (entries) => entries.isEmpty
                  ? const Text('No visible team edits.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (entries.length > _limit)
                          const Text('Showing the 50 most recent team edits.'),
                        for (final entry in entries.take(_limit))
                          ExpansionTile(
                            key: ValueKey(entry.id),
                            tilePadding: EdgeInsets.zero,
                            title: Text(
                              dateFormat.format(entry.time.toLocal()),
                            ),
                            subtitle: Text('Actor: ${entry.actorId}'),
                            children: [
                              for (final field in entry.changes.entries)
                                if (field.value is Map)
                                  ListTile(
                                    dense: true,
                                    title: Text(_fieldLabel(field.key)),
                                    subtitle: Text(
                                      'Before: ${_editValue(field.key, (field.value as Map)['before'])}\n'
                                      'After: ${_editValue(field.key, (field.value as Map)['after'])}',
                                    ),
                                  ),
                            ],
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
