import 'package:flutter_test/flutter_test.dart';
import 'package:mataresit_app/features/receipts/services/export_service.dart';
import 'package:mataresit_app/shared/models/receipt_model.dart';

ReceiptModel receipt(String? currency, double? amount) => ReceiptModel(
  id: 'receipt',
  userId: 'user',
  status: ReceiptStatus.reviewed,
  processingStatus: ProcessingStatus.completed,
  currency: currency,
  totalAmount: amount,
  isExpense: true,
  isReimbursable: false,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  test('missing and blank currency use MYR and explicit codes survive', () {
    expect(ExportService.currencyCode(receipt(null, 1)), 'MYR');
    expect(ExportService.currencyCode(receipt('  ', 1)), 'MYR');
    expect(ExportService.currencyCode(receipt(' usd ', 1)), 'USD');
  });

  test('summaries keep currencies separate and include refunds', () {
    expect(
      ExportService.totalsByCurrency([
        receipt('myr', 10),
        receipt(null, 2.50),
        receipt('USD', 7),
        receipt(' usd ', -1),
        receipt('SGD', null),
      ]),
      {'MYR': 12.50, 'USD': 6, 'SGD': 0},
    );
  });

  test('report amounts distinguish currencies and respect precision', () {
    expect(ExportService.formatAmount('MYR', 10), 'MYR 10.00');
    expect(ExportService.formatAmount('USD', 10), 'USD 10.00');
    expect(ExportService.formatAmount('JPY', 10), 'JPY 10');
  });
}
