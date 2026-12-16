import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_constants.dart';
import '../../../shared/models/category_model.dart';
import '../../../shared/models/receipt_model.dart';
import '../providers/receipts_provider.dart';
import '../../categories/providers/categories_provider.dart';
import '../services/export_service.dart';
import 'confirmation_dialogs.dart';

/// Widget that displays bulk action buttons when receipts are selected
class BulkActionsBar extends ConsumerStatefulWidget {
  const BulkActionsBar({super.key});

  @override
  ConsumerState<BulkActionsBar> createState() => _BulkActionsBarState();
}

class _BulkActionsBarState extends ConsumerState<BulkActionsBar> {
  String? selectedCategoryId;
  bool isExporting = false;
  String? _activeExportAction;
  final _shareTriggerKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final receiptsState = ref.watch(receiptsProvider);
    final receiptsNotifier = ref.read(receiptsProvider.notifier);
    final categoriesState = ref.watch(categoriesProvider);

    // Only show when in selection mode and items are selected
    if (!receiptsState.isSelectionMode ||
        receiptsState.selectedReceiptIds.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(AppConstants.defaultPadding),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: Border(
          top: BorderSide(
            color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
            width: 1,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Category assignment section
          Row(
            children: [
              Expanded(
                child: _buildCategoryDropdown(categoriesState.categories),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed:
                    selectedCategoryId != null &&
                        !receiptsState.isPerformingBulkOperation
                    ? () => _assignCategory(receiptsNotifier)
                    : null,
                icon: receiptsState.isPerformingBulkOperation
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.label, size: 18),
                label: Text(
                  receiptsState.isPerformingBulkOperation
                      ? 'Assigning...'
                      : 'Assign (${receiptsState.selectedReceiptIds.length})',
                  style: const TextStyle(fontSize: 14),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 36),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _buildShareDropdown(),
              _buildSaveToPhoneDropdown(),
              FilledButton.icon(
                onPressed: !receiptsState.isPerformingBulkOperation
                    ? () => _showDeleteConfirmation(context, receiptsNotifier)
                    : null,
                icon: receiptsState.isPerformingBulkOperation
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.delete, size: 18),
                label: Text(
                  receiptsState.isPerformingBulkOperation
                      ? 'Deleting...'
                      : 'Delete (${receiptsState.selectedReceiptIds.length})',
                  style: const TextStyle(fontSize: 14),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 36),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryDropdown(List<CategoryModel> categories) {
    return DropdownButtonFormField<String>(
      initialValue: selectedCategoryId,
      decoration: InputDecoration(
        labelText: 'Select Category',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        isDense: true,
      ),
      items: [
        const DropdownMenuItem<String>(
          value: null,
          child: Text('Remove Category'),
        ),
        ...categories.map(
          (category) => DropdownMenuItem<String>(
            value: category.id,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: Color(
                      int.parse(category.color.replaceFirst('#', '0xFF')),
                    ),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(child: Text(category.name)),
              ],
            ),
          ),
        ),
      ],
      onChanged: (value) {
        setState(() {
          selectedCategoryId = value;
        });
      },
      isExpanded: true,
    );
  }

  Widget _buildShareDropdown() {
    final isActive = isExporting && _activeExportAction == 'share';
    return PopupMenuButton<String>(
      key: _shareTriggerKey,
      onSelected: _handleShare,
      enabled: !isExporting,
      itemBuilder: (context) => [
        _buildFormatMenuItem('pdf', 'Share as PDF', Icons.picture_as_pdf),
        _buildFormatMenuItem('excel', 'Share as Excel', Icons.table_chart),
        _buildFormatMenuItem('csv', 'Share as CSV', Icons.text_snippet),
      ],
      child: _buildDropdownTrigger(
        icon: Icons.ios_share,
        label: isActive ? 'Sharing...' : 'Share',
        isLoading: isActive,
      ),
    );
  }

  Widget _buildSaveToPhoneDropdown() {
    final isActive = isExporting && _activeExportAction == 'save';
    return PopupMenuButton<String>(
      onSelected: _handleSaveToPhone,
      enabled: !isExporting,
      itemBuilder: (context) => [
        _buildFormatMenuItem('pdf', 'Save as PDF', Icons.picture_as_pdf),
        _buildFormatMenuItem('excel', 'Save as Excel', Icons.table_chart),
        _buildFormatMenuItem('csv', 'Save as CSV', Icons.text_snippet),
      ],
      child: _buildDropdownTrigger(
        icon: Icons.download_outlined,
        label: isActive ? 'Saving...' : 'Save to phone',
        isLoading: isActive,
      ),
    );
  }

  PopupMenuItem<String> _buildFormatMenuItem(
    String format,
    String label,
    IconData icon,
  ) {
    return PopupMenuItem<String>(
      value: format,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }

  Widget _buildDropdownTrigger({
    required IconData icon,
    required String label,
    required bool isLoading,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outline),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isLoading) ...[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ] else ...[
            Icon(icon, size: 18),
          ],
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(fontSize: 14)),
          const SizedBox(width: 4),
          const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
    );
  }

  void _assignCategory(ReceiptsNotifier receiptsNotifier) async {
    final currentContext = context;
    final count = ref.read(receiptsProvider).selectedReceiptIds.length;
    final categoriesState = ref.read(categoriesProvider);
    final categoryName = selectedCategoryId != null
        ? categoriesState.categories
              .where((cat) => cat.id == selectedCategoryId)
              .firstOrNull
              ?.name
        : null;

    final confirmed =
        await ConfirmationDialogs.showBulkCategoryAssignmentConfirmation(
          currentContext,
          count,
          categoryName,
        );

    if (confirmed && mounted) {
      await receiptsNotifier.bulkAssignCategory(selectedCategoryId);
      setState(() {
        selectedCategoryId = null;
      });
    }
  }

  void _showDeleteConfirmation(
    BuildContext context,
    ReceiptsNotifier receiptsNotifier,
  ) async {
    final currentContext = context;
    final count = ref.read(receiptsProvider).selectedReceiptIds.length;

    final confirmed = await ConfirmationDialogs.showBulkDeleteConfirmation(
      currentContext,
      count,
    );

    if (confirmed && mounted) {
      await receiptsNotifier.bulkDeleteReceipts();
    }
  }

  void _handleShare(String format) async {
    final render = _shareTriggerKey.currentContext?.findRenderObject();
    final origin = render is RenderBox && render.attached && render.hasSize
        ? render.localToGlobal(Offset.zero) & render.size
        : null;
    if (origin == null || !origin.isFinite || origin.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not open sharing. Reopen the menu and try again.',
            ),
          ),
        );
      }
      return;
    }
    await _handleExport(
      format,
      saveToPhone: false,
      sharePositionOrigin: origin,
    );
  }

  void _handleSaveToPhone(String format) async {
    await _handleExport(format, saveToPhone: true);
  }

  Future<void> _handleExport(
    String format, {
    required bool saveToPhone,
    Rect? sharePositionOrigin,
  }) async {
    setState(() {
      isExporting = true;
      _activeExportAction = saveToPhone ? 'save' : 'share';
    });

    final receiptsState = ref.read(receiptsProvider);
    final selectedReceipts = receiptsState.receipts
        .where(
          (receipt) => receiptsState.selectedReceiptIds.contains(receipt.id),
        )
        .toList();

    try {
      final bool completed;
      if (saveToPhone) {
        completed = await ExportService.saveToPhone(selectedReceipts, format);
      } else {
        completed = await _shareReceipts(
          format,
          selectedReceipts,
          sharePositionOrigin: sharePositionOrigin,
        );
      }

      if (!mounted || !completed) {
        return;
      }

      final formatLabel = format == 'excel' ? 'Excel' : format.toUpperCase();
      final count = selectedReceipts.length;
      final selection = count == 1 ? '1 receipt' : '$count receipts';
      final message = saveToPhone
          ? 'Saved $selection as $formatLabel to your phone'
          : 'Shared $selection as $formatLabel';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Theme.of(context).colorScheme.primary,
        ),
      );
    } catch (error) {
      if (mounted) {
        final actionLabel = saveToPhone ? 'Save' : 'Share';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$actionLabel failed: $error'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          isExporting = false;
          _activeExportAction = null;
        });
      }
    }
  }

  Future<bool> _shareReceipts(
    String format,
    List<ReceiptModel> selectedReceipts, {
    Rect? sharePositionOrigin,
  }) async {
    switch (format) {
      case 'pdf':
        return ExportService.exportToPDF(
          selectedReceipts,
          sharePositionOrigin: sharePositionOrigin,
        );
      case 'excel':
        return ExportService.exportToExcel(
          selectedReceipts,
          sharePositionOrigin: sharePositionOrigin,
        );
      case 'csv':
        return ExportService.exportToCSV(
          selectedReceipts,
          sharePositionOrigin: sharePositionOrigin,
        );
      default:
        throw ArgumentError.value(
          format,
          'format',
          'Unsupported export format',
        );
    }
  }
}
