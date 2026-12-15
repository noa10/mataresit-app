import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mataresit_app/features/receipts/services/export_service.dart';
import 'package:mataresit_app/shared/models/receipt_model.dart';

ReceiptModel buildReceipt() => ReceiptModel(
  id: 'receipt-1',
  userId: 'user-1',
  merchantName: 'Kedai Runcit 商店',
  transactionDate: DateTime.utc(2026, 1, 2),
  totalAmount: 12.5,
  taxAmount: 0.75,
  currency: 'MYR',
  paymentMethod: 'Cash',
  category: 'Groceries',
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

void main() {
  late FakeFilePicker fakeFilePicker;

  setUp(() {
    fakeFilePicker = FakeFilePicker(savedPath: '/saved/export');
    FilePicker.platform = fakeFilePicker;
  });

  test('saveToPDF sends PDF bytes and filename to saveFile', () async {
    final saved = await ExportService.saveToPDF([buildReceipt()]);

    expect(saved, isTrue);
    expect(fakeFilePicker.saveCallCount, 1);
    expect(fakeFilePicker.lastName, startsWith('receipts_export_'));
    expect(fakeFilePicker.lastName, endsWith('.pdf'));
    expect(fakeFilePicker.lastBytes, isNotNull);
    expect(
      String.fromCharCodes(fakeFilePicker.lastBytes!.take(4)),
      '%PDF',
    );
  });

  test('saveToExcel sends XLSX bytes and filename to saveFile', () async {
    final saved = await ExportService.saveToExcel([buildReceipt()]);

    expect(saved, isTrue);
    expect(fakeFilePicker.saveCallCount, 1);
    expect(fakeFilePicker.lastName, startsWith('receipts_export_'));
    expect(fakeFilePicker.lastName, endsWith('.xlsx'));
    expect(fakeFilePicker.lastBytes, isNotNull);
    expect(
      String.fromCharCodes(fakeFilePicker.lastBytes!.take(2)),
      'PK',
    );
  });

  test('saveToCSV sends CSV bytes and filename to saveFile', () async {
    final saved = await ExportService.saveToCSV([buildReceipt()]);

    expect(saved, isTrue);
    expect(fakeFilePicker.saveCallCount, 1);
    expect(fakeFilePicker.lastName, startsWith('receipts_export_'));
    expect(fakeFilePicker.lastName, endsWith('.csv'));
    expect(fakeFilePicker.lastBytes, isNotNull);
    final csvContent = utf8.decode(fakeFilePicker.lastBytes!);
    expect(csvContent, contains('Merchant'));
    expect(csvContent, contains('Kedai Runcit 商店'));
    expect(csvContent, contains('MYR'));
  });

  test('saveToPhone dispatches to every supported format', () async {
    expect(await ExportService.saveToPhone([buildReceipt()], 'pdf'), isTrue);
    expect(fakeFilePicker.lastName, endsWith('.pdf'));

    expect(await ExportService.saveToPhone([buildReceipt()], 'xlsx'), isTrue);
    expect(fakeFilePicker.lastName, endsWith('.xlsx'));

    expect(await ExportService.saveToPhone([buildReceipt()], 'csv'), isTrue);
    expect(fakeFilePicker.lastName, endsWith('.csv'));
    expect(fakeFilePicker.saveCallCount, 3);
  });

  test('cancelled save returns false without throwing', () async {
    fakeFilePicker.savedPath = null;

    expect(await ExportService.saveToPDF([buildReceipt()]), isFalse);
    expect(await ExportService.saveToExcel([buildReceipt()]), isFalse);
    expect(await ExportService.saveToCSV([buildReceipt()]), isFalse);
    expect(fakeFilePicker.saveCallCount, 3);
  });

  test('save errors include the format in the thrown exception', () async {
    fakeFilePicker.error = Exception('disk full');

    await expectLater(
      ExportService.saveToPDF([buildReceipt()]),
      throwsA(
        predicate(
          (error) =>
              error.toString().contains('Failed to save PDF') &&
              error.toString().contains('disk full'),
        ),
      ),
    );
    await expectLater(
      ExportService.saveToExcel([buildReceipt()]),
      throwsA(
        predicate(
          (error) =>
              error.toString().contains('Failed to save Excel') &&
              error.toString().contains('disk full'),
        ),
      ),
    );
    await expectLater(
      ExportService.saveToCSV([buildReceipt()]),
      throwsA(
        predicate(
          (error) =>
              error.toString().contains('Failed to save CSV') &&
              error.toString().contains('disk full'),
        ),
      ),
    );
  });

  test('empty selection is rejected before opening the file picker', () async {
    await expectLater(
      ExportService.saveToPDF(const []),
      throwsA(
        predicate(
          (error) => error.toString().contains('No receipts to export'),
        ),
      ),
    );
    await expectLater(
      ExportService.saveToExcel(const []),
      throwsA(
        predicate(
          (error) => error.toString().contains('No receipts to export'),
        ),
      ),
    );
    await expectLater(
      ExportService.saveToCSV(const []),
      throwsA(
        predicate(
          (error) => error.toString().contains('No receipts to export'),
        ),
      ),
    );
    expect(fakeFilePicker.saveCallCount, 0);
  });
}
