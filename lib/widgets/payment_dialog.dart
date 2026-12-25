import 'package:flutter/material.dart';

import '../database/db_helper.dart';
import '../models/invoice.dart';
import '../models/trader.dart';
import '../services/app_settings_service.dart';
import '../theme/app_theme.dart';

class PaymentDialog {
  PaymentDialog._();

  /// يعرض نافذة التحصيل / السداد الموحّدة.
  /// تعيد `true` إذا تم حفظ العملية بنجاح.
  static Future<bool> show(
    BuildContext context, {
    Trader? initialTrader,
    Invoice? initialInvoice,
    String? filterTraderType, // 'عميل' | 'مورد' | null
    String initialTxType = 'تحصيل', // 'تحصيل' | 'مديونية'
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => _PaymentDialogWidget(
        initialTrader: initialTrader,
        initialInvoice: initialInvoice,
        filterTraderType: filterTraderType,
        initialTxType: initialTxType,
      ),
    );
    return result == true;
  }
}

class _PaymentDialogWidget extends StatefulWidget {
  final Trader? initialTrader;
  final Invoice? initialInvoice;
  final String? filterTraderType;
  final String initialTxType;

  const _PaymentDialogWidget({
    this.initialTrader,
    this.initialInvoice,
    this.filterTraderType,
    this.initialTxType = 'تحصيل',
  });

  @override
  State<_PaymentDialogWidget> createState() => _PaymentDialogWidgetState();
}

class _PaymentDialogWidgetState extends State<_PaymentDialogWidget> {
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();

  List<Trader> _traders = [];
  Trader? _selectedTrader;

  List<Invoice> _unpaidInvoices = [];
  int? _selectedInvoiceId; // null = سداد عام من الرصيد

  String _txType = 'تحصيل';
  bool _isLoading = true;
  bool _isSaving = false;
  String? _errorText;

  bool get _isInvoiceLocked => widget.initialInvoice != null;
  bool get _isTraderLocked => widget.initialTrader != null || _isInvoiceLocked;

  Invoice? get _selectedInvoice {
    if (_isInvoiceLocked) return widget.initialInvoice;
    final id = _selectedInvoiceId;
    if (id == null) return null;
    for (final inv in _unpaidInvoices) {
      if (inv.id == id) return inv;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _txType = _isInvoiceLocked ? 'تحصيل' : widget.initialTxType;
    _initData();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  String _formatAmount(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  String _todayDate() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  Future<void> _initData() async {
    try {
      if (_isInvoiceLocked) {
        final inv = widget.initialInvoice!;
        final freshTrader = await DBHelper.instance.getTraderById(inv.traderId);
        if (!mounted) return;
        _selectedTrader = freshTrader ??
            Trader(
              id: inv.traderId,
              name: inv.traderName,
              type: inv.traderType,
              phone: '',
              balance: inv.remaining,
            );
        _selectedInvoiceId = inv.id;
        _amountController.text = _formatAmount(inv.remaining);
        setState(() => _isLoading = false);
        return;
      }

      if (widget.initialTrader != null) {
        final initial = widget.initialTrader!;
        Trader resolved = initial;
        if (initial.id != null) {
          final fresh = await DBHelper.instance.getTraderById(initial.id!);
          if (fresh != null) resolved = fresh;
        }
        _selectedTrader = resolved;
        if (resolved.id != null) {
          await _loadUnpaidForTrader(resolved.id!, resetSelection: true);
        }
        if (!mounted) return;
        setState(() => _isLoading = false);
        return;
      }

      final traders = await DBHelper.instance.getAllTraders(
        type: widget.filterTraderType,
      );
      if (!mounted) return;
      _traders = traders;
      if (traders.isNotEmpty) {
        _selectedTrader = traders.first;
        if (_selectedTrader!.id != null) {
          await _loadUnpaidForTrader(
            _selectedTrader!.id!,
            resetSelection: true,
          );
        }
      }
      if (!mounted) return;
      setState(() => _isLoading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = 'تعذر تحميل البيانات: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _loadUnpaidForTrader(
    int traderId, {
    bool resetSelection = false,
  }) async {
    final invoices = await DBHelper.instance.getUnpaidInvoices(
      traderId: traderId,
    );
    if (!mounted) return;
    setState(() {
      _unpaidInvoices = invoices;
      if (resetSelection) {
        _selectedInvoiceId = null;
      } else if (_selectedInvoiceId != null &&
          !invoices.any((i) => i.id == _selectedInvoiceId)) {
        _selectedInvoiceId = null;
      }
    });
  }

  Future<void> _submit() async {
    final settings = AppSettingsService.instance;
    final amount =
        AppSettingsService.parseFlexibleDouble(_amountController.text) ?? 0.0;

    if (amount <= 0) {
      setState(() => _errorText = 'يرجى إدخال مبلغ صحيح أكبر من الصفر');
      return;
    }

    final targetInvoice = _selectedInvoice;
    final targetTrader = _selectedTrader;

    if (targetTrader == null || targetTrader.id == null) {
      setState(() => _errorText = 'يرجى اختيار العميل أو المورد');
      return;
    }

    if (_txType == 'تحصيل' && targetInvoice != null) {
      if (amount > targetInvoice.remaining + 0.0001) {
        setState(() {
          _errorText =
              'المبلغ أكبر من المتبقي في الفاتورة (${_formatAmount(targetInvoice.remaining)} ${settings.currency})';
        });
        return;
      }
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    try {
      if (_txType == 'تحصيل' && targetInvoice?.id != null) {
        await DBHelper.instance.settleInvoicePayment(
          invoiceId: targetInvoice!.id!,
          amount: amount,
          date: _todayDate(),
          note: _noteController.text,
        );
      } else {
        final rawBalance = _txType == 'تحصيل'
            ? targetTrader.balance - amount
            : targetTrader.balance + amount;
        final newBalance = rawBalance.abs() < 0.0001 ? 0.0 : rawBalance;

        final tx = TransactionModel(
          traderId: targetTrader.id!,
          traderName: targetTrader.name,
          traderType: targetTrader.type,
          amount: amount,
          type: _txType,
          date: _todayDate(),
          note: _noteController.text.trim(),
        );

        await DBHelper.instance.recordTransactionAndUpdateBalance(
          tx: tx,
          newBalance: newBalance,
        );
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorText = 'تعذر حفظ العملية: $e';
      });
    }
  }

  Widget _buildTypeToggle({
    required BuildContext context,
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
              color: isSelected ? Colors.white : AppTheme.textPrimaryOf(context),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;
    final currency = settings.currency;
    final textPrimary = AppTheme.textPrimaryOf(context);
    final textSecondary = AppTheme.textSecondaryOf(context);
    final primaryColor =
        AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;

    final enteredAmount =
        AppSettingsService.parseFlexibleDouble(_amountController.text) ?? 0.0;
    final selectedInv = _selectedInvoice;
    final previewBalance = _selectedTrader == null
        ? 0.0
        : (_txType == 'تحصيل'
            ? _selectedTrader!.balance - enteredAmount
            : _selectedTrader!.balance + enteredAmount);

    final previewInvRemaining = selectedInv == null
        ? 0.0
        : (selectedInv.remaining - enteredAmount < 0.0
            ? 0.0
            : selectedInv.remaining - enteredAmount);

    final titleText = _isInvoiceLocked
        ? 'تسديد فاتورة #${widget.initialInvoice!.id}'
        : (_isTraderLocked
            ? _selectedTrader?.name ?? 'تحصيل / مديونية'
            : 'تسجيل عملية جديدة');

    return AlertDialog(
      backgroundColor: AppTheme.surfaceOf(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      title: Row(
        children: [
          Icon(
            _isInvoiceLocked
                ? Icons.receipt_long_rounded
                : Icons.account_balance_wallet_rounded,
            color: primaryColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              titleText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: primaryColor,
                fontWeight: FontWeight.bold,
                fontSize: 17,
              ),
            ),
          ),
        ],
      ),
      content: _isLoading
          ? const SizedBox(
              height: 110,
              child: Center(child: CircularProgressIndicator()),
            )
          : (!_isTraderLocked && _traders.isEmpty)
              ? Text(
                  'يرجى إضافة عميل أو مورد أولاً من شاشة الموردون والعملاء.',
                  style: TextStyle(color: textPrimary, fontSize: 13.5),
                )
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!_isTraderLocked) ...[
                        Text(
                          'اختر العميل أو المورد',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<int>(
                          key: ValueKey(_selectedTrader?.id),
                          initialValue: _selectedTrader?.id,
                          isExpanded: true,
                          items: _traders
                              .where((t) => t.id != null)
                              .map(
                                (t) => DropdownMenuItem<int>(
                                  value: t.id!,
                                  child: Text(
                                    '${t.name} (${t.type})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (id) async {
                            if (id == null) return;
                            final found = _traders.firstWhere(
                              (t) => t.id == id,
                              orElse: () => _traders.first,
                            );
                            setState(() {
                              _selectedTrader = found;
                              _selectedInvoiceId = null;
                              _errorText = null;
                            });
                            await _loadUnpaidForTrader(id, resetSelection: true);
                          },
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (_selectedTrader != null)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppTheme.backgroundOf(context),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppTheme.borderOf(context)),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    _isInvoiceLocked
                                        ? '${_selectedTrader!.name} (${_selectedTrader!.type})'
                                        : 'الرصيد الحالي:',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '${_formatAmount(_selectedTrader!.balance)} $currency',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.bold,
                                      color: textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                              if (_isInvoiceLocked && selectedInv != null) ...[
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'المتبقي على الفاتورة #${selectedInv.id}:',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: AppTheme.danger,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      '${_formatAmount(selectedInv.remaining)} $currency',
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.danger,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      if (!_isInvoiceLocked) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _buildTypeToggle(
                                context: context,
                                label: 'تحصيل (سداد)',
                                isSelected: _txType == 'تحصيل',
                                color: AppTheme.success,
                                onTap: () => setState(() {
                                  _txType = 'تحصيل';
                                  _errorText = null;
                                }),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _buildTypeToggle(
                                context: context,
                                label: 'مديونية (دين)',
                                isSelected: _txType == 'مديونية',
                                color: AppTheme.danger,
                                onTap: () => setState(() {
                                  _txType = 'مديونية';
                                  _selectedInvoiceId = null;
                                  _errorText = null;
                                }),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (!_isInvoiceLocked &&
                          _txType == 'تحصيل' &&
                          _unpaidInvoices.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          'تخصيص السداد لفاتورة آجلة (اختياري)',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<int?>(
                          key: ValueKey(
                            '${_selectedTrader?.id}_$_selectedInvoiceId',
                          ),
                          initialValue: _selectedInvoiceId,
                          isExpanded: true,
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('سداد عام من الرصيد'),
                            ),
                            ..._unpaidInvoices
                                .where((i) => i.id != null)
                                .map(
                                  (inv) => DropdownMenuItem<int?>(
                                    value: inv.id,
                                    child: Text(
                                      'فاتورة #${inv.id} • متبقٍ ${_formatAmount(inv.remaining)} $currency',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                          ],
                          onChanged: (val) {
                            setState(() {
                              _selectedInvoiceId = val;
                              _errorText = null;
                              if (val != null) {
                                final match = _unpaidInvoices.firstWhere(
                                  (i) => i.id == val,
                                );
                                _amountController.text =
                                    _formatAmount(match.remaining);
                              }
                            });
                          },
                        ),
                      ],
                      const SizedBox(height: 14),
                      TextField(
                        controller: _amountController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() => _errorText = null),
                        decoration: InputDecoration(
                          labelText: 'المبلغ *',
                          prefixIcon: const Icon(Icons.payments_outlined),
                          suffixText: currency,
                        ),
                      ),
                      if (_txType == 'تحصيل' && selectedInv != null) ...[
                        const SizedBox(height: 6),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 2,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () {
                              setState(() {
                                _amountController.text =
                                    _formatAmount(selectedInv.remaining);
                                _errorText = null;
                              });
                            },
                            icon: const Icon(Icons.done_all_rounded, size: 16),
                            label: Text(
                              'سداد كامل (${_formatAmount(selectedInv.remaining)} $currency)',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                      if (settings.shouldShowSypEquivalent &&
                          enteredAmount > 0) ...[
                        const SizedBox(height: 2),
                        Text(
                          '≈ ${settings.formatSypEquivalent(enteredAmount)}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.success,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        controller: _noteController,
                        decoration: const InputDecoration(
                          labelText: 'ملاحظة (اختياري)',
                          prefixIcon: Icon(Icons.notes_rounded),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (_txType == 'تحصيل'
                                  ? AppTheme.success
                                  : AppTheme.danger)
                              .withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          children: [
                            if (_txType == 'تحصيل' && selectedInv != null) ...[
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'المتبقي بالفاتورة بعد السداد:',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: textPrimary,
                                    ),
                                  ),
                                  Text(
                                    '${_formatAmount(previewInvRemaining)} $currency',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: previewInvRemaining <= 0.0001
                                          ? AppTheme.success
                                          : AppTheme.warning,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                            ],
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'الرصيد بعد العملية:',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary,
                                  ),
                                ),
                                Text(
                                  '${_formatAmount(previewBalance)} $currency',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.bold,
                                    color: _txType == 'تحصيل'
                                        ? AppTheme.success
                                        : AppTheme.danger,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (_errorText != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.danger.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _errorText!,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.danger,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
      actionsPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      actions: [
        OutlinedButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context, false),
          child: const Text('إلغاء'),
        ),
        if (!_isLoading && (_isTraderLocked || _traders.isNotEmpty))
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
            label: Text(
              _isSaving
                  ? 'جاري الحفظ...'
                  : (_txType == 'تحصيل' && selectedInv != null
                      ? 'تأكيد السداد'
                      : 'حفظ العملية'),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  _txType == 'تحصيل' ? AppTheme.success : AppTheme.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: _isSaving ? null : _submit,
          ),
      ],
    );
  }
}