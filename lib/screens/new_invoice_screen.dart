import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../database/db_helper.dart';
import '../models/invoice.dart';
import '../models/item.dart';
import '../models/trader.dart';
import '../services/app_settings_service.dart';
import '../services/device_auth_service.dart';
import '../services/pdf_service.dart';
import '../services/thermal_print_service.dart';
import '../theme/app_theme.dart';
import '../widgets/invoice_dialogs.dart';
import '../widgets/invoice_ledger_sheet.dart';
import 'transactions_screen.dart';

String _formatAmount(double value) {
  if (value.abs() < 0.0001) return '0';
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

String _formatDate(DateTime date) {
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

DateTime _parseDate(String raw) {
  final parts = raw.split('-');
  if (parts.length == 3) {
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y != null && m != null && d != null) {
      return DateTime(y, m, d);
    }
  }
  return DateTime.now();
}

class NewInvoiceScreen extends StatefulWidget {
  final Invoice? existingInvoice;
  final List<InvoiceItem>? existingItems;

  const NewInvoiceScreen({
    super.key,
    this.existingInvoice,
    this.existingItems,
  });

  @override
  State<NewInvoiceScreen> createState() => _NewInvoiceScreenState();
}

class _NewInvoiceScreenState extends State<NewInvoiceScreen> {
  final TextEditingController _traderNameController = TextEditingController();
  final FocusNode _traderFocusNode = FocusNode();

  final TextEditingController _itemNameController = TextEditingController();
  final FocusNode _itemFocusNode = FocusNode();

  final TextEditingController _qtyController = TextEditingController();
  final FocusNode _qtyFocusNode = FocusNode();

  final TextEditingController _priceController = TextEditingController();
  final TextEditingController _paidController =
      TextEditingController(text: '0');

  String _traderType = 'عميل'; // 'عميل' | 'مورد'
  String _paymentType = 'نقدي'; // 'نقدي' | 'آجل'
  DateTime _selectedDate = DateTime.now();

  List<Trader> _traders = [];
  List<ItemModel> _itemsCatalog = [];
  final List<InvoiceItem> _invoiceItems = [];

  int? _selectedRowIndex; // عند لمس أي صف يتحول الزر إلى "تعديل" ويظهر زر الحذف
  bool _isSaving = false;
  bool _isDeletingInvoice = false;
  bool _savedAndClosing = false;

  bool get _isEditing => widget.existingInvoice != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingInvoice;
    if (existing != null) {
      _traderType = existing.traderType;
      _traderNameController.text = existing.traderName;
      _paymentType = existing.paymentType;
      _selectedDate = _parseDate(existing.date);
      _paidController.text = _formatAmount(existing.paid);
      if (widget.existingItems != null) {
        _invoiceItems.addAll(
          widget.existingItems!.map(
            (item) => InvoiceItem(
              id: item.id,
              invoiceId: item.invoiceId,
              itemName: item.itemName,
              qty: item.qty,
              price: item.price,
              subtotal: item.subtotal,
            ),
          ),
        );
      }
    } else {
      _paymentType = AppSettingsService.instance.defaultPaymentType;
    }
    _loadInitialData();
  }

  @override
  void dispose() {
    _traderNameController.dispose();
    _traderFocusNode.dispose();
    _itemNameController.dispose();
    _itemFocusNode.dispose();
    _qtyController.dispose();
    _qtyFocusNode.dispose();
    _priceController.dispose();
    _paidController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    try {
      final traders = await DBHelper.instance.getAllTraders();
      final items = await DBHelper.instance.getAllItems();
      if (!mounted) return;
      setState(() {
        _traders = traders;
        _itemsCatalog = items;
      });
    } catch (e) {
      if (!mounted) return;
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'تعذر تحميل قوائم التجار والأصناف: $e'
            : 'Failed to load traders and items: $e',
        isError: true,
      );
    }
  }

  double get _total {
    double sum = 0.0;
    for (final item in _invoiceItems) {
      sum += item.subtotal;
    }
    return sum;
  }

  double get _totalQty {
    double sum = 0.0;
    for (final item in _invoiceItems) {
      sum += item.qty;
    }
    return sum;
  }

  bool get _hasZeroQtyItem =>
      _invoiceItems.any((item) => item.qty <= 0.0001);

  double get _netTotal => _total;

  double get _rawPaid {
    if (_paymentType == 'نقدي') return _netTotal;
    return AppSettingsService.parseFlexibleDouble(_paidController.text) ?? 0.0;
  }

  double get _paid => _rawPaid < 0 ? 0.0 : _rawPaid;

  double get _remaining {
    if (_paymentType == 'نقدي') return 0.0;
    final rem = _netTotal - _paid;
    return rem < 0.0001 ? 0.0 : rem;
  }

  bool get _hasUnsavedData {
    if (_savedAndClosing) return false;
    if (_isEditing) return true;
    return _invoiceItems.isNotEmpty ||
        _traderNameController.text.trim().isNotEmpty;
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppTheme.danger : AppTheme.primaryDark,
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      locale: AppSettingsService.instance.locale,
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
    }
  }

  // لمس أي صف في الجدول يحمّله إلى الحقول العلوية للتعديل أو الحذف
  void _onSelectRow(int index) {
    if (_selectedRowIndex == index) {
      _clearItemSelection();
      return;
    }
    final item = _invoiceItems[index];
    setState(() {
      _selectedRowIndex = index;
      _itemNameController.text = item.itemName;
      _qtyController.text = _formatAmount(item.qty);
      _priceController.text = _formatAmount(item.price);
    });
  }

  void _clearItemSelection() {
    setState(() {
      _selectedRowIndex = null;
      _itemNameController.clear();
      _qtyController.clear();
      _priceController.clear();
    });
  }

  // زر "أضف" أو "تعديل" حسب حالة التحديد
  void _addOrUpdateItem() {
    final isAr = AppSettingsService.instance.isArabic;
    final name = _itemNameController.text.trim();
    final qty = AppSettingsService.parseFlexibleDouble(_qtyController.text);
    final price = AppSettingsService.parseFlexibleDouble(_priceController.text);

    if (name.isEmpty) {
      _showSnack(
        isAr ? 'يرجى إدخال اسم الصنف' : 'Please enter item name',
        isError: true,
      );
      return;
    }
    if (qty == null || qty < 0) {
      _showSnack(
        isAr ? 'يرجى إدخال كمية صحيحة' : 'Enter a valid quantity',
        isError: true,
      );
      return;
    }
    if (_selectedRowIndex == null && qty <= 0) {
      _showSnack(
        isAr ? 'يرجى إدخال كمية أكبر من صفر' : 'Enter a quantity greater than 0',
        isError: true,
      );
      return;
    }
    if (price == null || price < 0) {
      _showSnack(
        isAr ? 'يرجى إدخال سعر صحيح' : 'Enter a valid price',
        isError: true,
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      if (_selectedRowIndex != null &&
          _selectedRowIndex! >= 0 &&
          _selectedRowIndex! < _invoiceItems.length) {
        final old = _invoiceItems[_selectedRowIndex!];
        _invoiceItems[_selectedRowIndex!] = InvoiceItem(
          id: old.id,
          invoiceId: old.invoiceId,
          itemName: name,
          qty: qty,
          price: price,
          subtotal: qty * price,
        );
        _selectedRowIndex = null;
      } else {
        _invoiceItems.add(
          InvoiceItem(
            invoiceId: widget.existingInvoice?.id ?? 0,
            itemName: name,
            qty: qty,
            price: price,
            subtotal: qty * price,
          ),
        );
      }
      _itemNameController.clear();
      _qtyController.clear();
      _priceController.clear();
      if (_paymentType == 'نقدي') {
        _paidController.text = _formatAmount(_netTotal);
      }
    });
  }

  void _deleteSelectedRow() {
    final idx = _selectedRowIndex;
    if (idx == null || idx < 0 || idx >= _invoiceItems.length) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _invoiceItems.removeAt(idx);
      _selectedRowIndex = null;
      _itemNameController.clear();
      _qtyController.clear();
      _priceController.clear();
      if (_paymentType == 'نقدي') {
        _paidController.text = _formatAmount(_netTotal);
      }
    });
  }

  /// الحذف المركزي للفاتورة بالكامل (محمي بقفل الهاتف ويعكس الرصيد ويحدّث كل الشاشات)
  Future<void> _confirmDeleteEntireInvoice() async {
    final existing = widget.existingInvoice;
    if (existing == null || existing.id == null || _isDeletingInvoice) return;

    final isAr = AppSettingsService.instance.isArabic;
    final authResult =
        await DeviceAuthService.instance.confirmDeleteWithDeviceLock(
      reason: isAr
          ? 'أدخل رمز الهاتف أو النمط لتأكيد حذف الفاتورة #${existing.id}'
          : 'Authenticate to delete invoice #${existing.id}',
    );
    if (!authResult.isSuccess) {
      _showSnack(
        authResult.message ??
            (isAr ? 'تم إلغاء التحقق.' : 'Authentication cancelled.'),
        isError: true,
      );
      return;
    }

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceOf(dialogContext),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Row(
            children: [
              const Icon(Icons.delete_forever_rounded, color: AppTheme.danger),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr
                      ? 'حذف الفاتورة #${existing.id}'
                      : 'Delete Invoice #${existing.id}',
                  style: const TextStyle(
                    color: AppTheme.danger,
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            isAr
                ? 'سيتم حذف الفاتورة بالكامل من جميع الشاشات وعكس أي مبلغ آجل متبقٍ من رصيد "${existing.traderName}".\nهل تريد المتابعة؟'
                : 'This invoice will be permanently deleted across all screens and any remaining credit reversed from "${existing.traderName}". Continue?',
            style: TextStyle(
              fontSize: 13.5,
              color: AppTheme.textPrimaryOf(dialogContext),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(isAr ? 'إلغاء' : 'Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(isAr ? 'تأكيد الحذف' : 'Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isDeletingInvoice = true);
    try {
      await DBHelper.instance.deleteInvoice(existing.id!);
      if (!mounted) return;
      setState(() => _savedAndClosing = true);
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isDeletingInvoice = false);
      _showSnack(
        isAr ? 'تعذر حذف الفاتورة: $e' : 'Failed to delete invoice: $e',
        isError: true,
      );
    }
  }

  Invoice _buildPreviewInvoice() {
    final net = _netTotal;
    final paidVal = _paymentType == 'نقدي' ? net : _paid;
    final remVal = _paymentType == 'نقدي' ? 0.0 : _remaining;
    return Invoice(
      id: widget.existingInvoice?.id,
      traderId: widget.existingInvoice?.traderId ?? 0,
      traderName: _traderNameController.text.trim().isEmpty
          ? '—'
          : _traderNameController.text.trim(),
      traderType: _traderType,
      date: _formatDate(_selectedDate),
      total: _total,
      discount: 0.0,
      paid: paidVal,
      remaining: remVal,
      paymentType: _paymentType,
    );
  }

  Future<void> _quickPrintPdf({bool share = false}) async {
    if (_invoiceItems.isEmpty) {
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'أضف أصنافاً للفاتورة أولاً'
            : 'Add items to the invoice first',
        isError: true,
      );
      return;
    }
    try {
      final inv = _buildPreviewInvoice();
      if (share) {
        await PdfService.shareInvoicePdf(invoice: inv, items: _invoiceItems);
      } else {
        await PdfService.printInvoicePdf(invoice: inv, items: _invoiceItems);
      }
    } catch (e) {
      _showSnack('تعذر تشغيل PDF: $e', isError: true);
    }
  }

  Future<void> _quickPrintThermal() async {
    if (_invoiceItems.isEmpty) {
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'أضف أصنافاً للفاتورة أولاً'
            : 'Add items to the invoice first',
        isError: true,
      );
      return;
    }
    try {
      final paperWidth =
          AppSettingsService.instance.thermalPaperWidth == 'mm58'
              ? ThermalPaperWidth.mm58
              : ThermalPaperWidth.mm80;
      await ThermalPrintService.printReceipt(
        invoice: _buildPreviewInvoice(),
        items: _invoiceItems,
        paperWidth: paperWidth,
      );
    } catch (e) {
      _showSnack('تعذر الطباعة الحرارية: $e', isError: true);
    }
  }

  // نافذة الدفع والحفظ عند الضغط على زر "دفع"
  Future<void> _openPaymentSheet() async {
    FocusScope.of(context).unfocus();
    final isAr = AppSettingsService.instance.isArabic;

    if (_traderNameController.text.trim().isEmpty) {
      _showSnack(
        isAr ? 'يرجى إدخال اسم $_traderType' : 'Please enter trader name',
        isError: true,
      );
      return;
    }
    if (_invoiceItems.isEmpty) {
      _showSnack(
        isAr
            ? 'يرجى إضافة صنف واحد على الأقل'
            : 'Please add at least one item',
        isError: true,
      );
      return;
    }
    if (_hasZeroQtyItem) {
      _showSnack(
        isAr
            ? 'يوجد صنف بكمية 0؛ عدّل كميته أو احذفه قبل الحفظ'
            : 'An item has 0 quantity; update or delete it first',
        isError: true,
      );
      return;
    }

    if (_paymentType == 'نقدي') {
      _paidController.text = _formatAmount(_netTotal);
    }

    final shouldSave = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceOf(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        final settings = AppSettingsService.instance;
        final showSyp = settings.shouldShowSypEquivalent;
        final primaryAccent = AppTheme.isDark(sheetContext)
            ? AppTheme.primaryLight
            : AppTheme.primary;

        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final paidVal = _paymentType == 'نقدي'
                ? _netTotal
                : (AppSettingsService.parseFlexibleDouble(
                          _paidController.text,
                        ) ??
                        0.0)
                    .clamp(0.0, double.infinity);
            final remVal = _paymentType == 'نقدي'
                ? 0.0
                : (_netTotal - paidVal < 0.0001 ? 0.0 : _netTotal - paidVal);

            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                MediaQuery.of(sheetContext).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isAr ? 'الدفع وحفظ الفاتورة' : 'Payment & Save',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.bold,
                          color: primaryAccent,
                        ),
                      ),
                      Text(
                        '${_formatAmount(_netTotal)} ${settings.currency}',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPrimaryOf(sheetContext),
                        ),
                      ),
                    ],
                  ),
                  if (showSyp)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        '≈ ${settings.formatSypEquivalent(_netTotal)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: primaryAccent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: Center(child: Text(isAr ? 'نقدي' : 'Cash')),
                          selected: _paymentType == 'نقدي',
                          onSelected: (_) {
                            setSheetState(() {
                              _paymentType = 'نقدي';
                              _paidController.text = _formatAmount(_netTotal);
                            });
                            setState(() {});
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ChoiceChip(
                          label: Center(child: Text(isAr ? 'آجل' : 'Credit')),
                          selected: _paymentType == 'آجل',
                          onSelected: (_) {
                            setSheetState(() {
                              _paymentType = 'آجل';
                              if (!_isEditing) _paidController.text = '0';
                            });
                            setState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_paymentType == 'آجل') ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _paidController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setSheetState(() {}),
                      decoration: InputDecoration(
                        labelText: isAr ? 'المبلغ المدفوع' : 'Paid Amount',
                        suffixText: settings.currency,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isAr ? 'المتبقي الآجل:' : 'Remaining:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textSecondaryOf(sheetContext),
                          ),
                        ),
                        Text(
                          '${_formatAmount(remVal)} ${settings.currency}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.danger,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.success,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 0,
                        ),
                      ),
                      onPressed: () => Navigator.pop(sheetContext, true),
                      icon: const Icon(Icons.save_rounded),
                      label: Text(
                        _isEditing
                            ? (isAr ? 'حفظ التعديلات' : 'Save Changes')
                            : (isAr ? 'تأكيد وحفظ الفاتورة' : 'Confirm & Save'),
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (shouldSave == true && mounted) {
      await _saveInvoice();
    }
  }

  Future<void> _confirmExitIfNeeded() async {
    final isAr = AppSettingsService.instance.isArabic;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceOf(dialogContext),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: AppTheme.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr
                      ? (_isEditing ? 'مغادرة التعديل' : 'مغادرة الفاتورة')
                      : (_isEditing ? 'Discard Changes?' : 'Discard Invoice?'),
                  style: const TextStyle(
                    color: AppTheme.warning,
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            isAr
                ? 'لديك بيانات غير محفوظة. هل تريد الخروج وتجاهلها؟'
                : 'You have unsaved data. Leave and discard it?',
            style: TextStyle(
              fontSize: 13.5,
              color: AppTheme.textPrimaryOf(dialogContext),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(isAr ? 'البقاء' : 'Stay'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(isAr ? 'خروج وتجاهل' : 'Discard'),
            ),
          ],
        );
      },
    );

    if (leave == true && mounted) {
      setState(() => _savedAndClosing = true);
      Navigator.pop(context);
    }
  }

  Future<void> _resetForNewInvoice() async {
    setState(() {
      _traderNameController.clear();
      _itemNameController.clear();
      _qtyController.clear();
      _priceController.clear();
      _paidController.text = '0';
      _invoiceItems.clear();
      _selectedRowIndex = null;
      _paymentType = AppSettingsService.instance.defaultPaymentType;
      _selectedDate = DateTime.now();
      _savedAndClosing = false;
    });
    await _loadInitialData();
  }

  Future<void> _saveInvoice() async {
    final isAr = AppSettingsService.instance.isArabic;
    final traderName = _traderNameController.text.trim();

    if (_paymentType == 'آجل') {
      final parsedPaid =
          AppSettingsService.parseFlexibleDouble(_paidController.text) ?? 0.0;
      if (parsedPaid < 0 || parsedPaid > _netTotal + 0.0001) {
        _showSnack(
          isAr
              ? 'المبلغ المدفوع يجب أن يكون بين 0 والصافي المطلوب'
              : 'Paid amount must be between 0 and net total',
          isError: true,
        );
        return;
      }
    }

    setState(() => _isSaving = true);

    try {
      final totalValue = _total;
      const discountValue = 0.0;
      final netValue = _netTotal;
      final paidValue = _paymentType == 'نقدي' ? netValue : _paid;
      final remainingValue = _remaining;
      final dateStr = _formatDate(_selectedDate);
      final itemsCopy = List<InvoiceItem>.from(_invoiceItems);
      final existing = widget.existingInvoice;

      final db = await DBHelper.instance.database;

      final Invoice savedInvoice = await db.transaction<Invoice>((txn) async {
        if (existing != null && existing.remaining > 0.0001) {
          final oldTraderRows = await txn.query(
            'traders',
            where: 'id = ?',
            whereArgs: [existing.traderId],
            limit: 1,
          );
          if (oldTraderRows.isNotEmpty) {
            final oldBalance =
                (oldTraderRows.first['balance'] as num?)?.toDouble() ?? 0.0;
            final revertedBalance = (oldBalance - existing.remaining) < 0.0001
                ? 0.0
                : (oldBalance - existing.remaining);
            await txn.update(
              'traders',
              {'balance': revertedBalance},
              where: 'id = ?',
              whereArgs: [existing.traderId],
            );
          }
        }

        final traderRows = await txn.query(
          'traders',
          where: 'name = ? AND type = ?',
          whereArgs: [traderName, _traderType],
          limit: 1,
        );

        int traderId;
        if (traderRows.isEmpty) {
          traderId = await txn.insert(
            'traders',
            Trader(
              name: traderName,
              type: _traderType,
              phone: '',
              balance: remainingValue,
            ).toMap(),
          );
        } else {
          traderId = (traderRows.first['id'] as int?) ?? 0;
          final currentBalance =
              (traderRows.first['balance'] as num?)?.toDouble() ?? 0.0;
          if (remainingValue > 0.0001) {
            await txn.update(
              'traders',
              {'balance': currentBalance + remainingValue},
              where: 'id = ?',
              whereArgs: [traderId],
            );
          }
        }

        for (final item in itemsCopy) {
          final trimmedName = item.itemName.trim();
          if (trimmedName.isEmpty) continue;
          final existingItem = await txn.query(
            'items',
            where: 'name = ?',
            whereArgs: [trimmedName],
            limit: 1,
          );
          if (existingItem.isEmpty) {
            await txn.insert(
              'items',
              {'name': trimmedName, 'last_price': item.price},
            );
          } else {
            await txn.update(
              'items',
              {'last_price': item.price},
              where: 'name = ?',
              whereArgs: [trimmedName],
            );
          }
        }

        if (existing != null && existing.id != null) {
          final invoiceId = existing.id!;
          final updatedInvoice = Invoice(
            id: invoiceId,
            traderId: traderId,
            traderName: traderName,
            traderType: _traderType,
            date: dateStr,
            total: totalValue,
            discount: discountValue,
            paid: paidValue,
            remaining: remainingValue,
            paymentType: _paymentType,
          );

          await txn.update(
            'invoices',
            updatedInvoice.toMap(),
            where: 'id = ?',
            whereArgs: [invoiceId],
          );
          await txn.delete(
            'invoice_items',
            where: 'invoice_id = ?',
            whereArgs: [invoiceId],
          );
          for (final item in itemsCopy) {
            await txn.insert('invoice_items', {
              'invoice_id': invoiceId,
              'item_name': item.itemName,
              'qty': item.qty,
              'price': item.price,
              'subtotal': item.subtotal,
            });
          }

          return updatedInvoice;
        } else {
          final invoice = Invoice(
            traderId: traderId,
            traderName: traderName,
            traderType: _traderType,
            date: dateStr,
            total: totalValue,
            discount: discountValue,
            paid: paidValue,
            remaining: remainingValue,
            paymentType: _paymentType,
          );

          final savedId = await txn.insert('invoices', invoice.toMap());
          for (final item in itemsCopy) {
            await txn.insert('invoice_items', {
              'invoice_id': savedId,
              'item_name': item.itemName,
              'qty': item.qty,
              'price': item.price,
              'subtotal': item.subtotal,
            });
          }

          return Invoice(
            id: savedId,
            traderId: traderId,
            traderName: traderName,
            traderType: _traderType,
            date: dateStr,
            total: totalValue,
            discount: discountValue,
            paid: paidValue,
            remaining: remainingValue,
            paymentType: _paymentType,
          );
        }
      });

      // إطلاق إشعار التحديث المركزي لكل الشاشات
      DBHelper.instance.notifyDataChanged();

      if (!mounted) return;
      await _showSavedDialog(savedInvoice, itemsCopy);
    } catch (e) {
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'حدث خطأ أثناء حفظ الفاتورة: $e'
            : 'Error saving invoice: $e',
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _showSavedDialog(
    Invoice savedInvoice,
    List<InvoiceItem> items,
  ) async {
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => InvoiceSavedDialog(
        invoice: savedInvoice,
        items: items,
        isEditing: _isEditing,
        onError: (msg) => _showSnack(msg, isError: true),
      ),
    );

    if (!mounted) return;

    if (action == 'new' && !_isEditing) {
      await _resetForNewInvoice();
      return;
    }

    setState(() => _savedAndClosing = true);
    if (action == 'open_tx') {
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => TransactionsScreen(
            initialTraderType: savedInvoice.traderType,
            initialTab: 0,
          ),
        ),
      );
      return;
    }

    Navigator.pop(context, true);
  }

  InputDecoration _compactDecoration(
    BuildContext context, {
    required String hint,
    Widget? suffixIcon,
  }) {
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;
    return InputDecoration(
      hintText: hint,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: primaryAccent.withValues(alpha: 0.65)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: primaryAccent.withValues(alpha: 0.65)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: primaryAccent, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final isAr = settings.isArabic;
        final isDark = AppTheme.isDark(context);
        final primaryAccent = isDark ? AppTheme.primaryLight : AppTheme.primary;
        final isRowSelected = _selectedRowIndex != null;
        final isKeyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
        final filteredTraders =
            _traders.where((t) => t.type == _traderType).toList();
        final titleText = _traderNameController.text.trim().isNotEmpty
            ? '${_traderNameController.text.trim()}${_isEditing ? ' (${widget.existingInvoice!.id})' : ''}'
            : (_isEditing
                ? (isAr
                    ? 'تعديل فاتورة (${widget.existingInvoice!.id})'
                    : 'Edit Invoice (${widget.existingInvoice!.id})')
                : (isAr ? 'فاتورة جديدة' : 'New Invoice'));

        return PopScope(
          canPop: !_hasUnsavedData,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) {
              _confirmExitIfNeeded();
            }
          },
          child: Scaffold(
            resizeToAvoidBottomInset: true,
            appBar: AppBar(
              title: Text(titleText),
              actions: [
                if (_isEditing)
                  IconButton(
                    icon: _isDeletingInvoice
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.delete_forever_rounded),
                    tooltip: isAr ? 'حذف الفاتورة بالكامل' : 'Delete Invoice',
                    onPressed: _isDeletingInvoice
                        ? null
                        : _confirmDeleteEntireInvoice,
                  ),
              ],
            ),
            body: Column(
              children: [
                // ==================== 1. الشريط العلوي المدمج (التاجر + النوع + التاريخ) ====================
                Container(
                  padding: EdgeInsets.fromLTRB(
                    10,
                    isKeyboardOpen ? 5 : 8,
                    10,
                    isKeyboardOpen ? 4 : 6,
                  ),
                  color: AppTheme.surfaceOf(context),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          // اسم التاجر
                          Expanded(
                            flex: 4,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isAr ? 'اسم التاجر' : 'Trader',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: AppTheme.textSecondaryOf(context),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    return RawAutocomplete<Trader>(
                                      textEditingController:
                                          _traderNameController,
                                      focusNode: _traderFocusNode,
                                      displayStringForOption: (t) => t.name,
                                      optionsBuilder: (val) {
                                        final q = val.text.trim().toLowerCase();
                                        if (q.isEmpty) return filteredTraders;
                                        return filteredTraders.where(
                                          (t) =>
                                              t.name.toLowerCase().contains(q),
                                        );
                                      },
                                      onSelected: (t) {
                                        setState(() {
                                          _traderNameController.text = t.name;
                                        });
                                      },
                                      fieldViewBuilder: (
                                        ctx,
                                        ctrl,
                                        node,
                                        onSub,
                                      ) {
                                        return TextField(
                                          controller: ctrl,
                                          focusNode: node,
                                          onChanged: (_) => setState(() {}),
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                          ),
                                          decoration: _compactDecoration(
                                            context,
                                            hint: isAr ? 'الاسم' : 'Name',
                                          ),
                                        );
                                      },
                                      optionsViewBuilder:
                                          (ctx, onSel, options) {
                                        return Align(
                                          alignment:
                                              AlignmentDirectional.topStart,
                                          child: Material(
                                            elevation: 6,
                                            color: AppTheme.surfaceOf(context),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            child: SizedBox(
                                              width: constraints.maxWidth,
                                              height: 180,
                                              child: ListView.builder(
                                                padding: EdgeInsets.zero,
                                                itemCount: options.length,
                                                itemBuilder: (_, i) {
                                                  final t =
                                                      options.elementAt(i);
                                                  return ListTile(
                                                    dense: true,
                                                    title: Text(t.name),
                                                    onTap: () => onSel(t),
                                                  );
                                                },
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          // نوع التاجر
                          Expanded(
                            flex: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isAr ? 'النوع' : 'Type',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: AppTheme.textSecondaryOf(context),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Container(
                                  height: 38,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color:
                                          primaryAccent.withValues(alpha: 0.65),
                                    ),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      value: _traderType,
                                      isExpanded: true,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.textPrimaryOf(context),
                                      ),
                                      items: [
                                        DropdownMenuItem(
                                          value: 'عميل',
                                          child: Text(isAr ? 'عميل' : 'Cust'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'مورد',
                                          child: Text(isAr ? 'مورد' : 'Supp'),
                                        ),
                                      ],
                                      onChanged: (v) {
                                        if (v != null) {
                                          setState(() => _traderType = v);
                                        }
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          // تاريخ الفاتورة
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isAr ? 'تاريخ الفاتورة' : 'Date',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: AppTheme.textSecondaryOf(context),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                InkWell(
                                  onTap: _pickDate,
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    height: 38,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: primaryAccent
                                            .withValues(alpha: 0.65),
                                      ),
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        _formatDate(_selectedDate),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color:
                                              AppTheme.textPrimaryOf(context),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      SizedBox(height: isKeyboardOpen ? 4 : 6),

                      // ==================== 2. حقل الصنف ====================
                      LayoutBuilder(
                        builder: (context, constraints) {
                          return RawAutocomplete<ItemModel>(
                            textEditingController: _itemNameController,
                            focusNode: _itemFocusNode,
                            displayStringForOption: (i) => i.name,
                            optionsBuilder: (val) {
                              final q = val.text.trim().toLowerCase();
                              if (q.isEmpty) return _itemsCatalog;
                              return _itemsCatalog.where(
                                (i) => i.name.toLowerCase().contains(q),
                              );
                            },
                            onSelected: (item) {
                              setState(() {
                                _itemNameController.text = item.name;
                                if (settings.priceSuggestion == 'آخر سعر' &&
                                    item.lastPrice > 0) {
                                  _priceController.text =
                                      _formatAmount(item.lastPrice);
                                }
                              });
                              _qtyFocusNode.requestFocus();
                            },
                            fieldViewBuilder: (ctx, ctrl, node, onSub) {
                              return TextField(
                                controller: ctrl,
                                focusNode: node,
                                textInputAction: TextInputAction.next,
                                onSubmitted: (_) =>
                                    _qtyFocusNode.requestFocus(),
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: _compactDecoration(
                                  context,
                                  hint: isAr ? 'الصنف' : 'Item Name',
                                  suffixIcon: isRowSelected
                                      ? IconButton(
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                          ),
                                          tooltip:
                                              isAr ? 'إلغاء التحديد' : 'Cancel',
                                          onPressed: _clearItemSelection,
                                        )
                                      : null,
                                ),
                              );
                            },
                            optionsViewBuilder: (ctx, onSel, options) {
                              return Align(
                                alignment: AlignmentDirectional.topStart,
                                child: Material(
                                  elevation: 6,
                                  color: AppTheme.surfaceOf(context),
                                  borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(
                                    width: constraints.maxWidth,
                                    height: 190,
                                    child: ListView.builder(
                                      padding: EdgeInsets.zero,
                                      itemCount: options.length,
                                      itemBuilder: (_, i) {
                                        final item = options.elementAt(i);
                                        return ListTile(
                                          dense: true,
                                          title: Text(item.name),
                                          trailing: item.lastPrice > 0
                                              ? Text(
                                                  _formatAmount(item.lastPrice),
                                                )
                                              : null,
                                          onTap: () => onSel(item),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),

                      SizedBox(height: isKeyboardOpen ? 4 : 6),

                      // ==================== 3. الكمية + السعر + زر (أضف / تعديل) + زر الحذف ====================
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _qtyController,
                              focusNode: _qtyFocusNode,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              textInputAction: TextInputAction.next,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: _compactDecoration(
                                context,
                                hint: isAr ? 'الكمية' : 'Qty',
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _priceController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              textInputAction: TextInputAction.done,
                              textAlign: TextAlign.center,
                              onSubmitted: (_) => _addOrUpdateItem(),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: _compactDecoration(
                                context,
                                hint: isAr ? 'السعر' : 'Price',
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 3,
                            child: SizedBox(
                              height: 38,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isRowSelected
                                      ? AppTheme.success
                                      : primaryAccent,
                                  foregroundColor: Colors.white,
                                  minimumSize: Size.zero,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 0,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: _addOrUpdateItem,
                                icon: Icon(
                                  isRowSelected
                                      ? Icons.verified_rounded
                                      : Icons.playlist_add_rounded,
                                  size: 18,
                                ),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    isRowSelected
                                        ? (isAr ? 'تعديل' : 'Update')
                                        : (isAr ? 'أضف' : 'Add'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (isRowSelected) ...[
                            const SizedBox(width: 6),
                            SizedBox(
                              width: 38,
                              height: 38,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.danger,
                                  foregroundColor: Colors.white,
                                  minimumSize: Size.zero,
                                  padding: EdgeInsets.zero,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: _deleteSelectedRow,
                                child: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 20,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),

                // ==================== 4. جدول الفاتورة (المنتصف القابل للتمرير بدون Overflow) ====================
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final safeHeight = math.max(constraints.maxHeight, 130.0);
                        return SingleChildScrollView(
                          physics: const ClampingScrollPhysics(),
                          child: SizedBox(
                            height: safeHeight,
                            child: InvoiceLedgerSheet(
                              items: _invoiceItems,
                              selectedIndex: _selectedRowIndex,
                              onSelectRow: _onSelectRow,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),

                // ==================== 5. الشريط السفلي الثابت (الإجمالي + دفع + أزرار الطباعة) ====================
                SafeArea(
                  top: false,
                  child: Container(
                    padding: EdgeInsets.fromLTRB(
                      8,
                      isKeyboardOpen ? 4 : 6,
                      8,
                      isKeyboardOpen ? 5 : 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceOf(context),
                      border: Border(
                        top: BorderSide(
                          color: primaryAccent.withValues(alpha: 0.4),
                          width: 1.2,
                        ),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // سطر الإجمالي (الإجمالي | مجموع الكميات | المجموع الكلي)
                        Container(
                          decoration: BoxDecoration(
                            color: primaryAccent.withValues(
                              alpha: isDark ? 0.25 : 0.12,
                            ),
                            border: Border.all(
                              color: primaryAccent.withValues(alpha: 0.6),
                              width: 1.1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 4,
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    vertical: isKeyboardOpen ? 4 : 6,
                                  ),
                                  child: Text(
                                    isAr ? 'الإجمالي' : 'Total',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.textPrimaryOf(context),
                                    ),
                                  ),
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 28,
                                color: primaryAccent.withValues(alpha: 0.5),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  _formatAmount(_totalQty),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.textPrimaryOf(context),
                                  ),
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 28,
                                color: primaryAccent.withValues(alpha: 0.5),
                              ),
                              Expanded(
                                flex: 3,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Text(
                                      '${_formatAmount(_total)} ${settings.currency}',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.bold,
                                        color: primaryAccent,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: isKeyboardOpen ? 5 : 8),
                        // صف الأزرار السفلية: زر "دفع" + أيقونات الطباعة والمشاركة
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: SizedBox(
                                height: isKeyboardOpen ? 42 : 46,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.success,
                                    foregroundColor: Colors.white,
                                    minimumSize: Size.zero,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 0,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  onPressed:
                                      _isSaving ? null : _openPaymentSheet,
                                  icon: _isSaving
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.attach_money_rounded,
                                          size: 20,
                                        ),
                                  label: Text(
                                    isAr ? 'دفع' : 'Pay',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              onPressed: () => _quickPrintPdf(share: true),
                              tooltip: isAr ? 'مشاركة PDF' : 'Share PDF',
                              icon: const Icon(Icons.share_rounded),
                            ),
                            IconButton(
                              onPressed: () => _quickPrintPdf(share: false),
                              tooltip: isAr ? 'طباعة PDF' : 'Print PDF',
                              icon: const Icon(Icons.picture_as_pdf_rounded),
                            ),
                            IconButton(
                              onPressed: _quickPrintThermal,
                              tooltip:
                                  isAr ? 'طباعة حرارية' : 'Thermal Print',
                              icon: const Icon(Icons.print_rounded),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}