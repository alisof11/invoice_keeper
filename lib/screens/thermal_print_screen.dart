import 'package:flutter/material.dart';

import '../database/db_helper.dart';
import '../models/invoice.dart';
import '../services/app_settings_service.dart';
import '../services/thermal_print_service.dart';
import '../theme/app_theme.dart';

class ThermalPrintScreen extends StatefulWidget {
  const ThermalPrintScreen({super.key});

  @override
  State<ThermalPrintScreen> createState() => _ThermalPrintScreenState();
}

class _ThermalPrintScreenState extends State<ThermalPrintScreen> {
  List<Invoice> _invoices = [];
  Invoice? _selectedInvoice;
  List<InvoiceItem> _items = [];
  ThermalPaperWidth _paperWidth = ThermalPaperWidth.mm80;
  bool _isLoading = true;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _paperWidth = AppSettingsService.instance.thermalPaperWidth == 'mm58'
        ? ThermalPaperWidth.mm58
        : ThermalPaperWidth.mm80;
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final invoices = await DBHelper.instance.getInvoices();

      Invoice? selected = invoices.isNotEmpty ? invoices.first : null;
      List<InvoiceItem> items = [];
      if (selected?.id != null) {
        items = await DBHelper.instance.getInvoiceItems(selected!.id!);
      }

      if (!mounted) return;
      setState(() {
        _invoices = invoices;
        _selectedInvoice = selected;
        _items = items;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  Future<void> _selectInvoice(Invoice? invoice) async {
    if (invoice == null || invoice.id == null) return;
    setState(() {
      _selectedInvoice = invoice;
      _isBusy = true;
    });
    try {
      final items = await DBHelper.instance.getInvoiceItems(invoice.id!);
      if (!mounted) return;
      setState(() => _items = items);
    } finally {
      if (mounted) setState(() => _isBusy = false);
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

  Future<void> _printNow() async {
    final inv = _selectedInvoice;
    if (inv == null) return;
    setState(() => _isBusy = true);
    try {
      await ThermalPrintService.printReceipt(
        invoice: inv,
        items: _items,
        paperWidth: _paperWidth,
      );
    } catch (e) {
      _showSnack('تعذر الطباعة الحرارية: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _shareNow() async {
    final inv = _selectedInvoice;
    if (inv == null) return;
    setState(() => _isBusy = true);
    try {
      await ThermalPrintService.shareReceipt(
        invoice: inv,
        items: _items,
        paperWidth: _paperWidth,
      );
    } catch (e) {
      _showSnack('تعذر مشاركة الإيصال: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;
    final isAr = settings.isArabic;
    final inv = _selectedInvoice;
    final textPrimary = AppTheme.textPrimaryOf(context);

    return Scaffold(
      appBar: AppBar(title: Text(isAr ? 'طباعة حراري' : 'Thermal Print')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _invoices.isEmpty
              ? Center(
                  child: Text(
                    isAr
                        ? 'لا توجد فواتير لطباعتها'
                        : 'No invoices available to print',
                    style: TextStyle(color: AppTheme.textSecondaryOf(context)),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: AppTheme.cardDecorationOf(context),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isAr ? 'اختر الفاتورة' : 'Select Invoice',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<int>(
                            key: ValueKey(inv?.id),
                            initialValue: inv?.id,
                            isExpanded: true,
                            items: _invoices
                                .where((e) => e.id != null)
                                .map(
                                  (e) => DropdownMenuItem<int>(
                                    value: e.id!,
                                    child: Text(
                                      '#${e.id} • ${e.traderName} (${e.date})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (id) {
                              if (id == null) return;
                              final found = _invoices.firstWhere(
                                (e) => e.id == id,
                                orElse: () => _invoices.first,
                              );
                              _selectInvoice(found);
                            },
                          ),
                          const SizedBox(height: 14),
                          Text(
                            isAr ? 'عرض الورق الحراري' : 'Paper Width',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: ChoiceChip(
                                  label: const Text('80 mm'),
                                  selected:
                                      _paperWidth == ThermalPaperWidth.mm80,
                                  onSelected: (_) {
                                    setState(() =>
                                        _paperWidth = ThermalPaperWidth.mm80);
                                    settings.setThermalPaperWidth('mm80');
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: ChoiceChip(
                                  label: const Text('58 mm'),
                                  selected:
                                      _paperWidth == ThermalPaperWidth.mm58,
                                  onSelected: (_) {
                                    setState(() =>
                                        _paperWidth = ThermalPaperWidth.mm58);
                                    settings.setThermalPaperWidth('mm58');
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (inv != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: AppTheme.cardDecorationOf(context),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAr
                                  ? 'ملخص الإيصال #${inv.id}'
                                  : 'Receipt Summary #${inv.id}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppTheme.isDark(context)
                                    ? AppTheme.primaryLight
                                    : AppTheme.primary,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              isAr
                                  ? 'الطرف: ${inv.traderName} (${inv.traderType})'
                                  : 'Party: ${inv.traderName} (${inv.traderType})',
                              style: TextStyle(color: textPrimary),
                            ),
                            Text(
                              isAr
                                  ? 'عدد الأصناف: ${_items.length}'
                                  : 'Items count: ${_items.length}',
                              style: TextStyle(color: textPrimary),
                            ),
                            Text(
                              isAr
                                  ? 'الصافي: ${inv.total - inv.discount} ${settings.currency}'
                                  : 'Net: ${inv.total - inv.discount} ${settings.currency}',
                              style: TextStyle(color: textPrimary),
                            ),
                            if (settings.shouldShowSypEquivalent)
                              Text(
                                '≈ ${settings.formatSypEquivalent(inv.total - inv.discount)}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.success,
                                ),
                              ),
                            Text(
                              isAr
                                  ? 'المتبقي: ${inv.remaining} ${settings.currency}'
                                  : 'Remaining: ${inv.remaining} ${settings.currency}',
                              style: TextStyle(color: textPrimary),
                            ),
                            if (settings.shouldShowSypEquivalent)
                              Text(
                                '≈ ${settings.formatSypEquivalent(inv.remaining)}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.warning,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isBusy ? null : _printNow,
                            icon: const Icon(Icons.print_rounded),
                            label: Text(isAr ? 'طباعة حرارية' : 'Print'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _isBusy ? null : _shareNow,
                            icon: const Icon(Icons.share_rounded),
                            label: Text(isAr ? 'مشاركة إيصال' : 'Share'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
    );
  }
}