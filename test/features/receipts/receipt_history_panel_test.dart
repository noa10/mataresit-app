import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mataresit_app/features/receipts/widgets/receipt_history_panel.dart';

const scope = (
  receiptId: 'fixture-receipt',
  teamId: 'fixture-team',
  userId: 'fixture-user',
);

Future<void> mount(
  WidgetTester tester,
  Future<List<ReceiptHistoryEntry>> Function() load,
) => tester.pumpWidget(
  ProviderScope(
    overrides: [receiptHistoryProvider(scope).overrideWith((ref) => load())],
    child: const MaterialApp(
      home: Scaffold(body: ReceiptHistoryPanel(scope: scope)),
    ),
  ),
);

void main() {
  testWidgets(
    'shows actor and timestamp and expands before/after fields and items',
    (tester) async {
      await mount(
        tester,
        () async => [
          ReceiptHistoryEntry.fromJson({
            'id': 43,
            'actor_id': 'fixture-actor',
            'recorded_at': '2026-12-16T12:00:00Z',
            'changes': {
              'merchant': {'before': 'Old shop', 'after': 'New shop'},
              'line_items': {
                'before': [],
                'after': [
                  {'description': 'Fixture coffee', 'amount': 4},
                ],
              },
            },
          }),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text('Actor: fixture-actor'), findsOneWidget);
      final tile = tester.widget<ExpansionTile>(find.byType(ExpansionTile));
      expect(tile.key, const ValueKey('43'));
      expect((tile.title as Text).data, contains('2026'));
      await tester.tap(find.byType(ExpansionTile));
      await tester.pumpAndSettle();
      expect(find.text('Before: Old shop\nAfter: New shop'), findsOneWidget);
      expect(
        find.text('Before: None\nAfter: Fixture coffee (4)'),
        findsOneWidget,
      );
    },
  );

  testWidgets('shows empty without retry', (tester) async {
    await mount(tester, () async => []);
    await tester.pumpAndSettle();
    expect(find.text('No visible team edits.'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('distinguishes permission denial from retryable errors', (
    tester,
  ) async {
    await mount(tester, () async => throw const ReceiptHistoryDenied());
    await tester.pumpAndSettle();
    expect(
      find.text('You don’t have access to team edit history.'),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('redacts backend errors and retries', (tester) async {
    var attempts = 0;
    await mount(tester, () async {
      if (attempts++ == 0) throw StateError('private fixture message');
      return [];
    });
    await tester.pumpAndSettle();
    expect(find.text('Could not load team edit history.'), findsOneWidget);
    expect(find.textContaining('private fixture message'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No visible team edits.'), findsOneWidget);
  });
}
