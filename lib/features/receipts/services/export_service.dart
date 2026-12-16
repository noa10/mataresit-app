import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:excel/excel.dart';
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import '../../../shared/models/receipt_model.dart';
import '../../../core/services/app_logger.dart';

/// Service for exporting receipts to various formats
class ExportService {
  static const String _appName = 'Mataresit';

  /// Export receipts to PDF format
  static Future<bool> exportToPDF(
    List<ReceiptModel> receipts, {
    Rect? sharePositionOrigin,
  }) async {
    if (receipts.isEmpty) {
      throw Exception('No receipts to export');
    }

    try {
      final bytes = await _buildPDFBytes(receipts);
      return await _shareFile(
        bytes,
        'receipts_export_${_getTimestamp()}.pdf',
        'application/pdf',
        sharePositionOrigin: sharePositionOrigin,
      );
    } catch (error) {
      AppLogger.error('PDF export failed: $error');
      throw Exception('Failed to export PDF: $error');
    }
  }

  static Future<bool> saveToPDF(List<ReceiptModel> receipts) async {
    if (receipts.isEmpty) {
      throw Exception('No receipts to export');
    }

    try {
      final bytes = await _buildPDFBytes(receipts);
      return await _saveToPhone(
        bytes,
        'receipts_export_${_getTimestamp()}.pdf',
      );
    } catch (error) {
      AppLogger.error('PDF save failed: $error');
      throw Exception('Failed to save PDF: $error');
    }
  }

  /// Export receipts to Excel format
  static Future<bool> exportToExcel(
    List<ReceiptModel> receipts, {
    Rect? sharePositionOrigin,
  }) async {
    if (receipts.isEmpty) {
      throw Exception('No receipts to export');
    }

    try {
      final bytes = _buildExcelBytes(receipts);
      return await _shareFile(
        bytes,
        'receipts_export_${_getTimestamp()}.xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        sharePositionOrigin: sharePositionOrigin,
      );
    } catch (error) {
      AppLogger.error('Excel export failed: $error');
      throw Exception('Failed to export Excel: $error');
    }
  }

  static Future<bool> saveToExcel(List<ReceiptModel> receipts) async {
    if (receipts.isEmpty) {
      throw Exception('No receipts to export');
    }

    try {
      final bytes = _buildExcelBytes(receipts);
      return await _saveToPhone(
        bytes,
        'receipts_export_${_getTimestamp()}.xlsx',
      );
    } catch (error) {
      AppLogger.error('Excel save failed: $error');
      throw Exception('Failed to save Excel: $error');
    }
  }

  /// Export receipts to CSV format
  static Future<bool> exportToCSV(
    List<ReceiptModel> receipts, {
    Rect? sharePositionOrigin,
  }) async {
    if (receipts.isEmpty) {
      throw Exception('No receipts to export');
    }

    try {
      final bytes = _buildCSVBytes(receipts);
      return await _shareFile(
        bytes,
        'receipts_export_${_getTimestamp()}.csv',
        'text/csv',
        sharePositionOrigin: sharePositionOrigin,
      );
    } catch (error) {
      AppLogger.error('CSV export failed: $error');
      throw Exception('Failed to export CSV: $error');
    }
  }

  static Future<bool> saveToCSV(List<ReceiptModel> receipts) async {
    if (receipts.isEmpty) {
      throw Exception('No receipts to export');
    }

    try {
      final bytes = _buildCSVBytes(receipts);
      return await _saveToPhone(
        bytes,
        'receipts_export_${_getTimestamp()}.csv',
      );
    } catch (error) {
      AppLogger.error('CSV save failed: $error');
      throw Exception('Failed to save CSV: $error');
    }
  }

  static Future<bool> saveToPhone(
    List<ReceiptModel> receipts,
    String format,
  ) async {
    switch (format.toLowerCase()) {
      case 'pdf':
        return saveToPDF(receipts);
      case 'excel':
      case 'xlsx':
        return saveToExcel(receipts);
      case 'csv':
        return saveToCSV(receipts);
      default:
        throw ArgumentError.value(
          format,
          'format',
          'Unsupported export format',
        );
    }
  }

  // Helper methods

  static String currencyCode(ReceiptModel receipt) {
    final code = receipt.currency?.trim().toUpperCase();
    return code == null || code.isEmpty ? 'MYR' : code;
  }

  static String formatAmount(String code, double amount) {
    return NumberFormat.currency(
      locale: 'en_MY',
      name: code,
      symbol: '$code ',
    ).format(amount);
  }

  static Map<String, double> totalsByCurrency(List<ReceiptModel> receipts) {
    final totals = <String, double>{};
    for (final receipt in receipts) {
      final code = currencyCode(receipt);
      totals[code] = (totals[code] ?? 0) + (receipt.totalAmount ?? 0);
    }
    return totals;
  }

  static pw.Widget _buildSummarySection(List<ReceiptModel> receipts) {
    final statusCounts = <String, int>{};
    final categoryCounts = <String, int>{};

    for (final receipt in receipts) {
      statusCounts[receipt.status.name] =
          (statusCounts[receipt.status.name] ?? 0) + 1;

      final category = receipt.category ?? 'Uncategorized';
      categoryCounts[category] = (categoryCounts[category] ?? 0) + 1;
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (final total in totalsByCurrency(receipts).entries)
          pw.Text('Total Amount: ${formatAmount(total.key, total.value)}'),
        pw.SizedBox(height: 10),
        pw.Text('Status Breakdown:'),
        ...statusCounts.entries.map(
          (entry) => pw.Text('  ${entry.key}: ${entry.value}'),
        ),
        pw.SizedBox(height: 10),
        pw.Text('Category Breakdown:'),
        ...categoryCounts.entries
            .take(10)
            .map((entry) => pw.Text('  ${entry.key}: ${entry.value}')),
      ],
    );
  }

  static pw.Widget _buildReceiptsTable(List<ReceiptModel> receipts) {
    return pw.TableHelper.fromTextArray(
      context: null,
      data: [
        ['Date', 'Merchant', 'Amount', 'Payment', 'Status', 'Category'],
        ...receipts.map(
          (receipt) => [
            _formatDate(receipt.transactionDate ?? receipt.createdAt),
            receipt.merchantName ?? 'Unknown',
            formatAmount(currencyCode(receipt), receipt.totalAmount ?? 0),
            receipt.paymentMethod ?? '',
            receipt.status.name,
            receipt.category ?? '',
          ],
        ),
      ],
      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
      cellHeight: 30,
      cellAlignments: {
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.centerRight,
        3: pw.Alignment.centerLeft,
        4: pw.Alignment.center,
        5: pw.Alignment.centerLeft,
      },
    );
  }

  static void _addSummaryToExcel(Sheet sheet, List<ReceiptModel> receipts) {
    // Add summary data to Excel sheet
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0)).value =
        TextCellValue('Export Summary');

    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 2)).value =
        TextCellValue('Total Receipts');
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 2)).value =
        IntCellValue(receipts.length);

    var row = 3;
    for (final total in totalsByCurrency(receipts).entries) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
          .value = TextCellValue(
        'Total Amount (${total.key})',
      );
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: row))
          .value = DoubleCellValue(
        total.value,
      );
      row++;
    }
  }

  static Future<Uint8List> _buildPDFBytes(List<ReceiptModel> receipts) async {
    final pdf = pw.Document();
    final now = DateTime.now();
    final dateFormatter = DateFormat('MMMM d, yyyy HH:mm:ss');

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.only(bottom: 20),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'Receipt Export Report',
                      style: pw.TextStyle(
                        fontSize: 24,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 10),
                    pw.Text('Export Date: ${dateFormatter.format(now)}'),
                    pw.Text('Total Receipts: ${receipts.length}'),
                  ],
                ),
              ),

              pw.Container(
                padding: const pw.EdgeInsets.only(bottom: 20),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'Summary',
                      style: pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 10),
                    _buildSummarySection(receipts),
                  ],
                ),
              ),

              pw.Expanded(child: _buildReceiptsTable(receipts)),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  static Uint8List _buildExcelBytes(List<ReceiptModel> receipts) {
    final excel = Excel.createExcel();
    final sheet = excel['Receipts'];

    final headers = [
      'ID',
      'Date',
      'Merchant',
      'Total',
      'Currency',
      'Tax',
      'Payment Method',
      'Status',
      'Category',
      'Processing Status',
      'Created At',
      'Updated At',
    ];

    for (int headerIndex = 0; headerIndex < headers.length; headerIndex++) {
      sheet
          .cell(
            CellIndex.indexByColumnRow(columnIndex: headerIndex, rowIndex: 0),
          )
          .value = TextCellValue(
        headers[headerIndex],
      );
    }

    for (int receiptIndex = 0; receiptIndex < receipts.length; receiptIndex++) {
      final receipt = receipts[receiptIndex];
      final row = receiptIndex + 1;

      final rowData = [
        receipt.id,
        _formatDate(receipt.transactionDate ?? receipt.createdAt),
        receipt.merchantName ?? 'Unknown Merchant',
        receipt.totalAmount?.toString() ?? '0.00',
        currencyCode(receipt),
        receipt.taxAmount?.toString() ?? '',
        receipt.paymentMethod ?? '',
        receipt.status.name,
        receipt.category ?? '',
        receipt.processingStatus.name,
        _formatDateTime(receipt.createdAt),
        _formatDateTime(receipt.updatedAt),
      ];

      for (int valueIndex = 0; valueIndex < rowData.length; valueIndex++) {
        sheet
            .cell(
              CellIndex.indexByColumnRow(
                columnIndex: valueIndex,
                rowIndex: row,
              ),
            )
            .value = TextCellValue(
          rowData[valueIndex],
        );
      }
    }

    final summarySheet = excel['Summary'];
    _addSummaryToExcel(summarySheet, receipts);

    final bytes = excel.encode();
    if (bytes == null) {
      throw Exception('Failed to encode Excel file');
    }
    return Uint8List.fromList(bytes);
  }

  static Uint8List _buildCSVBytes(List<ReceiptModel> receipts) {
    final headers = [
      'ID',
      'Date',
      'Merchant',
      'Total',
      'Currency',
      'Tax',
      'Payment Method',
      'Status',
      'Category',
      'Processing Status',
      'Created At',
      'Updated At',
    ];

    final rows = <List<String>>[headers];

    for (final receipt in receipts) {
      rows.add([
        receipt.id,
        _formatDate(receipt.transactionDate ?? receipt.createdAt),
        receipt.merchantName ?? 'Unknown Merchant',
        receipt.totalAmount?.toString() ?? '0.00',
        currencyCode(receipt),
        receipt.taxAmount?.toString() ?? '',
        receipt.paymentMethod ?? '',
        receipt.status.name,
        receipt.category ?? '',
        receipt.processingStatus.name,
        _formatDateTime(receipt.createdAt),
        _formatDateTime(receipt.updatedAt),
      ]);
    }

    final csvData = const ListToCsvConverter().convert(rows);
    return utf8.encode(csvData);
  }

  static Future<bool> _shareFile(
    Uint8List bytes,
    String filename,
    String mimeType, {
    Rect? sharePositionOrigin,
  }) async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/$filename');
    await file.writeAsBytes(bytes);

    final result = await Share.shareXFiles(
      [XFile(file.path, mimeType: mimeType)],
      text: 'Receipt export from $_appName',
      sharePositionOrigin: sharePositionOrigin,
    );

    return result.status == ShareResultStatus.success;
  }

  static Future<bool> _saveToPhone(Uint8List bytes, String filename) async {
    final savedPath = await FilePicker.platform.saveFile(
      bytes: bytes,
      fileName: filename,
    );
    if (savedPath == null) {
      AppLogger.info('File save cancelled: $filename');
      return false;
    }
    return true;
  }

  static String _getTimestamp() {
    return DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now());
  }

  static String _formatDate(DateTime date) {
    return DateFormat('yyyy-MM-dd').format(date);
  }

  static String _formatDateTime(DateTime date) {
    return DateFormat('yyyy-MM-dd HH:mm:ss').format(date);
  }
}
