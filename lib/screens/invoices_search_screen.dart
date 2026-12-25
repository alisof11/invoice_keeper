import 'package:flutter/material.dart';

import '../database/db_helper.dart';
import '../models/invoice.dart';
import '../services/app_settings_service.dart';
import '../services/pdf_service.dart';
import '../theme/app_theme.dart';
import 'new_invoice_screen.dart';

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

Future<double?> _loadTraderBalance(int traderId) async {
  final db = await DBHelper.instance.database;
  final rows = await db.query(
    'traders',
    columns: ['balance'],
    where: 'id = ?',
    whereArgs: [traderId],
    limit: 1,
  );
  if (rows.isEmpty) return null;
  return (rows.first['balance'] as num?)?.toDouble() ?? 0.0;
}

Future<String> _settleInvoiceInDb({
  required Invoice invoice,
  required double amount,
  required String userNote,
  required bool isArabic,
}) async {
  final invoiceId = invoice.id;
  if (invoiceId == null) {
    throw Exception(isArabic ? 'رقم الفاتورة غير صالح' : 'Invalid invoice ID');
  }

  final db = await DBHelper.instance.database;
  final dateStr = _formatDate(DateTime.now());

  final msg = await db.transaction((txn) async {
    final invRows = await txn.query(
      'invoices',
      where: 'id = ?',
      whereArgs: [invoiceId],
      limit: 1,
    );
    if (invRows.isEmpty) {
      throw Exception(
        isArabic ? 'الفاتورة غير موجودة' : 'Invoice not found',
      );
    }

    final freshInv = Invoice.fromMap(invRows.first);
    if (freshInv.remaining <= 0.0001) {
      return isArabic
          ? 'هذه الفاتورة مسددة بالكامل مسبقاً'
          : 'This invoice is already fully settled';
    }

    final applied = amount < freshInv.remaining ? amount : freshInv.remaining;
    final newPaid = freshInv.paid + applied;
    final rawRemaining = freshInv.remaining - applied;
    final newRemaining = rawRemaining < 0.0001 ? 0.0 : rawRemaining;

    await txn.update(
      'invoices',
      {
        'paid': newPaid,
        'remaining': newRemaining,
      },
      where: 'id = ?',
      whereArgs: [invoiceId],
    );

    final List<String> noteParts = ['سداد فاتورة #$invoiceId'];
    final excess = amount - applied;
    if (excess > 0.0001) {
      noteParts.add('فائض للحساب العام: ${_formatAmount(excess)}');
    }
    if (userNote.trim().isNotEmpty) {
      noteParts.add(userNote.trim());
    }

    final tx = TransactionModel(
      traderId: freshInv.traderId,
      traderName: freshInv.traderName,
      traderType: freshInv.traderType,
      amount: amount,
      type: 'تحصيل',
      date: dateStr,
      note: noteParts.join(' - '),
    );
    await txn.insert('transactions', tx.toMap());

    final traderRows = await txn.query(
      'traders',
      where: 'id = ?',
      whereArgs: [freshInv.traderId],
      limit: 1,
    );
    if (traderRows.isNotEmpty) {
      final currentBalance =
          (traderRows.first['balance'] as num?)?.toDouble() ?? 0.0;
      await txn.update(
        'traders',
        {'balance': currentBalance - amount},
        where: 'id = ?',
        whereArgs: [freshInv.traderId],
      );
    }

    return isArabic
        ? 'تم تسديد الفاتورة #$invoiceId وتحديث الرصيد بنجاح'
        : 'Invoice #$invoiceId settled and balance updated';
  });

  DBHelper.instance.notifyDataChanged();
  return msg;
}

class InvoicesSearchScreen extends StatefulWidget {
  const InvoicesSearchScreen({super.key});

  @override
  State<InvoicesSearchScreen> createState() => _InvoicesSearchScreenState();
}

class _InvoicesSearchScreenState extends State<InvoicesSearchScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<Invoice> _allInvoices = [];
  List<Invoice> _filteredInvoices = [];

  String _selectedTraderType = 'الكل'; // 'الكل' | 'عميل' | 'مورد'
  String _selectedPaymentType = 'الكل'; // 'الكل' | 'نقدي' | 'آجل'
  String? _fromDate;
  String? _toDate;

  bool _isLoading = true;
  double _totalAmount = 0.0;
  double _totalRemaining = 0.0;

  @override
  void initState() {
    super.initState();
    DBHelper.instance.dataVersion.addListener(_onGlobalDataChanged);
    _loadInvoices();
  }

  @override
  void dispose() {
    DBHelper.instance.dataVersion.removeListener(_onGlobalDataChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onGlobalDataChanged() {
    if (mounted) {
      _loadInvoices();
    }
  }

  Future<void> _loadInvoices() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final invoices = await DBHelper.instance.getInvoices();
      if (!mounted) return;
      _allInvoices = invoices;
      _applyFilters();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'تعذر تحميل الفواتير: $e'
            : 'Failed to load invoices: $e',
        isError: true,
      );
    }
  }

  void _applyFilters() {
    final query = _searchController.text.trim().toLowerCase();

    final filtered = _allInvoices.where((inv) {
      if (_selectedTraderType != 'الكل' &&
          inv.traderType != _selectedTraderType) {
        return false;
      }
      if (_selectedPaymentType != 'الكل' &&
          inv.paymentType != _selectedPaymentType) {
        return false;
      }
      if (_fromDate != null && inv.date.compareTo(_fromDate!) < 0) {
        return false;
      }
      if (_toDate != null && inv.date.compareTo(_toDate!) > 0) {
        return false;
      }
      if (query.isNotEmpty) {
        final matchName = inv.traderName.toLowerCase().contains(query);
        final matchId = (inv.id?.toString() ?? '').contains(query);
        if (!matchName && !matchId) return false;
      }
      return true;
    }).toList();

    double amountSum = 0.0;
    double remainingSum = 0.0;
    for (final inv in filtered) {
      amountSum += inv.total;
      remainingSum += inv.remaining;
    }

    setState(() {
      _filteredInvoices = filtered;
      _totalAmount = amountSum;
      _totalRemaining = remainingSum;
      _isLoading = false;
    });
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppTheme.danger : AppTheme.primaryDark,
        duration: Duration(seconds: isError ? 5 : 2),
      ),
    );
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final now = DateTime.now();
    final initial =
        DateTime.tryParse(isFrom ? (_fromDate ?? '') : (_toDate ?? '')) ?? now;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      locale: AppSettingsService.instance.locale,
    );

    if (picked != null) {
      setState(() {
        if (isFrom) {
          _fromDate = _formatDate(picked);
        } else {
          _toDate = _formatDate(picked);
        }
      });
      _applyFilters();
    }
  }

  void _clearDateFilter() {
    setState(() {
      _fromDate = null;
      _toDate = null;
    });
    _applyFilters();
  }

  Future<void> _openSettleDialog(Invoice invoice) async {
    final traderBalance = await _loadTraderBalance(invoice.traderId);
    if (!mounted) return;

    final resultMsg = await showDialog<String>(
      context: context,
      builder: (_) => _SettleInvoiceDialog(
        invoice: invoice,
        traderBalance: traderBalance,
      ),
    );

    if (resultMsg != null) {
      await _loadInvoices();
      _showSnack(resultMsg);
    }
  }

  Future<void> _openInvoiceDetails(Invoice invoice) async {
    if (invoice.id == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceOf(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => _InvoiceDetailsSheet(
        initialInvoice: invoice,
        onDataChanged: _loadInvoices,
      ),
    );
    await _loadInvoices();
  }

  Widget _buildSummaryHeader(AppSettingsService settings) {
    final isAr = settings.isArabic;
    final showSyp = settings.shouldShowSypEquivalent;
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: AppTheme.isDark(context)
              ? const [AppTheme.primaryDark, Color(0xFF0F172A)]
              : const [AppTheme.primary, AppTheme.primaryDark],
        ),
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(22),
          bottomRight: Radius.circular(22),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildMiniSummaryCard(
              title: isAr ? 'عدد الفواتير' : 'Count',
              value: '${_filteredInvoices.length}',
              color: primaryAccent,
              icon: Icons.receipt_long_rounded,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildMiniSummaryCard(
              title: isAr ? 'الإجمالي' : 'Total',
              value: '${_formatAmount(_totalAmount)} ${settings.currency}',
              secondaryValue: showSyp
                  ? '≈ ${settings.formatSypEquivalent(_totalAmount)}'
                  : null,
              color: AppTheme.success,
              icon: Icons.payments_rounded,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildMiniSummaryCard(
              title: isAr ? 'المتبقي' : 'Due',
              value: '${_formatAmount(_totalRemaining)} ${settings.currency}',
              secondaryValue: showSyp
                  ? '≈ ${settings.formatSypEquivalent(_totalRemaining)}'
                  : null,
              color: AppTheme.danger,
              icon: Icons.pending_actions_rounded,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniSummaryCard({
    required String title,
    required String value,
    String? secondaryValue,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: AppTheme.surfaceOf(context),
        borderRadius: BorderRadius.circular(12),
        border: AppTheme.isDark(context)
            ? Border.all(color: AppTheme.borderOf(context))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppTheme.textSecondaryOf(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
          if (secondaryValue != null)
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                secondaryValue,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: color.withValues(alpha: 0.9),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    Color? activeColor,
  }) {
    final color = activeColor ??
        (AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? color : AppTheme.surfaceOf(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? color : AppTheme.borderOf(context),
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                color: isSelected
                    ? Colors.white
                    : AppTheme.textPrimaryOf(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDateButton({
    required String label,
    required String? value,
    required VoidCallback onTap,
  }) {
    final activeColor =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: AppTheme.surfaceOf(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: value != null ? activeColor : AppTheme.borderOf(context),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.calendar_today_rounded,
                size: 15,
                color: value != null
                    ? activeColor
                    : AppTheme.textSecondaryOf(context),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  value ?? label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight:
                        value != null ? FontWeight.bold : FontWeight.w500,
                    color: value != null
                        ? activeColor
                        : AppTheme.textSecondaryOf(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInvoiceCard(Invoice invoice, AppSettingsService settings) {
    final isAr = settings.isArabic;
    final isCustomer = invoice.traderType == 'عميل';
    final isCash = invoice.paymentType == 'نقدي';
    final isOpen = invoice.remaining > 0.0001;
    final netTotal = invoice.total - invoice.discount;
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;

    final statusColor = isOpen ? AppTheme.warning : AppTheme.success;
    final statusText = isOpen
        ? (isAr ? 'آجل • غير مسددة' : 'Due')
        : (isCash
            ? (isAr ? 'نقدي' : 'Cash')
            : (isAr ? 'آجل • مسددة' : 'Paid'));

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: AppTheme.cardDecorationOf(context),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _openInvoiceDetails(invoice),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: primaryAccent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '#${invoice.id}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: primaryAccent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            invoice.traderName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPrimaryOf(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Text(
                                isAr
                                    ? invoice.traderType
                                    : (isCustomer ? 'Customer' : 'Supplier'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: isCustomer
                                      ? primaryAccent
                                      : AppTheme.warning,
                                ),
                              ),
                              Text(
                                ' • ',
                                style: TextStyle(
                                  color: AppTheme.textSecondaryOf(context),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  invoice.date,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondaryOf(context),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        statusText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
                Divider(height: 16, color: AppTheme.borderOf(context)),
                Row(
                  children: [
                    Expanded(
                      child: _buildAmountColumn(
                        isAr ? 'الصافي' : 'Net',
                        '${_formatAmount(netTotal)} ${settings.currency}',
                        settings.shouldShowSypEquivalent
                            ? '≈ ${settings.formatSypEquivalent(netTotal)}'
                            : null,
                        AppTheme.textPrimaryOf(context),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildAmountColumn(
                        isAr ? 'المدفوع' : 'Paid',
                        '${_formatAmount(invoice.paid)} ${settings.currency}',
                        null,
                        AppTheme.success,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildAmountColumn(
                        isAr ? 'المتبقي' : 'Due',
                        '${_formatAmount(invoice.remaining)} ${settings.currency}',
                        (settings.shouldShowSypEquivalent && isOpen)
                            ? '≈ ${settings.formatSypEquivalent(invoice.remaining)}'
                            : null,
                        isOpen
                            ? AppTheme.danger
                            : AppTheme.textSecondaryOf(context),
                        alignEnd: true,
                      ),
                    ),
                  ],
                ),
                if (isOpen) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => _openSettleDialog(invoice),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.success,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                      icon: const Icon(Icons.payments_rounded, size: 17),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          isAr
                              ? 'تسديد (${_formatAmount(invoice.remaining)} ${settings.currency})'
                              : 'Settle (${_formatAmount(invoice.remaining)} ${settings.currency})',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAmountColumn(
    String label,
    String value,
    String? secondaryValue,
    Color color, {
    bool alignEnd = false,
  }) {
    final alignment =
        alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final boxAlign = alignEnd
        ? AlignmentDirectional.centerEnd
        : AlignmentDirectional.centerStart;

    return Column(
      crossAxisAlignment: alignment,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            color: AppTheme.textSecondaryOf(context),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: boxAlign,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
        if (secondaryValue != null)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: boxAlign,
            child: Text(
              secondaryValue,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: color.withValues(alpha: 0.9),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final isAr = settings.isArabic;

        return Scaffold(
          appBar: AppBar(
            title: Text(isAr ? 'بحث الفواتير' : 'Search Invoices'),
          ),
          body: Column(
            children: [
              _buildSummaryHeader(settings),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      onChanged: (_) => _applyFilters(),
                      decoration: InputDecoration(
                        hintText: isAr
                            ? 'بحث باسم العميل/المورد أو رقم الفاتورة...'
                            : 'Search by trader name or invoice #...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded),
                                onPressed: () {
                                  _searchController.clear();
                                  _applyFilters();
                                },
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _buildFilterChip(
                          label: isAr ? 'الكل' : 'All',
                          isSelected: _selectedTraderType == 'الكل',
                          onTap: () {
                            setState(() => _selectedTraderType = 'الكل');
                            _applyFilters();
                          },
                        ),
                        const SizedBox(width: 6),
                        _buildFilterChip(
                          label: isAr ? 'عميل' : 'Customers',
                          isSelected: _selectedTraderType == 'عميل',
                          onTap: () {
                            setState(() => _selectedTraderType = 'عميل');
                            _applyFilters();
                          },
                        ),
                        const SizedBox(width: 6),
                        _buildFilterChip(
                          label: isAr ? 'مورد' : 'Suppliers',
                          isSelected: _selectedTraderType == 'مورد',
                          activeColor: AppTheme.warning,
                          onTap: () {
                            setState(() => _selectedTraderType = 'مورد');
                            _applyFilters();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _buildFilterChip(
                          label: isAr ? 'الكل' : 'All',
                          isSelected: _selectedPaymentType == 'الكل',
                          onTap: () {
                            setState(() => _selectedPaymentType = 'الكل');
                            _applyFilters();
                          },
                        ),
                        const SizedBox(width: 6),
                        _buildFilterChip(
                          label: isAr ? 'نقدي' : 'Cash',
                          isSelected: _selectedPaymentType == 'نقدي',
                          activeColor: AppTheme.success,
                          onTap: () {
                            setState(() => _selectedPaymentType = 'نقدي');
                            _applyFilters();
                          },
                        ),
                        const SizedBox(width: 6),
                        _buildFilterChip(
                          label: isAr ? 'آجل' : 'Credit',
                          isSelected: _selectedPaymentType == 'آجل',
                          activeColor: AppTheme.danger,
                          onTap: () {
                            setState(() => _selectedPaymentType = 'آجل');
                            _applyFilters();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _buildDateButton(
                          label: isAr ? 'من تاريخ' : 'From Date',
                          value: _fromDate,
                          onTap: () => _pickDate(isFrom: true),
                        ),
                        const SizedBox(width: 8),
                        _buildDateButton(
                          label: isAr ? 'إلى تاريخ' : 'To Date',
                          value: _toDate,
                          onTap: () => _pickDate(isFrom: false),
                        ),
                        if (_fromDate != null || _toDate != null) ...[
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: isAr ? 'مسح التاريخ' : 'Clear Dates',
                            onPressed: _clearDateFilter,
                            style: IconButton.styleFrom(
                              backgroundColor:
                                  AppTheme.danger.withValues(alpha: 0.12),
                              foregroundColor: AppTheme.danger,
                            ),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _filteredInvoices.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.receipt_long_outlined,
                                  size: 64,
                                  color: AppTheme.textSecondaryOf(context)
                                      .withValues(alpha: 0.45),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  isAr
                                      ? 'لا توجد فواتير مطابقة'
                                      : 'No matching invoices',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.textSecondaryOf(context),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            color: AppTheme.primary,
                            onRefresh: _loadInvoices,
                            child: ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                              itemCount: _filteredInvoices.length,
                              itemBuilder: (context, index) {
                                return _buildInvoiceCard(
                                  _filteredInvoices[index],
                                  settings,
                                );
                              },
                            ),
                          ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ==================== نافذة تسديد فاتورة آجلة ====================

class _SettleInvoiceDialog extends StatefulWidget {
  final Invoice invoice;
  final double? traderBalance;

  const _SettleInvoiceDialog({
    required this.invoice,
    required this.traderBalance,
  });

  @override
  State<_SettleInvoiceDialog> createState() => _SettleInvoiceDialogState();
}

class _SettleInvoiceDialogState extends State<_SettleInvoiceDialog> {
  late final TextEditingController _amountController;
  final TextEditingController _noteController = TextEditingController();
  bool _isSaving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: _formatAmount(widget.invoice.remaining),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final isAr = AppSettingsService.instance.isArabic;
    final amount =
        AppSettingsService.parseFlexibleDouble(_amountController.text) ?? 0.0;
    if (amount <= 0) {
      setState(() {
        _errorText = isAr
            ? 'يرجى إدخال مبلغ صحيح أكبر من الصفر'
            : 'Please enter a valid amount greater than 0';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    try {
      final msg = await _settleInvoiceInDb(
        invoice: widget.invoice,
        amount: amount,
        userNote: _noteController.text,
        isArabic: isAr,
      );
      if (!mounted) return;
      Navigator.pop(context, msg);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorText = isAr ? 'تعذر تسجيل السداد: $e' : 'Settlement failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;
    final isAr = settings.isArabic;
    final inv = widget.invoice;
    final enteredAmount =
        AppSettingsService.parseFlexibleDouble(_amountController.text) ?? 0.0;
    final rawAfter = inv.remaining - enteredAmount;
    final remainingAfter = rawAfter < 0.0001 ? 0.0 : rawAfter;

    return AlertDialog(
      backgroundColor: AppTheme.surfaceOf(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      title: Row(
        children: [
          const Icon(Icons.payments_rounded, color: AppTheme.success),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isAr ? 'تسديد فاتورة #${inv.id}' : 'Settle Invoice #${inv.id}',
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
                    '${inv.traderName} (${isAr ? inv.traderType : (inv.traderType == 'عميل' ? 'Customer' : 'Supplier')})',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimaryOf(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isAr ? 'المتبقي على الفاتورة:' : 'Invoice Due:',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textSecondaryOf(context),
                        ),
                      ),
                      Text(
                        '${_formatAmount(inv.remaining)} ${settings.currency}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.danger,
                        ),
                      ),
                    ],
                  ),
                  if (widget.traderBalance != null) ...[
                    const SizedBox(height: 2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isAr ? 'إجمالي رصيد التاجر:' : 'Trader Balance:',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondaryOf(context),
                          ),
                        ),
                        Text(
                          '${_formatAmount(widget.traderBalance!)} ${settings.currency}',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPrimaryOf(context),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: isAr ? 'مبلغ السداد *' : 'Payment Amount *',
                prefixIcon: const Icon(Icons.payments_outlined),
                suffixText: settings.currency,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ActionChip(
                  label: Text(
                    isAr
                        ? 'كامل المتبقي (${_formatAmount(inv.remaining)})'
                        : 'Full due (${_formatAmount(inv.remaining)})',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () {
                    setState(() {
                      _amountController.text = _formatAmount(inv.remaining);
                    });
                  },
                ),
              ],
            ),
            if (enteredAmount > inv.remaining + 0.0001) ...[
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'سيتم تسديد الفاتورة بالكامل وخصم الفائض (${_formatAmount(enteredAmount - inv.remaining)} ${settings.currency}) من الحساب العام للتاجر.'
                    : 'Invoice will be settled and excess deducted from general balance.',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.warning,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _noteController,
              decoration: InputDecoration(
                labelText: isAr ? 'ملاحظة (اختياري)' : 'Note (optional)',
                prefixIcon: const Icon(Icons.notes_rounded),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.success.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isAr ? 'المتبقي بعد السداد:' : 'Remaining After:',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimaryOf(context),
                        ),
                      ),
                      Text(
                        '${_formatAmount(remainingAfter)} ${settings.currency}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: remainingAfter > 0.0001
                              ? AppTheme.warning
                              : AppTheme.success,
                        ),
                      ),
                    ],
                  ),
                  if (settings.shouldShowSypEquivalent &&
                      enteredAmount > 0.0001) ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        isAr
                            ? 'قيمة الدفعة ≈ ${settings.formatSypEquivalent(enteredAmount)}'
                            : 'Payment ≈ ${settings.formatSypEquivalent(enteredAmount)}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.success,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 10),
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
      ),
      actionsPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      actions: [
        OutlinedButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: Text(isAr ? 'إلغاء' : 'Cancel'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.success,
            foregroundColor: Colors.white,
          ),
          onPressed: _isSaving ? null : _save,
          icon: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check_circle_outline_rounded, size: 18),
          label: Text(isAr ? 'تأكيد السداد' : 'Confirm'),
        ),
      ],
    );
  }
}

// ==================== ورقة تفاصيل الفاتورة ====================

class _InvoiceDetailsSheet extends StatefulWidget {
  final Invoice initialInvoice;
  final Future<void> Function() onDataChanged;

  const _InvoiceDetailsSheet({
    required this.initialInvoice,
    required this.onDataChanged,
  });

  @override
  State<_InvoiceDetailsSheet> createState() => _InvoiceDetailsSheetState();
}

class _InvoiceDetailsSheetState extends State<_InvoiceDetailsSheet> {
  late Invoice _invoice;
  List<InvoiceItem> _items = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _invoice = widget.initialInvoice;
    _reloadDetails();
  }

  Future<bool> _reloadDetails() async {
    final invId = _invoice.id;
    if (invId == null) {
      if (mounted) setState(() => _isLoading = false);
      return false;
    }

    try {
      final db = await DBHelper.instance.database;
      final invRows = await db.query(
        'invoices',
        where: 'id = ?',
        whereArgs: [invId],
        limit: 1,
      );

      // إذا حُذفت الفاتورة من داخل شاشة التعديل نغلق ورقة التفاصيل تلقائياً
      if (invRows.isEmpty) {
        if (mounted) Navigator.pop(context);
        return false;
      }

      final items = await DBHelper.instance.getInvoiceItems(invId);

      if (!mounted) return false;
      setState(() {
        _invoice = Invoice.fromMap(invRows.first);
        _items = items;
        _isLoading = false;
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _isLoading = false);
      _showSnack('تعذر تحميل تفاصيل الفاتورة: $e', isError: true);
      return false;
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppTheme.danger : AppTheme.primaryDark,
        duration: Duration(seconds: isError ? 5 : 2),
      ),
    );
  }

  Future<void> _handleEdit() async {
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => NewInvoiceScreen(
          existingInvoice: _invoice,
          existingItems: _items,
        ),
      ),
    );

    if (updated == true && mounted) {
      final stillExists = await _reloadDetails();
      await widget.onDataChanged();
      if (stillExists && mounted) {
        _showSnack(
          AppSettingsService.instance.isArabic
              ? 'تم تحديث الفاتورة #${_invoice.id} بنجاح'
              : 'Invoice #${_invoice.id} updated successfully',
        );
      }
    }
  }

  Future<void> _handleSettle() async {
    final traderBalance = await _loadTraderBalance(_invoice.traderId);
    if (!mounted) return;

    final resultMsg = await showDialog<String>(
      context: context,
      builder: (_) => _SettleInvoiceDialog(
        invoice: _invoice,
        traderBalance: traderBalance,
      ),
    );

    if (resultMsg != null) {
      await _reloadDetails();
      await widget.onDataChanged();
      _showSnack(resultMsg);
    }
  }

  Future<void> _handlePdf({required bool share}) async {
    try {
      if (share) {
        await PdfService.shareInvoicePdf(invoice: _invoice, items: _items);
      } else {
        await PdfService.printInvoicePdf(invoice: _invoice, items: _items);
      }
    } catch (e) {
      debugPrint('PDF ERROR: $e');
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'خطأ في ملف PDF: $e'
            : 'PDF Error: $e',
        isError: true,
      );
    }
  }

  Widget _buildDetailRow(
    String label,
    String value, {
    String? secondaryValue,
    Color? valueColor,
    bool isBold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            color: AppTheme.textSecondaryOf(context),
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: isBold ? 15 : 14,
                    fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
                    color: valueColor ?? AppTheme.textPrimaryOf(context),
                  ),
                ),
              ),
              if (secondaryValue != null)
                Text(
                  secondaryValue,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: (valueColor ?? AppTheme.textSecondaryOf(context))
                        .withValues(alpha: 0.9),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;
    final isAr = settings.isArabic;
    final inv = _invoice;
    final netTotal = inv.total - inv.discount;
    final isOpen = inv.remaining > 0.0001;
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;
    final showSyp = settings.shouldShowSypEquivalent;

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.borderOf(context),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: primaryAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.receipt_long_rounded,
                      color: primaryAccent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isAr
                              ? 'فاتورة رقم #${inv.id}'
                              : 'Invoice #${inv.id}',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.bold,
                            color: primaryAccent,
                          ),
                        ),
                        Text(
                          '${inv.traderName} (${isAr ? inv.traderType : (inv.traderType == 'عميل' ? 'Customer' : 'Supplier')}) • ${inv.date}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondaryOf(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: isAr ? 'تعديل / حذف الفاتورة' : 'Edit / Delete',
                    onPressed: _isLoading ? null : _handleEdit,
                    style: IconButton.styleFrom(
                      backgroundColor: primaryAccent.withValues(alpha: 0.12),
                      foregroundColor: primaryAccent,
                    ),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppTheme.borderOf(context)),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text(
                          isAr ? 'بنود الفاتورة' : 'Invoice Items',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPrimaryOf(context),
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_items.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Center(
                              child: Text(
                                isAr
                                    ? 'لا توجد بنود مسجلة لهذه الفاتورة'
                                    : 'No items recorded for this invoice',
                                style: TextStyle(
                                  color: AppTheme.textSecondaryOf(context),
                                ),
                              ),
                            ),
                          )
                        else
                          Container(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: AppTheme.borderOf(context),
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.backgroundOf(context),
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(11),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        flex: 4,
                                        child: Text(
                                          isAr ? 'الصنف' : 'Item',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                            color: AppTheme.textSecondaryOf(
                                              context,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          isAr ? 'الكمية' : 'Qty',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                            color: AppTheme.textSecondaryOf(
                                              context,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          isAr ? 'السعر' : 'Price',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                            color: AppTheme.textSecondaryOf(
                                              context,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 3,
                                        child: Text(
                                          isAr ? 'الإجمالي' : 'Total',
                                          textAlign: TextAlign.end,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                            color: AppTheme.textSecondaryOf(
                                              context,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                ..._items.map((item) {
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border(
                                        top: BorderSide(
                                          color: AppTheme.borderOf(context),
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 4,
                                          child: Text(
                                            item.itemName,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: AppTheme.textPrimaryOf(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Text(
                                            _formatAmount(item.qty),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: AppTheme.textPrimaryOf(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Text(
                                            _formatAmount(item.price),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: AppTheme.textPrimaryOf(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 3,
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment:
                                                AlignmentDirectional.centerEnd,
                                            child: Text(
                                              '${_formatAmount(item.subtotal)} ${settings.currency}',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color: primaryAccent,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppTheme.backgroundOf(context),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppTheme.borderOf(context),
                            ),
                          ),
                          child: Column(
                            children: [
                              _buildDetailRow(
                                isAr ? 'المجموع قبل الخصم' : 'Subtotal',
                                '${_formatAmount(inv.total)} ${settings.currency}',
                              ),
                              if (inv.discount > 0) ...[
                                const SizedBox(height: 6),
                                _buildDetailRow(
                                  isAr ? 'الخصم' : 'Discount',
                                  '${_formatAmount(inv.discount)} ${settings.currency}',
                                  valueColor: AppTheme.warning,
                                ),
                                const SizedBox(height: 6),
                                _buildDetailRow(
                                  isAr ? 'الصافي بعد الخصم' : 'Net Total',
                                  '${_formatAmount(netTotal)} ${settings.currency}',
                                  secondaryValue: showSyp
                                      ? '≈ ${settings.formatSypEquivalent(netTotal)}'
                                      : null,
                                  isBold: true,
                                ),
                              ],
                              Divider(
                                height: 18,
                                color: AppTheme.borderOf(context),
                              ),
                              _buildDetailRow(
                                isAr ? 'طريقة الدفع' : 'Payment Type',
                                isAr
                                    ? inv.paymentType
                                    : (inv.paymentType == 'نقدي'
                                        ? 'Cash'
                                        : 'Credit'),
                                valueColor: inv.paymentType == 'نقدي'
                                    ? AppTheme.success
                                    : AppTheme.warning,
                                isBold: true,
                              ),
                              const SizedBox(height: 6),
                              _buildDetailRow(
                                isAr ? 'المدفوع' : 'Paid',
                                '${_formatAmount(inv.paid)} ${settings.currency}',
                                valueColor: AppTheme.success,
                                isBold: true,
                              ),
                              const SizedBox(height: 6),
                              _buildDetailRow(
                                isAr ? 'المتبقي' : 'Remaining',
                                '${_formatAmount(inv.remaining)} ${settings.currency}',
                                secondaryValue: (showSyp && isOpen)
                                    ? '≈ ${settings.formatSypEquivalent(inv.remaining)}'
                                    : null,
                                valueColor: isOpen
                                    ? AppTheme.danger
                                    : AppTheme.textSecondaryOf(context),
                                isBold: true,
                              ),
                            ],
                          ),
                        ),
                        if (isOpen) ...[
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            height: 46,
                            child: ElevatedButton.icon(
                              onPressed: _handleSettle,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.success,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.payments_rounded),
                              label: Text(
                                isAr ? 'تسديد الفاتورة' : 'Settle Invoice',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => _handlePdf(share: true),
                                icon: const Icon(Icons.share_rounded, size: 19),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    isAr ? 'مشاركة PDF' : 'Share PDF',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _handlePdf(share: false),
                                icon: const Icon(Icons.print_rounded, size: 19),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    isAr ? 'طباعة PDF' : 'Print PDF',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}