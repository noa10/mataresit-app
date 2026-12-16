import 'dart:io';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mataresit_app/features/receipts/services/export_service.dart';
import 'package:mataresit_app/shared/models/receipt_model.dart';

ReceiptModel receipt(String id, String? currency, double amount) =>
    ReceiptModel(
      id: id,
      userId: 'fixture',
      merchantName: 'Fixture $id',
      currency: currency,
      totalAmount: amount,
      status: ReceiptStatus.reviewed,
      processingStatus: ProcessingStatus.completed,
      isExpense: true,
      isReimbursable: false,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  const share = MethodChannel('dev.fluttercommunity.plus/share');
  const rect = Rect.fromLTWH(24, 32, 80, 40);
  final receipts = [
    receipt('1', 'MYR', 10),
    receipt('2', null, 2.5),
    receipt('3', 'USD', 7),
    receipt('4', ' usd ', -1),
    receipt('5', 'SGD', 9.25),
  ];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;
  late List<MethodCall> calls;
  late String result;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('mataresit_export_');
    calls = [];
    result = 'test.receiver';
    messenger.setMockMethodCallHandler(pathProvider, (call) async {
      expect(call.method, 'getApplicationDocumentsDirectory');
      return dir.path;
    });
    messenger.setMockMethodCallHandler(share, (call) async {
      calls.add(call);
      return result;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(pathProvider, null);
    messenger.setMockMethodCallHandler(share, null);
    await dir.delete(recursive: true);
  });

  test(
    'passes anchor and format-correct mixed receipts to the share adapter',
    () async {
      expect(
        await ExportService.exportToPDF(receipts, sharePositionOrigin: rect),
        isTrue,
      );
      expect(
        await ExportService.exportToExcel(receipts, sharePositionOrigin: rect),
        isTrue,
      );
      expect(
        await ExportService.exportToCSV(receipts, sharePositionOrigin: rect),
        isTrue,
      );
      expect(calls, hasLength(3));
      final files = <File>[];
      for (final (i, call) in calls.indexed) {
        expect(call.method, 'shareFiles');
        final args = call.arguments as Map;
        expect(
          [
            args['originX'],
            args['originY'],
            args['originWidth'],
            args['originHeight'],
          ],
          [24.0, 32.0, 80.0, 40.0],
        );
        expect(
          args['mimeTypes'],
          [
            ['application/pdf'],
            [
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            ],
            ['text/csv'],
          ][i],
        );
        final path = (args['paths'] as List).single as String;
        expect(path, endsWith(['.pdf', '.xlsx', '.csv'][i]));
        files.add(File(path));
      }
      expect(
        String.fromCharCodes((await files[0].readAsBytes()).take(4)),
        '%PDF',
      );
      final workbook = Excel.decodeBytes(await files[1].readAsBytes());
      final summary = {
        for (final row in workbook.tables['Summary']!.rows.skip(3))
          row[0]!.value.toString(): num.parse(row[1]!.value.toString()),
      };
      expect(summary, {
        'Total Amount (MYR)': 12.5,
        'Total Amount (USD)': 6,
        'Total Amount (SGD)': 9.25,
      });
      final rows = const CsvToListConverter().convert(
        await files[2].readAsString(),
      );
      expect(rows.skip(1).map((row) => [row[4], row[3]]).toList(), [
        ['MYR', 10],
        ['MYR', 2.5],
        ['USD', 7],
        ['USD', -1],
        ['SGD', 9.25],
      ]);
    },
  );

  test('share dismissal is not reported as success', () async {
    result = '';
    expect(
      await ExportService.exportToCSV(receipts, sharePositionOrigin: rect),
      isFalse,
    );
    expect(calls, hasLength(1));
  });
}
