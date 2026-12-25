import 'package:flutter/material.dart';

import '../models/invoice.dart';
import '../services/app_settings_service.dart';
import '../services/pdf_service.dart';
import '../services/thermal_print_service.dart';
import '../theme/app_theme.dart';

String _formatAmount(double value) {
  if (value.abs() < 0.0001) return '0';
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

// ==================== نافذة تعديل صنف داخل الفاتورة ====================

class EditInvoiceItemDialog extends StatefulWidget {
  final InvoiceItem item;

  const EditInvoiceItemDialog({super.key, required this.item});

  @override
  State<EditInvoiceItemDialog> createState() => _EditInvoiceItemDialogState();
}

class _EditInvoiceItemDialogState extends State<EditInvoiceItemDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _qtyController;
  late final TextEditingController _priceController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.item.itemName);
    _qtyController =
        TextEditingController(text: _formatAmount(widget.item.qty));
    _priceController =
        TextEditingController(text: _formatAmount(widget.item.price));
  }

  @override
  void dispose() {
    _nameController.dispose();
    _qtyController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  void _confirm() {
    final isAr = AppSettingsService.instance.isArabic;
    final name = _nameController.text.trim();
    final qty = AppSettingsService.parseFlexibleDouble(_qtyController.text);
    final price = AppSettingsService.parseFlexibleDouble(_priceController.text);

    if (name.isEmpty) {
      setState(() {
        _errorText = isAr ? 'يرجى إدخال اسم الصنف' : 'Enter item name';
      });
      return;
    }
    if (qty == null || qty < 0) {
      setState(() {
        _errorText = isAr ? 'الكمية غير صحيحة' : 'Invalid quantity';
      });
      return;
    }
    if (price == null || price < 0) {
      setState(() {
        _errorText = isAr ? 'السعر غير صحيح' : 'Invalid price';
      });
      return;
    }

    Navigator.pop(
      context,
      InvoiceItem(
        id: widget.item.id,
        invoiceId: widget.item.invoiceId,
        itemName: name,
        qty: qty,
        price: price,
        subtotal: qty * price,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;
    final isAr = settings.isArabic;
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;

    return AlertDialog(
      backgroundColor: AppTheme.surfaceOf(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        isAr ? 'تعديل الصنف' : 'Edit Item',
        style: TextStyle(
          color: primaryAccent,
          fontWeight: FontWeight.bold,
          fontSize: 17,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            decoration: InputDecoration(
              labelText: isAr ? 'اسم الصنف' : 'Item Name',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _qtyController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: isAr ? 'الكمية' : 'Quantity',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _priceController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: isAr ? 'السعر' : 'Price',
                    suffixText: settings.currency,
                  ),
                ),
              ),
            ],
          ),
          if (_errorText != null) ...[
            const SizedBox(height: 8),
            Text(
              _errorText!,
              style: const TextStyle(
                color: AppTheme.danger,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: Text(isAr ? 'إلغاء' : 'Cancel'),
        ),
        ElevatedButton(
          onPressed: _confirm,
          child: Text(isAr ? 'تحديث' : 'Update'),
        ),
      ],
    );
  }
}

// ==================== نافذة نجاح الحفظ والربط بالشاشات ====================

class InvoiceSavedDialog extends StatefulWidget {
  final Invoice invoice;
  final List<InvoiceItem> items;
  final bool isEditing;
  final void Function(String message) onError;

  const InvoiceSavedDialog({
    super.key,
    required this.invoice,
    required this.items,
    required this.isEditing,
    required this.onError,
  });

  @override
  State<InvoiceSavedDialog> createState() => _InvoiceSavedDialogState();
}

class _InvoiceSavedDialogState extends State<InvoiceSavedDialog> {
  bool _isBusy = false;

  Future<void> _sharePdf() async {
    setState(() => _isBusy = true);
    try {
      await PdfService.shareInvoicePdf(
        invoice: widget.invoice,
        items: widget.items,
      );
    } catch (e) {
      widget.onError(
        AppSettingsService.instance.isArabic
            ? 'تعذر مشاركة PDF: $e'
            : 'PDF share failed: $e',
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _printPdf() async {
    setState(() => _isBusy = true);
    try {
      await PdfService.printInvoicePdf(
        invoice: widget.invoice,
        items: widget.items,
      );
    } catch (e) {
      widget.onError(
        AppSettingsService.instance.isArabic
            ? 'تعذر طباعة PDF: $e'
            : 'PDF print failed: $e',
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _printThermal() async {
    setState(() => _isBusy = true);
    try {
      final paperWidth =
          AppSettingsService.instance.thermalPaperWidth == 'mm58'
              ? ThermalPaperWidth.mm58
              : ThermalPaperWidth.mm80;
      await ThermalPrintService.printReceipt(
        invoice: widget.invoice,
        items: widget.items,
        paperWidth: paperWidth,
      );
    } catch (e) {
      widget.onError(
        AppSettingsService.instance.isArabic
            ? 'تعذر الطباعة الحرارية: $e'
            : 'Thermal print failed: $e',
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;
    final isAr = settings.isArabic;
    final inv = widget.invoice;
    final netTotal = inv.total - inv.discount;
    final hasRemaining = inv.remaining > 0.0001;

    return AlertDialog(
      backgroundColor: AppTheme.surfaceOf(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Row(
        children: [
          const Icon(Icons.check_circle_rounded, color: AppTheme.success),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.isEditing
                  ? (isAr ? 'تم تحديث الفاتورة' : 'Invoice Updated')
                  : (isAr ? 'تم حفظ الفاتورة' : 'Invoice Saved'),
              style: const TextStyle(
                color: AppTheme.success,
                fontWeight: FontWeight.bold,
                fontSize: 17,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.backgroundOf(context),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.borderOf(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr
                        ? 'رقم الفاتورة: #${inv.id} • ${inv.traderName}'
                        : 'Invoice #${inv.id} • ${inv.traderName}',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimaryOf(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isAr
                        ? 'الصافي: ${_formatAmount(netTotal)} ${settings.currency}'
                        : 'Net: ${_formatAmount(netTotal)} ${settings.currency}',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textPrimaryOf(context),
                    ),
                  ),
                  if (hasRemaining) ...[
                    const SizedBox(height: 2),
                    Text(
                      isAr
                          ? 'المتبقي الآجل: ${_formatAmount(inv.remaining)} ${settings.currency}'
                          : 'Remaining Credit: ${_formatAmount(inv.remaining)} ${settings.currency}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.danger,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (hasRemaining) ...[
              const SizedBox(height: 8),
              Text(
                isAr
                    ? 'أُدرجت الفاتورة تلقائياً في تبويب «الفواتير الآجلة» داخل التحصيل والمديونية.'
                    : 'Added automatically to Open Invoices under Payments & Debt.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondaryOf(context),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isBusy ? null : _sharePdf,
                    icon: const Icon(Icons.share_rounded, size: 17),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(isAr ? 'مشاركة PDF' : 'Share PDF'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isBusy ? null : _printPdf,
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(isAr ? 'طباعة PDF' : 'Print PDF'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _isBusy ? null : _printThermal,
                icon: const Icon(Icons.print_rounded, size: 18),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(isAr ? 'طباعة حرارية' : 'Thermal Print'),
                ),
              ),
            ),
            if (hasRemaining) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.success,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _isBusy
                      ? null
                      : () => Navigator.pop(context, 'open_tx'),
                  icon: const Icon(
                    Icons.account_balance_wallet_rounded,
                    size: 18,
                  ),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      isAr
                          ? 'الذهاب للتحصيل والمديونية'
                          : 'Go to Payments & Debt',
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (!widget.isEditing)
          OutlinedButton(
            onPressed: _isBusy ? null : () => Navigator.pop(context, 'new'),
            child: Text(isAr ? 'فاتورة جديدة' : 'New Invoice'),
          ),
        ElevatedButton(
          onPressed: _isBusy ? null : () => Navigator.pop(context, 'close'),
          child: Text(isAr ? 'إغلاق' : 'Close'),
        ),
      ],
    );
  }
}