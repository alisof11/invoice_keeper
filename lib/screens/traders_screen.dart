import 'package:flutter/material.dart';

import '../database/db_helper.dart';
import '../models/invoice.dart';
import '../models/trader.dart';
import '../services/app_settings_service.dart';
import '../services/device_auth_service.dart';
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

String _todayDate() {
  final now = DateTime.now();
  return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
}

Future<String?> _recordTraderTransaction({
  required Trader trader,
  required String txType,
  required double amount,
  required String userNote,
  required int allocationTarget,
  required bool isArabic,
}) async {
  final traderId = trader.id;
  if (traderId == null) return null;

  final db = await DBHelper.instance.database;
  final dateStr = _todayDate();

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

class TradersScreen extends StatefulWidget {
  const TradersScreen({super.key});

  @override
  State<TradersScreen> createState() => _TradersScreenState();
}

class _TradersScreenState extends State<TradersScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<Trader> _traders = [];
  Map<int, List<Invoice>> _openInvoicesByTrader = {};
  String _selectedFilter = 'الكل'; // 'الكل' | 'عميل' | 'مورد'
  bool _isLoading = true;

  double _customersTotal = 0.0;
  double _suppliersTotal = 0.0;

  @override
  void initState() {
    super.initState();
    DBHelper.instance.dataVersion.addListener(_onGlobalDataChanged);
    _loadTraders();
  }

  @override
  void dispose() {
    DBHelper.instance.dataVersion.removeListener(_onGlobalDataChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onGlobalDataChanged() {
    if (mounted) {
      _loadTraders();
    }
  }

  Future<void> _loadTraders() async {
    if (mounted) setState(() => _isLoading = true);

    try {
      final allTraders = await DBHelper.instance.getAllTraders();
      double customersSum = 0.0;
      double suppliersSum = 0.0;
      for (final t in allTraders) {
        if (t.type == 'عميل') {
          customersSum += t.balance;
        } else if (t.type == 'مورد') {
          suppliersSum += t.balance;
        }
      }

      final allInvoices = await DBHelper.instance.getInvoices();
      final Map<int, List<Invoice>> openMap = {};
      for (final inv in allInvoices) {
        if (inv.remaining > 0.0001) {
          openMap.putIfAbsent(inv.traderId, () => []).add(inv);
        }
      }
      for (final list in openMap.values) {
        list.sort((a, b) {
          final cmp = a.date.compareTo(b.date);
          if (cmp != 0) return cmp;
          return (a.id ?? 0).compareTo(b.id ?? 0);
        });
      }

      final filteredTraders = await DBHelper.instance.getAllTraders(
        type: _selectedFilter,
        query: _searchController.text,
      );

      if (!mounted) return;
      setState(() {
        _customersTotal = customersSum;
        _suppliersTotal = suppliersSum;
        _openInvoicesByTrader = openMap;
        _traders = filteredTraders;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'تعذر تحميل بيانات التجار: $e'
            : 'Failed to load traders: $e',
        isError: true,
      );
    }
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

  Future<void> _openAddOrEditTraderDialog({Trader? trader}) async {
    final defaultType = _selectedFilter == 'مورد' ? 'مورد' : 'عميل';
    final resultMsg = await showDialog<String>(
      context: context,
      builder: (_) => _AddEditTraderDialog(
        trader: trader,
        defaultType: defaultType,
      ),
    );

    if (resultMsg != null) {
      await _loadTraders();
      _showSnack(resultMsg);
    }
  }

  Future<void> _openTransactionDialog(
    Trader trader, {
    Invoice? preselectedInvoice,
    String initialType = 'تحصيل',
  }) async {
    final isAr = AppSettingsService.instance.isArabic;
    if (trader.id == null) {
      _showSnack(
        isAr ? 'معرّف التاجر غير صالح' : 'Invalid trader record',
        isError: true,
      );
      return;
    }

    final openInvoices = _openInvoicesByTrader[trader.id!] ?? const [];
    final resultMsg = await showDialog<String>(
      context: context,
      builder: (_) => _TraderTransactionDialog(
        trader: trader,
        openInvoices: openInvoices,
        preselectedInvoice: preselectedInvoice,
        initialType: initialType,
      ),
    );

    if (resultMsg != null) {
      await _loadTraders();
      _showSnack(resultMsg);
    }
  }

  Future<void> _openTraderAccountSheet(Trader trader) async {
    if (trader.id == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceOf(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => _TraderAccountSheet(
        initialTrader: trader,
        onDataChanged: _loadTraders,
      ),
    );
    await _loadTraders();
  }

  Future<void> _confirmDeleteTrader(Trader trader) async {
    final isAr = AppSettingsService.instance.isArabic;
    final authResult =
        await DeviceAuthService.instance.confirmDeleteWithDeviceLock(
      reason: isAr
          ? 'أدخل رمز الهاتف أو النمط لتأكيد حذف "${trader.name}"'
          : 'Authenticate with device lock to delete "${trader.name}"',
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

    final openCount =
        trader.id != null ? (_openInvoicesByTrader[trader.id!]?.length ?? 0) : 0;
    final currency = AppSettingsService.instance.currency;
    final extraWarning = (trader.balance.abs() > 0.0001 || openCount > 0)
        ? (isAr
            ? '\nتنبيه: لدى هذا الحساب رصيد (${_formatAmount(trader.balance)} $currency) وعدد الفواتير الآجلة المفتوحة: $openCount.'
            : '\nNote: Current balance is (${_formatAmount(trader.balance)} $currency) with $openCount open credit invoice(s).')
        : '';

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
              const Icon(Icons.warning_amber_rounded, color: AppTheme.danger),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr ? 'تأكيد الحذف' : 'Confirm Delete',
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
            (isAr
                    ? 'هل أنت متأكد من حذف "${trader.name}"؟\nسيتم حذف الحساب مع جميع فواتيره وحركاته المرتبطة به من كل التطبيق.'
                    : 'Are you sure you want to delete "${trader.name}" along with all linked invoices and transactions?') +
                extraWarning,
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
              child: Text(isAr ? 'حذف' : 'Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed == true && trader.id != null) {
      await DBHelper.instance.deleteTrader(trader.id!);
      await _loadTraders();
      _showSnack(
        isAr ? 'تم حذف "${trader.name}"' : 'Deleted "${trader.name}"',
      );
    }
  }

  Widget _buildSummaryHeader(AppSettingsService settings) {
    final isAr = settings.isArabic;
    final showSyp = settings.shouldShowSypEquivalent;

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
              title: isAr ? 'إجمالي العملاء (لنا)' : 'Customers (Receivable)',
              amount: '${_formatAmount(_customersTotal)} ${settings.currency}',
              secondaryAmount: showSyp
                  ? '≈ ${settings.formatSypEquivalent(_customersTotal)}'
                  : null,
              color: AppTheme.success,
              icon: Icons.south_west_rounded,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _buildMiniSummaryCard(
              title: isAr ? 'إجمالي الموردين (علينا)' : 'Suppliers (Payable)',
              amount: '${_formatAmount(_suppliersTotal)} ${settings.currency}',
              secondaryAmount: showSyp
                  ? '≈ ${settings.formatSypEquivalent(_suppliersTotal)}'
                  : null,
              color: AppTheme.danger,
              icon: Icons.north_east_rounded,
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

  Widget _buildFilterChip(String filterKey, String label) {
    final isSelected = _selectedFilter == filterKey;
    final activeColor =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;

    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() => _selectedFilter = filterKey);
          _loadTraders();
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? activeColor : AppTheme.surfaceOf(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? activeColor : AppTheme.borderOf(context),
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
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

  Widget _buildTraderCard(Trader trader, AppSettingsService settings) {
    final isAr = settings.isArabic;
    final isCustomer = trader.type == 'عميل';
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;
    final typeColor = isCustomer ? primaryAccent : AppTheme.warning;
    final balanceColor = trader.balance > 0.0001
        ? (isCustomer ? AppTheme.success : AppTheme.danger)
        : (trader.balance < -0.0001
            ? AppTheme.primaryLight
            : AppTheme.textSecondaryOf(context));

    final openInvoices = trader.id != null
        ? (_openInvoicesByTrader[trader.id!] ?? const [])
        : const <Invoice>[];
    final openTotal = openInvoices.fold<double>(
      0.0,
      (sum, inv) => sum + inv.remaining,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.cardDecorationOf(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => _openTraderAccountSheet(trader),
            borderRadius: BorderRadius.circular(10),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: typeColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    isCustomer
                        ? Icons.person_rounded
                        : Icons.local_shipping_rounded,
                    color: typeColor,
                    size: 24,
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
                              trader.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.textPrimaryOf(context),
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
                              color: typeColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              isAr
                                  ? trader.type
                                  : (isCustomer ? 'Customer' : 'Supplier'),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: typeColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              trader.phone.isNotEmpty
                                  ? trader.phone
                                  : (isAr ? 'بدون رقم هاتف' : 'No phone'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.textSecondaryOf(context),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${_formatAmount(trader.balance)} ${settings.currency}',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: balanceColor,
                                ),
                              ),
                              if (settings.shouldShowSypEquivalent &&
                                  trader.balance.abs() > 0.0001)
                                Text(
                                  '≈ ${settings.formatSypEquivalent(trader.balance)}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: balanceColor.withValues(alpha: 0.9),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (openInvoices.isNotEmpty) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () => _openTraderAccountSheet(trader),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.warning.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.pending_actions_rounded,
                      size: 16,
                      color: AppTheme.warning,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          isAr
                              ? 'فواتير آجلة مفتوحة: ${openInvoices.length} (متبقي: ${_formatAmount(openTotal)} ${settings.currency})'
                              : 'Open credit invoices: ${openInvoices.length} (Due: ${_formatAmount(openTotal)} ${settings.currency})',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.warning,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isAr ? 'تسديد' : 'Pay',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.warning,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          Divider(height: 18, color: AppTheme.borderOf(context)),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openTransactionDialog(trader),
                  icon: const Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 17,
                  ),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      isAr ? 'تحصيل / مديونية' : 'Pay / Debt',
                      maxLines: 1,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    textStyle: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip:
                    isAr ? 'كشف الحساب والفواتير' : 'Statement & Invoices',
                onPressed: () => _openTraderAccountSheet(trader),
                visualDensity: VisualDensity.compact,
                constraints:
                    const BoxConstraints(minWidth: 38, minHeight: 38),
                style: IconButton.styleFrom(
                  backgroundColor: AppTheme.success.withValues(alpha: 0.12),
                  foregroundColor: AppTheme.success,
                ),
                icon: const Icon(Icons.receipt_long_rounded, size: 19),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: isAr ? 'تعديل' : 'Edit',
                onPressed: () => _openAddOrEditTraderDialog(trader: trader),
                visualDensity: VisualDensity.compact,
                constraints:
                    const BoxConstraints(minWidth: 38, minHeight: 38),
                style: IconButton.styleFrom(
                  backgroundColor: primaryAccent.withValues(alpha: 0.12),
                  foregroundColor: primaryAccent,
                ),
                icon: const Icon(Icons.edit_outlined, size: 19),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: isAr ? 'حذف' : 'Delete',
                onPressed: () => _confirmDeleteTrader(trader),
                visualDensity: VisualDensity.compact,
                constraints:
                    const BoxConstraints(minWidth: 38, minHeight: 38),
                style: IconButton.styleFrom(
                  backgroundColor: AppTheme.danger.withValues(alpha: 0.12),
                  foregroundColor: AppTheme.danger,
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 19),
              ),
            ],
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
            title: Text(isAr ? 'الموردون والعملاء' : 'Suppliers & Customers'),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openAddOrEditTraderDialog(),
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: Text(
              isAr ? 'إضافة جديد' : 'Add New',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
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
                      onChanged: (_) => _loadTraders(),
                      decoration: InputDecoration(
                        hintText: isAr
                            ? 'بحث بالاسم أو رقم الهاتف...'
                            : 'Search by name or phone...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded),
                                onPressed: () {
                                  _searchController.clear();
                                  _loadTraders();
                                },
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _buildFilterChip('الكل', isAr ? 'الكل' : 'All'),
                        const SizedBox(width: 8),
                        _buildFilterChip('عميل', isAr ? 'عميل' : 'Customers'),
                        const SizedBox(width: 8),
                        _buildFilterChip('مورد', isAr ? 'مورد' : 'Suppliers'),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _traders.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.groups_outlined,
                                    size: 64,
                                    color: AppTheme.textSecondaryOf(context)
                                        .withValues(alpha: 0.45),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    isAr
                                        ? 'لا يوجد عملاء أو موردون بعد'
                                        : 'No customers or suppliers yet',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.textSecondaryOf(context),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    isAr
                                        ? 'اضغط على "إضافة جديد" لإضافة أول حساب'
                                        : 'Tap "Add New" to create the first account',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppTheme.textSecondaryOf(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            color: AppTheme.primary,
                            onRefresh: _loadTraders,
                            child: ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 84),
                              itemCount: _traders.length,
                              itemBuilder: (context, index) {
                                return _buildTraderCard(
                                  _traders[index],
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

// ==================== نافذة إضافة / تعديل تاجر ====================

class _AddEditTraderDialog extends StatefulWidget {
  final Trader? trader;
  final String defaultType;

  const _AddEditTraderDialog({
    required this.trader,
    required this.defaultType,
  });

  @override
  State<_AddEditTraderDialog> createState() => _AddEditTraderDialogState();
}

class _AddEditTraderDialogState extends State<_AddEditTraderDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _balanceController;
  late String _selectedType;
  bool _isSaving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final t = widget.trader;
    _nameController = TextEditingController(text: t?.name ?? '');
    _phoneController = TextEditingController(text: t?.phone ?? '');
    _balanceController = TextEditingController(
      text: t != null ? _formatAmount(t.balance) : '0',
    );
    _selectedType = t?.type ?? widget.defaultType;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _balanceController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final isAr = AppSettingsService.instance.isArabic;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() {
        _errorText = isAr ? 'يرجى إدخال الاسم' : 'Please enter a name';
      });
      return;
    }

    final parsedBalance =
        AppSettingsService.parseFlexibleDouble(_balanceController.text) ?? 0.0;
    final phone = _phoneController.text.trim();
    final isEdit = widget.trader != null;

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    try {
      if (!isEdit) {
        final existing = await DBHelper.instance
            .getTraderByNameAndType(name, _selectedType);
        if (existing != null) {
          if (!mounted) return;
          setState(() {
            _isSaving = false;
            _errorText = isAr
                ? 'يوجد $_selectedType بنفس الاسم مسبقاً'
                : 'A trader with this name and type already exists';
          });
          return;
        }
        await DBHelper.instance.insertTrader(
          Trader(
            name: name,
            type: _selectedType,
            phone: phone,
            balance: parsedBalance,
          ),
        );
      } else {
        await DBHelper.instance.updateTrader(
          Trader(
            id: widget.trader!.id,
            name: name,
            type: _selectedType,
            phone: phone,
            balance: parsedBalance,
          ),
        );
      }

      if (!mounted) return;
      Navigator.pop(
        context,
        isEdit
            ? (isAr ? 'تم تحديث البيانات بنجاح' : 'Updated successfully')
            : (isAr ? 'تمت الإضافة بنجاح' : 'Added successfully'),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorText = isAr ? 'حدث خطأ أثناء الحفظ: $e' : 'Save failed: $e';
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
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.bold,
            color: isSelected ? Colors.white : AppTheme.textPrimaryOf(context),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;
    final isAr = settings.isArabic;
    final isEdit = widget.trader != null;
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;

    return AlertDialog(
      backgroundColor: AppTheme.surfaceOf(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      title: Row(
        children: [
          Icon(
            isEdit ? Icons.edit_rounded : Icons.person_add_alt_1_rounded,
            color: primaryAccent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isEdit
                  ? (isAr ? 'تعديل بيانات التاجر' : 'Edit Trader')
                  : (isAr ? 'إضافة عميل / مورد' : 'Add Customer / Supplier'),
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
              isAr ? 'النوع' : 'Type',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: AppTheme.textPrimaryOf(context),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _buildTypeToggle(
                    label: isAr ? 'عميل' : 'Customer',
                    isSelected: _selectedType == 'عميل',
                    color: primaryAccent,
                    onTap: () => setState(() => _selectedType = 'عميل'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildTypeToggle(
                    label: isAr ? 'مورد' : 'Supplier',
                    isSelected: _selectedType == 'مورد',
                    color: AppTheme.warning,
                    onTap: () => setState(() => _selectedType = 'مورد'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _nameController,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: isAr ? 'الاسم *' : 'Name *',
                prefixIcon: const Icon(Icons.person_outline_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: isAr ? 'رقم الهاتف (اختياري)' : 'Phone (optional)',
                prefixIcon: const Icon(Icons.phone_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _balanceController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: isEdit
                    ? (isAr ? 'الرصيد الحالي' : 'Current Balance')
                    : (isAr ? 'الرصيد الافتتاحي' : 'Opening Balance'),
                prefixIcon: const Icon(Icons.account_balance_wallet_outlined),
                suffixText: settings.currency,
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
              : const Icon(Icons.save_rounded, size: 18),
          label: Text(
            isEdit
                ? (isAr ? 'حفظ التعديل' : 'Save')
                : (isAr ? 'إضافة' : 'Add'),
          ),
          onPressed: _isSaving ? null : _save,
        ),
      ],
    );
  }
}

// ==================== نافذة التحصيل / المديونية المرتبطة بالفواتير ====================

class _TraderTransactionDialog extends StatefulWidget {
  final Trader trader;
  final List<Invoice> openInvoices;
  final Invoice? preselectedInvoice;
  final String initialType;

  const _TraderTransactionDialog({
    required this.trader,
    required this.openInvoices,
    this.preselectedInvoice,
    this.initialType = 'تحصيل',
  });

  @override
  State<_TraderTransactionDialog> createState() =>
      _TraderTransactionDialogState();
}

class _TraderTransactionDialogState extends State<_TraderTransactionDialog> {
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();

  late String _txType;
  late int _allocationTarget; // -1 = auto oldest, 0 = balance only, >0 = invoice id
  bool _isSaving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _txType = widget.initialType;
    final pre = widget.preselectedInvoice;
    if (pre != null && pre.id != null) {
      _txType = 'تحصيل';
      _allocationTarget = pre.id!;
      _amountController.text = _formatAmount(pre.remaining);
    } else if (widget.openInvoices.isNotEmpty) {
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

  Invoice? get _selectedInvoice {
    if (_allocationTarget <= 0) return null;
    for (final inv in widget.openInvoices) {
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
      final msg = await _recordTraderTransaction(
        trader: widget.trader,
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
    final enteredAmount =
        AppSettingsService.parseFlexibleDouble(_amountController.text) ?? 0.0;
    final previewBalance = _txType == 'تحصيل'
        ? widget.trader.balance - enteredAmount
        : widget.trader.balance + enteredAmount;
    final selectedInv = _selectedInvoice;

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
              widget.trader.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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
                    '${_formatAmount(widget.trader.balance)} ${settings.currency}',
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
            if (_txType == 'تحصيل' && widget.openInvoices.isNotEmpty) ...[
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
                key: ValueKey(_allocationTarget),
                initialValue: _allocationTarget,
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
                  ...widget.openInvoices
                      .where((inv) => inv.id != null)
                      .map((inv) {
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
                      for (final inv in widget.openInvoices) {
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
                (widget.trader.balance > 0.0001 || selectedInv != null)) ...[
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
                  if (widget.trader.balance > 0.0001)
                    ActionChip(
                      label: Text(
                        isAr
                            ? 'كامل الرصيد (${_formatAmount(widget.trader.balance)})'
                            : 'Full balance (${_formatAmount(widget.trader.balance)})',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: () {
                        setState(() {
                          _amountController.text =
                              _formatAmount(widget.trader.balance);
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
                    : 'Invoice #${selectedInv.id} will be fully settled and the excess deducted from general balance.',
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

// ==================== كشف حساب التاجر وفواتيره الآجلة ====================

class _TraderAccountSheet extends StatefulWidget {
  final Trader initialTrader;
  final Future<void> Function() onDataChanged;

  const _TraderAccountSheet({
    required this.initialTrader,
    required this.onDataChanged,
  });

  @override
  State<_TraderAccountSheet> createState() => _TraderAccountSheetState();
}

class _TraderAccountSheetState extends State<_TraderAccountSheet> {
  late Trader _trader;
  List<Invoice> _allInvoices = [];
  List<Invoice> _openInvoices = [];
  List<TransactionModel> _transactions = [];
  int _selectedTab = 0; // 0 = الآجلة, 1 = كل الفواتير, 2 = السجل
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _trader = widget.initialTrader;
    DBHelper.instance.dataVersion.addListener(_onGlobalDataChanged);
    _reloadSheetData();
  }

  @override
  void dispose() {
    DBHelper.instance.dataVersion.removeListener(_onGlobalDataChanged);
    super.dispose();
  }

  void _onGlobalDataChanged() {
    if (mounted) {
      _reloadSheetData();
    }
  }

  Future<void> _reloadSheetData() async {
    if (mounted) setState(() => _isLoading = true);
    final traderId = _trader.id;
    if (traderId == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    try {
      final traders = await DBHelper.instance.getAllTraders();
      Trader refreshedTrader = _trader;
      for (final t in traders) {
        if (t.id == traderId) {
          refreshedTrader = t;
          break;
        }
      }

      final allInv = await DBHelper.instance.getInvoices();
      final traderInvoices =
          allInv.where((inv) => inv.traderId == traderId).toList();
      final openInv = traderInvoices
          .where((inv) => inv.remaining > 0.0001)
          .toList()
        ..sort((a, b) {
          final cmp = a.date.compareTo(b.date);
          if (cmp != 0) return cmp;
          return (a.id ?? 0).compareTo(b.id ?? 0);
        });

      final allTx = await DBHelper.instance.getTransactions();
      final traderTx =
          allTx.where((tx) => tx.traderId == traderId).toList();

      if (!mounted) return;
      setState(() {
        _trader = refreshedTrader;
        _allInvoices = traderInvoices;
        _openInvoices = openInv;
        _transactions = traderTx;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack('تعذر تحديث كشف الحساب: $e', isError: true);
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppTheme.danger : AppTheme.primaryDark,
      ),
    );
  }

  Future<void> _openTransaction({
    Invoice? preselectedInvoice,
    String initialType = 'تحصيل',
  }) async {
    final msg = await showDialog<String>(
      context: context,
      builder: (_) => _TraderTransactionDialog(
        trader: _trader,
        openInvoices: _openInvoices,
        preselectedInvoice: preselectedInvoice,
        initialType: initialType,
      ),
    );

    if (msg != null) {
      await _reloadSheetData();
      await widget.onDataChanged();
      _showSnack(msg);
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
        await _reloadSheetData();
        await widget.onDataChanged();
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

  Future<void> _handlePdf(Invoice inv, {required bool share}) async {
    if (inv.id == null) return;
    try {
      final items = await DBHelper.instance.getInvoiceItems(inv.id!);
      if (share) {
        await PdfService.shareInvoicePdf(invoice: inv, items: items);
      } else {
        await PdfService.printInvoicePdf(invoice: inv, items: items);
      }
    } catch (e) {
      _showSnack('تعذر إنشاء ملف PDF: $e', isError: true);
    }
  }

  Future<void> _handleThermalPrint(Invoice inv) async {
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
      _showSnack('تعذر الطباعة الحرارية: $e', isError: true);
    }
  }

  Widget _buildTabButton(int index, String label) {
    final selected = _selectedTab == index;
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedTab = index),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? primaryAccent : AppTheme.backgroundOf(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? primaryAccent : AppTheme.borderOf(context),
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
                color: selected
                    ? Colors.white
                    : AppTheme.textPrimaryOf(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInvoiceItem(Invoice inv, AppSettingsService settings) {
    final isAr = settings.isArabic;
    final isOpen = inv.remaining > 0.0001;
    final netTotal = inv.total - inv.discount;
    final statusColor = isOpen ? AppTheme.warning : AppTheme.success;
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: AppTheme.cardDecorationOf(
        context,
        color: AppTheme.backgroundOf(context),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _editInvoice(inv),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      isAr ? 'فاتورة #${inv.id}' : 'Invoice #${inv.id}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: primaryAccent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      inv.date,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        isOpen
                            ? (isAr ? 'غير مسددة' : 'Due')
                            : (isAr ? 'مسددة' : 'Paid'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isAr
                          ? 'الصافي: ${_formatAmount(netTotal)} ${settings.currency}'
                          : 'Net: ${_formatAmount(netTotal)} ${settings.currency}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textPrimaryOf(context),
                      ),
                    ),
                    Text(
                      isAr
                          ? 'المدفوع: ${_formatAmount(inv.paid)} ${settings.currency}'
                          : 'Paid: ${_formatAmount(inv.paid)} ${settings.currency}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.success,
                      ),
                    ),
                    Text(
                      isAr
                          ? 'المتبقي: ${_formatAmount(inv.remaining)} ${settings.currency}'
                          : 'Due: ${_formatAmount(inv.remaining)} ${settings.currency}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: isOpen
                            ? AppTheme.danger
                            : AppTheme.textSecondaryOf(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (isOpen)
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () =>
                              _openTransaction(preselectedInvoice: inv),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.success,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                          icon: const Icon(Icons.payments_rounded, size: 17),
                          label: Text(
                            isAr ? 'تسديد الفاتورة' : 'Settle Invoice',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: isAr ? 'تعديل / حذف الفاتورة' : 'Edit / Delete',
                      onPressed: () => _editInvoice(inv),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 19,
                        color: primaryAccent,
                      ),
                    ),
                    IconButton(
                      tooltip: isAr ? 'مشاركة PDF' : 'Share PDF',
                      onPressed: () => _handlePdf(inv, share: true),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.share_rounded, size: 19),
                    ),
                    IconButton(
                      tooltip: isAr ? 'طباعة PDF' : 'Print PDF',
                      onPressed: () => _handlePdf(inv, share: false),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 19),
                    ),
                    IconButton(
                      tooltip: isAr ? 'طباعة حرارية' : 'Thermal Print',
                      onPressed: () => _handleThermalPrint(inv),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.print_rounded, size: 19),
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

  Widget _buildTransactionItem(
    TransactionModel tx,
    AppSettingsService settings,
  ) {
    final isAr = settings.isArabic;
    final isPayment = tx.type == 'تحصيل';
    final color = isPayment ? AppTheme.success : AppTheme.danger;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: AppTheme.cardDecorationOf(
        context,
        color: AppTheme.backgroundOf(context),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isPayment ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
            color: color,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      isAr ? tx.type : (isPayment ? 'Payment' : 'Debt'),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      tx.date,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${_formatAmount(tx.amount)} ${settings.currency}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ],
                ),
                if (tx.note.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    tx.note,
                    style: TextStyle(
                      fontSize: 12,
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
    final isAr = settings.isArabic;
    final isCustomer = _trader.type == 'عميل';
    final primaryAccent =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;
    final balanceColor = _trader.balance > 0.0001
        ? (isCustomer ? AppTheme.success : AppTheme.danger)
        : AppTheme.textSecondaryOf(context);

    return DraggableScrollableSheet(
      initialChildSize: 0.82,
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
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _trader.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: primaryAccent,
                              ),
                            ),
                            Text(
                              isAr
                                  ? '${_trader.type} • الرصيد: ${_formatAmount(_trader.balance)} ${settings.currency}'
                                  : '${isCustomer ? "Customer" : "Supplier"} • Balance: ${_formatAmount(_trader.balance)} ${settings.currency}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: balanceColor,
                              ),
                            ),
                            if (settings.shouldShowSypEquivalent &&
                                _trader.balance.abs() > 0.0001)
                              Text(
                                '≈ ${settings.formatSypEquivalent(_trader.balance)}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: balanceColor,
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () =>
                              _openTransaction(initialType: 'تحصيل'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.success,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 9),
                          ),
                          icon: const Icon(Icons.arrow_downward_rounded,
                              size: 17),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(isAr ? 'تحصيل / سداد' : 'Pay'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              _openTransaction(initialType: 'مديونية'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.danger,
                            side: const BorderSide(color: AppTheme.danger),
                            padding: const EdgeInsets.symmetric(vertical: 9),
                          ),
                          icon: const Icon(Icons.arrow_upward_rounded,
                              size: 17),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(isAr ? 'تسجيل دين' : 'Add Debt'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _buildTabButton(
                        0,
                        isAr
                            ? 'الآجلة (${_openInvoices.length})'
                            : 'Open (${_openInvoices.length})',
                      ),
                      const SizedBox(width: 6),
                      _buildTabButton(
                        1,
                        isAr
                            ? 'كل الفواتير (${_allInvoices.length})'
                            : 'Invoices (${_allInvoices.length})',
                      ),
                      const SizedBox(width: 6),
                      _buildTabButton(
                        2,
                        isAr
                            ? 'السجل (${_transactions.length})'
                            : 'Log (${_transactions.length})',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppTheme.borderOf(context)),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _selectedTab == 0
                      ? (_openInvoices.isEmpty
                          ? Center(
                              child: Text(
                                isAr
                                    ? 'لا توجد فواتير آجلة غير مسددة'
                                    : 'No unpaid credit invoices',
                                style: TextStyle(
                                  color: AppTheme.textSecondaryOf(context),
                                ),
                              ),
                            )
                          : ListView.builder(
                              controller: scrollController,
                              padding: const EdgeInsets.all(16),
                              itemCount: _openInvoices.length,
                              itemBuilder: (_, i) => _buildInvoiceItem(
                                _openInvoices[i],
                                settings,
                              ),
                            ))
                      : _selectedTab == 1
                          ? (_allInvoices.isEmpty
                              ? Center(
                                  child: Text(
                                    isAr
                                        ? 'لا توجد فواتير لهذا الحساب'
                                        : 'No invoices found',
                                    style: TextStyle(
                                      color: AppTheme.textSecondaryOf(context),
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  controller: scrollController,
                                  padding: const EdgeInsets.all(16),
                                  itemCount: _allInvoices.length,
                                  itemBuilder: (_, i) => _buildInvoiceItem(
                                    _allInvoices[i],
                                    settings,
                                  ),
                                ))
                          : (_transactions.isEmpty
                              ? Center(
                                  child: Text(
                                    isAr
                                        ? 'لا توجد حركات تحصيل أو مديونية بعد'
                                        : 'No transactions yet',
                                    style: TextStyle(
                                      color: AppTheme.textSecondaryOf(context),
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  controller: scrollController,
                                  padding: const EdgeInsets.all(16),
                                  itemCount: _transactions.length,
                                  itemBuilder: (_, i) => _buildTransactionItem(
                                    _transactions[i],
                                    settings,
                                  ),
                                )),
            ),
          ],
        );
      },
    );
  }
}