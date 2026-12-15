import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mataresit_app/features/auth/providers/auth_provider.dart';
import 'package:mataresit_app/features/receipts/providers/receipts_provider.dart';
import 'package:mataresit_app/features/receipts/widgets/bulk_actions_bar.dart';
import 'package:mataresit_app/features/teams/providers/teams_provider.dart';
import 'package:mataresit_app/shared/models/receipt_model.dart';

ReceiptModel buildReceipt() => ReceiptModel(
  id: 'receipt-1',
  userId: 'user-1',
  merchantName: 'Kedai Runcit',
  transactionDate: DateTime.utc(2026, 1, 2),
  totalAmount: 12.5,
  currency: 'MYR',
  status: ReceiptStatus.reviewed,
  processingStatus: ProcessingStatus.completed,
  isExpense: true,
  isReimbursable: false,
  createdAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
  updatedAt: DateTime.utc(2026, 1, 3, 4, 5, 6),
);

class FakeFilePicker extends FilePicker {
  FakeFilePicker({this.savedPath, this.error});

  String? savedPath;
  Object? error;
  int saveCallCount = 0;
  String? lastName;
  Uint8List? lastBytes;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? initialDirectory,
    String? fileName,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    saveCallCount++;
    lastName = fileName;
    lastBytes = bytes;
    if (error != null) {
      throw error!;
    }
    return savedPath;
  }
}

class FakeReceiptsNotifier extends ReceiptsNotifier {
  FakeReceiptsNotifier(super.ref, ReceiptsState initialState) {
    state = initialState;
  }

  @override
  Future<void> loadReceipts({
    bool refresh = false,
    CurrentTeamState? teamContext,
  }) async {}
}

ReceiptsState selectedReceiptsState() => ReceiptsState(
  receipts: [buildReceipt()],
  isSelectionMode: true,
  selectedReceiptIds: const {'receipt-1'},
);

Future<void> pumpBulkActionsBar(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(null),
        receiptsProvider.overrideWith(
          (ref) => FakeReceiptsNotifier(ref, selectedReceiptsState()),
        ),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: BulkActionsBar(),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  late FakeFilePicker fakeFilePicker;

  setUp(() {
    fakeFilePicker = FakeFilePicker(savedPath: '/saved/export');
    FilePicker.platform = fakeFilePicker;
  });

  testWidgets('bulk actions expose share and save for every format', (
    tester,
  ) async {
    await pumpBulkActionsBar(tester);

    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Save to phone'), findsOneWidget);

    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(find.text('Share as PDF'), findsOneWidget);
    expect(find.text('Share as Excel'), findsOneWidget);
    expect(find.text('Share as CSV'), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save to phone'));
    await tester.pumpAndSettle();
    expect(find.text('Save as PDF'), findsOneWidget);
    expect(find.text('Save as Excel'), findsOneWidget);
    expect(find.text('Save as CSV'), findsOneWidget);
  });

  testWidgets('saving CSV shows success feedback with count and format', (
    tester,
  ) async {
    await pumpBulkActionsBar(tester);

    await tester.tap(find.text('Save to phone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save as CSV'));
    await tester.pumpAndSettle();

    expect(fakeFilePicker.saveCallCount, 1);
    expect(fakeFilePicker.lastName, endsWith('.csv'));
    expect(fakeFilePicker.lastBytes, isNotNull);
    expect(
      find.text('Saved 1 receipt as CSV to your phone'),
      findsOneWidget,
    );
  });

  testWidgets('cancelling save is silent', (tester) async {
    fakeFilePicker.savedPath = null;
    await pumpBulkActionsBar(tester);

    await tester.tap(find.text('Save to phone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save as PDF'));
    await tester.pumpAndSettle();

    expect(fakeFilePicker.saveCallCount, 1);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Save to phone'), findsOneWidget);
  });

  testWidgets('save failure shows an error message', (tester) async {
    fakeFilePicker.error = Exception('disk full');
    await pumpBulkActionsBar(tester);

    await tester.tap(find.text('Save to phone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save as Excel'));
    await tester.pumpAndSettle();

    expect(fakeFilePicker.saveCallCount, 1);
    expect(find.textContaining('Save failed'), findsOneWidget);
    expect(find.textContaining('disk full'), findsOneWidget);
  });
}
