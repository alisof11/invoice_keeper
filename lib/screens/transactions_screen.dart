import 'package:flutter/material.dart';

import '../database/db_helper.dart';
import '../models/invoice.dart';
import '../models/trader.dart';
import '../services/app_settings_service.dart';
import '../services/pdf_service.dart';
import '../services/thermal_print_service.dart';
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

Future<String?> _recordTransactionInDb({
  required Trader trader,
  required String txType,
  required double amount,
  required String userNote,
  required int allocationTarget, // -1 = auto oldest, 0 = balance only, >0 = invoice id
  required bool isArabic,
}) async {
  final traderId = trader.id;
  if (traderId == null) return null;

  final db = await DBHelper.instance.database;
  final dateStr = _formatDate(DateTime.now());

  final msg = await db.transaction((txn) async {
    final traderRows = await txn.query(
      'traders',
      where: 'id = ?',
      whereArgs: [traderId],
      limit: 1,
    );
    final currentBalance = traderRows.isNotEmpty
        ? ((traderRows.first['balance'] as num?)?.toDouble() ?? trader.balance)
        : trader.balance;

    final List<String> noteParts = [];

    if (txType == 'تحصيل') {
      if (allocationTarget > 0) {
        final invRows = await txn.query(
          'invoices',
          where: 'id = ? AND trader_id = ?',
          whereArgs: [allocationTarget, traderId],
          limit: 1,
        );
        if (invRows.isNotEmpty) {
          final inv = Invoice.fromMap(invRows.first);
          if (inv.remaining > 0.0001) {
            final applied = amount < inv.remaining ? amount : inv.remaining;
            final newPaid = inv.paid + applied;
            final rawRemaining = inv.remaining - applied;
            final newRemaining = rawRemaining < 0.0001 ? 0.0 : rawRemaining;

            await txn.update(
              'invoices',
              {
                'paid': newPaid,
                'remaining': newRemaining,
              },
              where: 'id = ?',
              whereArgs: [allocationTarget],
            );

            noteParts.add('سداد فاتورة #$allocationTarget');
            final excess = amount - applied;
            if (excess > 0.0001) {
              noteParts.add('فائض للحساب العام: ${_formatAmount(excess)}');
            }
          }
        }
      } else if (allocationTarget == -1) {
        final openRows = await txn.query(
          'invoices',
          where: 'trader_id = ? AND remaining > 0.0001',
          whereArgs: [traderId],
          orderBy: 'date ASC, id ASC',
        );

        double leftToApply = amount;
        final List<String> settledLabels = [];

        for (final row in openRows) {
          if (leftToApply <= 0.0001) break;
          final inv = Invoice.fromMap(row);
          if (inv.id == null || inv.remaining <= 0.0001) continue;

          final applied =
              leftToApply < inv.remaining ? leftToApply : inv.remaining;
          final newPaid = inv.paid + applied;
          final rawRemaining = inv.remaining - applied;
          final newRemaining = rawRemaining < 0.0001 ? 0.0 : rawRemaining;

          await txn.update(
            'invoices',
            {
              'paid': newPaid,
              'remaining': newRemaining,
            },
            where: 'id = ?',
            whereArgs: [inv.id],
          );

          settledLabels.add('#${inv.id}');
          leftToApply -= applied;
        }

        if (settledLabels.isNotEmpty) {
          noteParts.add('توزيع على فواتير: ${settledLabels.join(', ')}');
        }
      }
    }

    if (userNote.trim().isNotEmpty) {
      noteParts.add(userNote.trim());
    }

    final finalNote = noteParts.join(' - ');
    final newBalance =
        txType == 'تحصيل' ? currentBalance - amount : currentBalance + amount;

    final tx = TransactionModel(
      traderId: traderId,
      traderName: trader.name,
      traderType: trader.type,
      amount: amount,
      type: txType,
      date: dateStr,
      note: finalNote,
    );

    await txn.insert('transactions', tx.toMap());
    await txn.update(
      'traders',
      {'balance': newBalance},
      where: 'id = ?',
      whereArgs: [traderId],
    );

    return isArabic
        ? 'تم تسجيل عملية $txType وتحديث الرصيد بنجاح'
        : (txType == 'تحصيل'
            ? 'Payment recorded and balance updated'
            : 'Debt recorded and balance updated');
  });

  DBHelper.instance.notifyDataChanged();
  return msg;
}

class TransactionsScreen extends StatefulWidget {
  final String initialTraderType; // 'الكل' | 'عميل' | 'مورد'
  final int initialTab; // 0 = الفواتير الآجلة المفتوحة | 1 = سجل العمليات

  const TransactionsScreen({
    super.key,
    this.initialTraderType = 'الكل',
    this.initialTab = 0,
  });

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<Trader> _allTraders = [];
  List<Invoice> _allOpenInvoices = [];
  List<Invoice> _filteredOpenInvoices = [];
  Map<int, List<Invoice>> _openInvoicesByTrader = {};

  List<TransactionModel> _allTransactions = [];
  List<TransactionModel> _filteredTransactions = [];

  late int _selectedTab;
  late String _selectedTraderType; // 'الكل' | 'عميل' | 'مورد'
  String _selectedTxType = 'الكل'; // 'الكل' | 'تحصيل' | 'مديونية'
  String? _fromDate;
  String? _toDate;
  bool _isLoading = true;

  double _totalCollection = 0.0;
  double _totalDebt = 0.0;
  double _openCustomersDue = 0.0;
  double _openSuppliersDue = 0.0;

  @override
  void initState() {
    super.initState();
    _selectedTraderType = (widget.initialTraderType == 'عميل' ||
            widget.initialTraderType == 'مورد')
        ? widget.initialTraderType
        : 'الكل';
    _selectedTab = widget.initialTab == 1 ? 1 : 0;
    DBHelper.instance.dataVersion.addListener(_onGlobalDataChanged);
    _loadAllData();
  }

  @override
  void dispose() {
    DBHelper.instance.dataVersion.removeListener(_onGlobalDataChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onGlobalDataChanged() {
    if (mounted) {
      _loadAllData();
    }
  }

  Future<void> _loadAllData() async {
    if (mounted) setState(() => _isLoading = true);

    try {
      final traders = await DBHelper.instance.getAllTraders();
      final invoices = await DBHelper.instance.getInvoices();
      final transactions = await DBHelper.instance.getTransactions();

      final openInvoices = invoices
          .where((inv) => inv.remaining > 0.0001)
          .toList()
        ..sort((a, b) {
          final cmp = a.date.compareTo(b.date);
          if (cmp != 0) return cmp;
          return (a.id ?? 0).compareTo(b.id ?? 0);
        });

      final Map<int, List<Invoice>> openByTrader = {};
      for (final inv in openInvoices) {
        openByTrader.putIfAbsent(inv.traderId, () => []).add(inv);
      }

      if (!mounted) return;
      _allTraders = traders;
      _allOpenInvoices = openInvoices;
      _openInvoicesByTrader = openByTrader;
      _allTransactions = transactions;
      _applyFilters();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'تعذر تحميل بيانات التحصيل والمديونية: $e'
            : 'Failed to load data: $e',
        isError: true,
      );
    }
  }

  void _applyFilters() {
    final query = _searchController.text.trim().toLowerCase();

    final filteredOpen = _allOpenInvoices.where((inv) {
      if (_selectedTraderType != 'الكل' &&
          inv.traderType != _selectedTraderType) {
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

    double custDue = 0.0;
    double suppDue = 0.0;
    for (final inv in filteredOpen) {
      if (inv.traderType == 'عميل') {
        custDue += inv.remaining;
      } else if (inv.traderType == 'مورد') {
        suppDue += inv.remaining;
      }
    }

    final filteredTx = _allTransactions.where((tx) {
      if (_selectedTraderType != 'الكل' &&
          tx.traderType != _selectedTraderType) {
        return false;
      }
      if (_selectedTxType != 'الكل' && tx.type != _selectedTxType) {
        return false;
      }
      if (_fromDate != null && tx.date.compareTo(_fromDate!) < 0) {
        return false;
      }
      if (_toDate != null && tx.date.compareTo(_toDate!) > 0) {
        return false;
      }
      if (query.isNotEmpty) {
        final matchName = tx.traderName.toLowerCase().contains(query);
        final matchNote = tx.note.toLowerCase().contains(query);
        if (!matchName && !matchNote) return false;
      }
      return true;
    }).toList();

    double collectionSum = 0.0;
    double debtSum = 0.0;
    for (final tx in filteredTx) {
      if (tx.type == 'تحصيل') {
        collectionSum += tx.amount;
      } else if (tx.type == 'مديونية') {
        debtSum += tx.amount;
      }
    }

    setState(() {
      _filteredOpenInvoices = filteredOpen;
      _openCustomersDue = custDue;
      _openSuppliersDue = suppDue;
      _filteredTransactions = filteredTx;
      _totalCollection = collectionSum;
      _totalDebt = debtSum;
      _isLoading = false;
    });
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

  Future<void> _openNewTransactionDialog({
    Invoice? preselectedInvoice,
    String initialType = 'تحصيل',
  }) async {
    final isAr = AppSettingsService.instance.isArabic;
    final traders = _allTraders.where((t) => t.id != null).toList();

    if (traders.isEmpty) {
      _showSnack(
        isAr
            ? 'يرجى إضافة عميل أو مورد أولاً من شاشة الموردون والعملاء'
            : 'Please add a customer or supplier first',
        isError: true,
      );
      return;
    }

    Trader? initialTrader;
    if (preselectedInvoice != null) {
      for (final t in traders) {
        if (t.id == preselectedInvoice.traderId) {
          initialTrader = t;
          break;
        }
      }
      if (initialTrader == null) {
        _showSnack(
          isAr
              ? 'حساب التاجر المرتبط بهذه الفاتورة غير موجود في القائمة'
              : 'Trader linked to this invoice was not found',
          isError: true,
        );
        return;
      }
    } else if (_selectedTraderType != 'الكل') {
      for (final t in traders) {
        if (t.type == _selectedTraderType) {
          initialTrader = t;
          break;
        }
      }
    }
    initialTrader ??= traders.first;

    final resultMsg = await showDialog<String>(
      context: context,
      builder: (_) => _NewTransactionDialog(
        traders: traders,
        openInvoicesByTrader: _openInvoicesByTrader,
        initialTrader: initialTrader!,
        preselectedInvoice: preselectedInvoice,
        initialType: initialType,
      ),
    );

    if (resultMsg != null) {
      await _loadAllData();
      _showSnack(resultMsg);
    }
  }

  Future<void> _editInvoice(Invoice inv) async {
    if (inv.id == null) return;
    try {
      final items = await DBHelper.instance.getInvoiceItems(inv.id!);
      if (!mounted) return;
      final updated = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => NewInvoiceScreen(
            existingInvoice: inv,
            existingItems: items,
          ),
        ),
      );
      if (updated == true && mounted) {
        await _loadAllData();
      }
    } catch (e) {
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'تعذر فتح الفاتورة للتعديل: $e'
            : 'Failed to open invoice for edit: $e',
        isError: true,
      );
    }
  }

  Future<void> _handleInvoicePdf(Invoice inv, {required bool share}) async {
    if (inv.id == null) return;
    try {
      final items = await DBHelper.instance.getInvoiceItems(inv.id!);
      if (share) {
        await PdfService.shareInvoicePdf(invoice: inv, items: items);
      } else {
        await PdfService.printInvoicePdf(invoice: inv, items: items);
      }
    } catch (e) {
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'تعذر إنشاء PDF: $e'
            : 'Failed to generate PDF: $e',
        isError: true,
      );
    }
  }

  Future<void> _handleInvoiceThermal(Invoice inv) async {
    if (inv.id == null) return;
    try {
      final items = await DBHelper.instance.getInvoiceItems(inv.id!);
      final paperWidth =
          AppSettingsService.instance.thermalPaperWidth == 'mm58'
              ? ThermalPaperWidth.mm58
              : ThermalPaperWidth.mm80;
      await ThermalPrintService.printReceipt(
        invoice: inv,
        items: items,
        paperWidth: paperWidth,
      );
    } catch (e) {
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'تعذر الطباعة الحرارية: $e'
            : 'Thermal print failed: $e',
        isError: true,
      );
    }
  }

  Widget _buildSummaryHeader(AppSettingsService settings) {
    final isAr = settings.isArabic;
    final showSyp = settings.shouldShowSypEquivalent;

    final isOpenTab = _selectedTab == 0;
    final firstTitle = isOpenTab
        ? (isAr ? 'آجل العملاء (لنا)' : 'Customers Due')
        : (isAr ? 'إجمالي التحصيل' : 'Total Payments');
    final firstAmount = isOpenTab ? _openCustomersDue : _totalCollection;
    final secondTitle = isOpenTab
        ? (isAr ? 'آجل الموردين (علينا)' : 'Suppliers Due')
        : (isAr ? 'إجمالي المديونية' : 'Total Debt');
    final secondAmount = isOpenTab ? _openSuppliersDue : _totalDebt;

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
              title: firstTitle,
              amount: '${_formatAmount(firstAmount)} ${settings.currency}',
              secondaryAmount: showSyp
                  ? '≈ ${settings.formatSypEquivalent(firstAmount)}'
                  : null,
              color: AppTheme.success,
              icon: isOpenTab
                  ? Icons.south_west_rounded
                  : Icons.arrow_downward_rounded,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _buildMiniSummaryCard(
              title: secondTitle,
              amount: '${_formatAmount(secondAmount)} ${settings.currency}',
              secondaryAmount: showSyp
                  ? '≈ ${settings.formatSypEquivalent(secondAmount)}'
                  : null,
              color: AppTheme.danger,
              icon: isOpenTab
                  ? Icons.north_east_rounded
                  : Icons.arrow_upward_rounded,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniSummaryCard({
    required String title,
    required String amount,
    String? secondaryAmount,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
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
              amount,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
          if (secondaryAmount != null)
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                secondaryAmount,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: color.withValues(alpha: 0.9),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTabButton(int index, String label, IconData icon) {
    final isSelected = _selectedTab == index;
    final activeColor =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedTab = index),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: isSelected ? activeColor : AppTheme.surfaceOf(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? activeColor : AppTheme.borderOf(context),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected
                    ? Colors.white
                    : AppTheme.textSecondaryOf(context),
              ),
              const SizedBox(width: 6),
              Flexible(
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
            ],
          ),
        ),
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

  Widget _buildOpenInvoiceCard(Invoice inv, AppSettingsService settings) {
    final isAr = settings.isArabic;
    final isCustomer = inv.traderType == 'عميل';
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;
    final typeColor = isCustomer ? primaryAccent : AppTheme.warning;
    final netTotal = inv.total - inv.discount;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: AppTheme.cardDecorationOf(context),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _editInvoice(inv),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.warning.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '#${inv.id}',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.warning,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            inv.traderName,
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
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: typeColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isAr
                                      ? inv.traderType
                                      : (isCustomer ? 'Customer' : 'Supplier'),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: typeColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.event_rounded,
                                size: 13,
                                color: AppTheme.textSecondaryOf(context),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                inv.date,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondaryOf(context),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${_formatAmount(inv.remaining)} ${settings.currency}',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.danger,
                          ),
                        ),
                        if (settings.shouldShowSypEquivalent)
                          Text(
                            '≈ ${settings.formatSypEquivalent(inv.remaining)}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.danger,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          isAr
                              ? 'الصافي: ${_formatAmount(netTotal)} ${settings.currency}'
                              : 'Net: ${_formatAmount(netTotal)} ${settings.currency}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondaryOf(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(
                          isAr
                              ? 'المدفوع: ${_formatAmount(inv.paid)} ${settings.currency}'
                              : 'Paid: ${_formatAmount(inv.paid)} ${settings.currency}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.success,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Divider(height: 16, color: AppTheme.borderOf(context)),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () =>
                            _openNewTransactionDialog(preselectedInvoice: inv),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.success,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        icon: const Icon(Icons.payments_rounded, size: 17),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            isAr ? 'تسديد الفاتورة' : 'Settle Invoice',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: isAr ? 'تعديل / حذف الفاتورة' : 'Edit / Delete',
                      onPressed: () => _editInvoice(inv),
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 36, minHeight: 36),
                      style: IconButton.styleFrom(
                        backgroundColor: primaryAccent.withValues(alpha: 0.12),
                        foregroundColor: primaryAccent,
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: isAr ? 'مشاركة PDF' : 'Share PDF',
                      onPressed: () => _handleInvoicePdf(inv, share: true),
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 36, minHeight: 36),
                      style: IconButton.styleFrom(
                        backgroundColor: primaryAccent.withValues(alpha: 0.12),
                        foregroundColor: primaryAccent,
                      ),
                      icon: const Icon(Icons.share_rounded, size: 18),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: isAr ? 'طباعة PDF' : 'Print PDF',
                      onPressed: () => _handleInvoicePdf(inv, share: false),
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 36, minHeight: 36),
                      style: IconButton.styleFrom(
                        backgroundColor:
                            AppTheme.warning.withValues(alpha: 0.12),
                        foregroundColor: AppTheme.warning,
                      ),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: isAr ? 'طباعة حرارية' : 'Thermal Print',
                      onPressed: () => _handleInvoiceThermal(inv),
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 36, minHeight: 36),
                      style: IconButton.styleFrom(
                        backgroundColor:
                            AppTheme.success.withValues(alpha: 0.12),
                        foregroundColor: AppTheme.success,
                      ),
                      icon: const Icon(Icons.print_rounded, size: 18),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTransactionCard(
    TransactionModel tx,
    AppSettingsService settings,
  ) {
    final isAr = settings.isArabic;
    final isCollection = tx.type == 'تحصيل';
    final isCustomer = tx.traderType == 'عميل';
    final color = isCollection ? AppTheme.success : AppTheme.danger;
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.cardDecorationOf(context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isCollection
                  ? Icons.arrow_downward_rounded
                  : Icons.arrow_upward_rounded,
              color: color,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tx.traderName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPrimaryOf(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${_formatAmount(tx.amount)} ${settings.currency}',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                        ),
                        if (settings.shouldShowSypEquivalent)
                          Text(
                            '≈ ${settings.formatSypEquivalent(tx.amount)}',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: color.withValues(alpha: 0.9),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isAr ? tx.type : (isCollection ? 'Payment' : 'Debt'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: primaryAccent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isAr
                            ? tx.traderType
                            : (isCustomer ? 'Customer' : 'Supplier'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: primaryAccent,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.event_rounded,
                      size: 13,
                      color: AppTheme.textSecondaryOf(context),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      tx.date,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ),
                  ],
                ),
                if (tx.note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    tx.note,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSecondaryOf(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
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

        return Scaffold(
          appBar: AppBar(
            title: Text(isAr ? 'التحصيل والمديونية' : 'Payments & Debt'),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openNewTransactionDialog(),
            icon: const Icon(Icons.add_rounded),
            label: Text(
              isAr ? 'عملية جديدة' : 'New Entry',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          body: Column(
            children: [
              _buildSummaryHeader(settings),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        _buildTabButton(
                          0,
                          isAr
                              ? 'الفواتير الآجلة (${_filteredOpenInvoices.length})'
                              : 'Open Invoices (${_filteredOpenInvoices.length})',
                          Icons.pending_actions_rounded,
                        ),
                        const SizedBox(width: 8),
                        _buildTabButton(
                          1,
                          isAr
                              ? 'سجل العمليات (${_filteredTransactions.length})'
                              : 'History (${_filteredTransactions.length})',
                          Icons.history_rounded,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _searchController,
                      onChanged: (_) => _applyFilters(),
                      decoration: InputDecoration(
                        hintText: _selectedTab == 0
                            ? (isAr
                                ? 'بحث باسم العميل/المورد أو رقم الفاتورة...'
                                : 'Search trader or invoice #...')
                            : (isAr
                                ? 'بحث باسم العميل/المورد أو الملاحظة...'
                                : 'Search trader or note...'),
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
                    const SizedBox(height: 8),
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
                    if (_selectedTab == 1) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _buildFilterChip(
                            label: isAr ? 'الكل' : 'All',
                            isSelected: _selectedTxType == 'الكل',
                            onTap: () {
                              setState(() => _selectedTxType = 'الكل');
                              _applyFilters();
                            },
                          ),
                          const SizedBox(width: 6),
                          _buildFilterChip(
                            label: isAr ? 'تحصيل' : 'Payment',
                            isSelected: _selectedTxType == 'تحصيل',
                            activeColor: AppTheme.success,
                            onTap: () {
                              setState(() => _selectedTxType = 'تحصيل');
                              _applyFilters();
                            },
                          ),
                          const SizedBox(width: 6),
                          _buildFilterChip(
                            label: isAr ? 'مديونية' : 'Debt',
                            isSelected: _selectedTxType == 'مديونية',
                            activeColor: AppTheme.danger,
                            onTap: () {
                              setState(() => _selectedTxType = 'مديونية');
                              _applyFilters();
                            },
                          ),
                        ],
                      ),
                    ],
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
                    : _selectedTab == 0
                        ? (_filteredOpenInvoices.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.task_alt_rounded,
                                        size: 64,
                                        color: AppTheme.success
                                            .withValues(alpha: 0.45),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        isAr
                                            ? 'لا توجد فواتير آجلة غير مسددة'
                                            : 'No unpaid credit invoices',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color:
                                              AppTheme.textSecondaryOf(context),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        isAr
                                            ? 'أي فاتورة آجلة فيها مبلغ متبقٍ ستظهر هنا لتسديدها مباشرة'
                                            : 'Any invoice with remaining balance will appear here',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color:
                                              AppTheme.textSecondaryOf(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : RefreshIndicator(
                                color: AppTheme.primary,
                                onRefresh: _loadAllData,
                                child: ListView.builder(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    4,
                                    16,
                                    84,
                                  ),
                                  itemCount: _filteredOpenInvoices.length,
                                  itemBuilder: (context, index) {
                                    return _buildOpenInvoiceCard(
                                      _filteredOpenInvoices[index],
                                      settings,
                                    );
                                  },
                                ),
                              ))
                        : (_filteredTransactions.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.account_balance_wallet_outlined,
                                        size: 64,
                                        color: AppTheme.textSecondaryOf(context)
                                            .withValues(alpha: 0.45),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        isAr
                                            ? 'لا توجد عمليات مطابقة'
                                            : 'No matching transactions',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color:
                                              AppTheme.textSecondaryOf(context),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        isAr
                                            ? 'اضغط على "عملية جديدة" لتسجيل تحصيل أو مديونية'
                                            : 'Tap "New Entry" to record payment or debt',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color:
                                              AppTheme.textSecondaryOf(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : RefreshIndicator(
                                color: AppTheme.primary,
                                onRefresh: _loadAllData,
                                child: ListView.builder(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    4,
                                    16,
                                    84,
                                  ),
                                  itemCount: _filteredTransactions.length,
                                  itemBuilder: (context, index) {
                                    return _buildTransactionCard(
                                      _filteredTransactions[index],
                                      settings,
                                    );
                                  },
                                ),
                              )),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ==================== نافذة تسجيل تحصيل / سداد فاتورة / مديونية ====================

class _NewTransactionDialog extends StatefulWidget {
  final List<Trader> traders;
  final Map<int, List<Invoice>> openInvoicesByTrader;
  final Trader initialTrader;
  final Invoice? preselectedInvoice;
  final String initialType;

  const _NewTransactionDialog({
    required this.traders,
    required this.openInvoicesByTrader,
    required this.initialTrader,
    this.preselectedInvoice,
    this.initialType = 'تحصيل',
  });

  @override
  State<_NewTransactionDialog> createState() => _NewTransactionDialogState();
}

class _NewTransactionDialogState extends State<_NewTransactionDialog> {
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();

  late Trader _selectedTrader;
  late String _txType;
  late int _allocationTarget; // -1 = auto oldest, 0 = balance only, >0 = invoice id
  bool _isSaving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _selectedTrader = widget.initialTrader;
    _txType = widget.initialType;

    final pre = widget.preselectedInvoice;
    final openForTrader = _currentOpenInvoices;
    if (pre != null && pre.id != null) {
      _txType = 'تحصيل';
      _allocationTarget = pre.id!;
      _amountController.text = _formatAmount(pre.remaining);
    } else if (openForTrader.isNotEmpty) {
      _allocationTarget = -1;
    } else {
      _allocationTarget = 0;
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  List<Invoice> get _currentOpenInvoices => _selectedTrader.id != null
      ? (widget.openInvoicesByTrader[_selectedTrader.id!] ?? const [])
      : const [];

  Invoice? get _selectedInvoice {
    if (_allocationTarget <= 0) return null;
    for (final inv in _currentOpenInvoices) {
      if (inv.id == _allocationTarget) return inv;
    }
    return null;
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
      final msg = await _recordTransactionInDb(
        trader: _selectedTrader,
        txType: _txType,
        amount: amount,
        userNote: _noteController.text,
        allocationTarget: _txType == 'تحصيل' ? _allocationTarget : 0,
        isArabic: isAr,
      );
      if (!mounted) return;
      Navigator.pop(context, msg);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorText = isAr ? 'تعذر حفظ العملية: $e' : 'Failed to save: $e';
      });
    }
  }

  Widget _buildTypeToggle({
    required String label,
    required bool isSelected,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? color : AppTheme.backgroundOf(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? color : AppTheme.borderOf(context),
            width: 1.2,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
              color:
                  isSelected ? Colors.white : AppTheme.textPrimaryOf(context),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;
    final isAr = settings.isArabic;
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;
    final openInvoices = _currentOpenInvoices;
    final selectedInv = _selectedInvoice;
    final enteredAmount =
        AppSettingsService.parseFlexibleDouble(_amountController.text) ?? 0.0;
    final previewBalance = _txType == 'تحصيل'
        ? _selectedTrader.balance - enteredAmount
        : _selectedTrader.balance + enteredAmount;

    final safeAllocation =
        (_allocationTarget == -1 && openInvoices.isNotEmpty) ||
                _allocationTarget == 0 ||
                openInvoices.any((inv) => inv.id == _allocationTarget)
            ? _allocationTarget
            : (openInvoices.isNotEmpty ? -1 : 0);

    return AlertDialog(
      backgroundColor: AppTheme.surfaceOf(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      title: Row(
        children: [
          Icon(Icons.account_balance_wallet_rounded, color: primaryAccent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.preselectedInvoice != null
                  ? (isAr
                      ? 'تسديد فاتورة #${widget.preselectedInvoice!.id}'
                      : 'Settle Invoice #${widget.preselectedInvoice!.id}')
                  : (isAr ? 'تسجيل عملية جديدة' : 'New Entry'),
              style: TextStyle(
                color: primaryAccent,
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
            Text(
              isAr ? 'اختر العميل أو المورد' : 'Select Customer or Supplier',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: AppTheme.textPrimaryOf(context),
              ),
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<int>(
              key: ValueKey(_selectedTrader.id),
              initialValue: _selectedTrader.id,
              isExpanded: true,
              items: widget.traders.map((t) {
                final typeLabel = isAr
                    ? t.type
                    : (t.type == 'عميل' ? 'Customer' : 'Supplier');
                return DropdownMenuItem<int>(
                  value: t.id!,
                  child: Text(
                    '${t.name} ($typeLabel)',
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: widget.preselectedInvoice != null
                  ? null
                  : (id) {
                      if (id == null) return;
                      setState(() {
                        _selectedTrader =
                            widget.traders.firstWhere((t) => t.id == id);
                        _allocationTarget =
                            _currentOpenInvoices.isNotEmpty ? -1 : 0;
                      });
                    },
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.backgroundOf(context),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.borderOf(context)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isAr ? 'الرصيد الحالي:' : 'Current Balance:',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSecondaryOf(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${_formatAmount(_selectedTrader.balance)} ${settings.currency}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimaryOf(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _buildTypeToggle(
                    label: isAr ? 'تحصيل (سداد)' : 'Payment',
                    isSelected: _txType == 'تحصيل',
                    color: AppTheme.success,
                    onTap: () => setState(() => _txType = 'تحصيل'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildTypeToggle(
                    label: isAr ? 'مديونية (دين)' : 'Debt',
                    isSelected: _txType == 'مديونية',
                    color: AppTheme.danger,
                    onTap: () => setState(() => _txType = 'مديونية'),
                  ),
                ),
              ],
            ),
            if (_txType == 'تحصيل' && openInvoices.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                isAr ? 'تخصيص السداد' : 'Apply Payment To',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimaryOf(context),
                ),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<int>(
                key: ValueKey('${_selectedTrader.id}_$safeAllocation'),
                initialValue: safeAllocation,
                isExpanded: true,
                items: [
                  DropdownMenuItem<int>(
                    value: -1,
                    child: Text(
                      isAr
                          ? 'توزيع تلقائي على أقدم الفواتير الآجلة'
                          : 'Auto-apply to oldest open invoices',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem<int>(
                    value: 0,
                    child: Text(
                      isAr
                          ? 'على الحساب العام فقط (دون تعديل الفواتير)'
                          : 'General balance only',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ...openInvoices.where((inv) => inv.id != null).map((inv) {
                    return DropdownMenuItem<int>(
                      value: inv.id!,
                      child: Text(
                        isAr
                            ? 'فاتورة #${inv.id} • متبقي ${_formatAmount(inv.remaining)} ${settings.currency}'
                            : 'Inv #${inv.id} • Due ${_formatAmount(inv.remaining)} ${settings.currency}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }),
                ],
                onChanged: (val) {
                  if (val == null) return;
                  setState(() {
                    _allocationTarget = val;
                    if (val > 0) {
                      for (final inv in openInvoices) {
                        if (inv.id == val) {
                          _amountController.text = _formatAmount(inv.remaining);
                          break;
                        }
                      }
                    }
                  });
                },
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: isAr ? 'المبلغ *' : 'Amount *',
                prefixIcon: const Icon(Icons.payments_outlined),
                suffixText: settings.currency,
              ),
            ),
            if (_txType == 'تحصيل' &&
                (_selectedTrader.balance > 0.0001 || selectedInv != null)) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (selectedInv != null)
                    ActionChip(
                      label: Text(
                        isAr
                            ? 'كامل المتبقي (${_formatAmount(selectedInv.remaining)})'
                            : 'Full due (${_formatAmount(selectedInv.remaining)})',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: () {
                        setState(() {
                          _amountController.text =
                              _formatAmount(selectedInv.remaining);
                        });
                      },
                    ),
                  if (_selectedTrader.balance > 0.0001)
                    ActionChip(
                      label: Text(
                        isAr
                            ? 'كامل الرصيد (${_formatAmount(_selectedTrader.balance)})'
                            : 'Full balance (${_formatAmount(_selectedTrader.balance)})',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: () {
                        setState(() {
                          _amountController.text =
                              _formatAmount(_selectedTrader.balance);
                        });
                      },
                    ),
                ],
              ),
            ],
            if (_txType == 'تحصيل' &&
                selectedInv != null &&
                enteredAmount > selectedInv.remaining + 0.0001) ...[
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'سيتم تسديد الفاتورة #${selectedInv.id} بالكامل وخصم الفائض (${_formatAmount(enteredAmount - selectedInv.remaining)} ${settings.currency}) من الحساب العام.'
                    : 'Invoice #${selectedInv.id} will be settled and excess deducted from general balance.',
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
                color: (_txType == 'تحصيل' ? AppTheme.success : AppTheme.danger)
                    .withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isAr ? 'الرصيد بعد العملية:' : 'Balance After:',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimaryOf(context),
                        ),
                      ),
                      Text(
                        '${_formatAmount(previewBalance)} ${settings.currency}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: _txType == 'تحصيل'
                              ? AppTheme.success
                              : AppTheme.danger,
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
                            ? 'قيمة العملية ≈ ${settings.formatSypEquivalent(enteredAmount)}'
                            : 'Amount ≈ ${settings.formatSypEquivalent(enteredAmount)}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: _txType == 'تحصيل'
                              ? AppTheme.success
                              : AppTheme.danger,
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
          label: Text(isAr ? 'حفظ العملية' : 'Save'),
          style: ElevatedButton.styleFrom(
            backgroundColor:
                _txType == 'تحصيل' ? AppTheme.success : AppTheme.danger,
            foregroundColor: Colors.white,
          ),
          onPressed: _isSaving ? null : _save,
        ),
      ],
    );
  }
}