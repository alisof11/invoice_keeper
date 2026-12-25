import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/db_helper.dart';
import '../theme/app_theme.dart';

class ItemsSearchScreen extends StatefulWidget {
  const ItemsSearchScreen({super.key});

  @override
  State<ItemsSearchScreen> createState() => _ItemsSearchScreenState();
}

class _ItemsSearchScreenState extends State<ItemsSearchScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<ItemMovement> _results = [];
  String _selectedTraderType = 'الكل'; // 'الكل' | 'عميل' | 'مورد'
  String? _fromDate;
  String? _toDate;

  String _currency = '\$';
  bool _isLoading = true;

  double _totalQty = 0.0;
  double _totalAmount = 0.0;

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final prefs = await SharedPreferences.getInstance();
    final savedCurrency = prefs.getString('currency') ?? '\$';
    if (mounted) {
      setState(() {
        _currency = savedCurrency.trim().isEmpty ? '\$' : savedCurrency.trim();
      });
    }
    await _loadResults();
  }

  Future<void> _loadResults() async {
    setState(() => _isLoading = true);

    final rows = await DBHelper.instance.searchInvoiceItems(
      query: _searchController.text,
      traderType: _selectedTraderType,
      fromDate: _fromDate,
      toDate: _toDate,
    );

    double qtySum = 0.0;
    double amountSum = 0.0;
    for (final row in rows) {
      qtySum += row.qty;
      amountSum += row.subtotal;
    }

    if (!mounted) return;
    setState(() {
      _results = rows;
      _totalQty = qtySum;
      _totalAmount = amountSum;
      _isLoading = false;
    });
  }

  String _formatAmount(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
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
      locale: const Locale('ar', 'AE'),
    );

    if (picked != null) {
      setState(() {
        if (isFrom) {
          _fromDate = _formatDate(picked);
        } else {
          _toDate = _formatDate(picked);
        }
      });
      await _loadResults();
    }
  }

  void _clearDateFilter() {
    setState(() {
      _fromDate = null;
      _toDate = null;
    });
    _loadResults();
  }

  Widget _buildSummaryHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppTheme.primary, AppTheme.primaryDark],
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(22),
          bottomRight: Radius.circular(22),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildMiniSummaryCard(
              title: 'الحركات',
              value: '${_results.length}',
              color: AppTheme.primary,
              icon: Icons.list_alt_rounded,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildMiniSummaryCard(
              title: 'إجمالي الكمية',
              value: _formatAmount(_totalQty),
              color: AppTheme.warning,
              icon: Icons.inventory_2_rounded,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildMiniSummaryCard(
              title: 'الإجمالي',
              value: '${_formatAmount(_totalAmount)} $_currency',
              color: AppTheme.success,
              icon: Icons.payments_rounded,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniSummaryCard({
    required String title,
    required String value,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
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
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textSecondary,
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
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    Color activeColor = AppTheme.primary,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? activeColor : AppTheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? activeColor : AppTheme.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: isSelected ? Colors.white : AppTheme.textPrimary,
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
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: value != null ? AppTheme.primary : AppTheme.border,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.calendar_today_rounded,
                size: 15,
                color:
                    value != null ? AppTheme.primary : AppTheme.textSecondary,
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
                        ? AppTheme.primary
                        : AppTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResultCard(ItemMovement item) {
    final isCustomer = item.traderType == 'عميل';
    final typeColor = isCustomer ? AppTheme.primary : AppTheme.warning;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.itemName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'فاتورة #${item.invoiceId}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: typeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  item.traderType,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: typeColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.traderName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
              const Icon(
                Icons.event_rounded,
                size: 13,
                color: AppTheme.textSecondary,
              ),
              const SizedBox(width: 4),
              Text(
                item.date,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
          const Divider(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildMetric(
                'الكمية',
                _formatAmount(item.qty),
                AppTheme.textPrimary,
              ),
              _buildMetric(
                'السعر',
                '${_formatAmount(item.price)} $_currency',
                AppTheme.textPrimary,
              ),
              _buildMetric(
                'الإجمالي',
                '${_formatAmount(item.subtotal)} $_currency',
                AppTheme.success,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetric(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            color: AppTheme.textSecondary,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('بحث الأصناف'),
      ),
      body: Column(
        children: [
          _buildSummaryHeader(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (_) => _loadResults(),
                  decoration: InputDecoration(
                    hintText: 'بحث باسم الصنف أو العميل/المورد...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            onPressed: () {
                              _searchController.clear();
                              _loadResults();
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildFilterChip(
                      label: 'الكل',
                      isSelected: _selectedTraderType == 'الكل',
                      onTap: () {
                        setState(() => _selectedTraderType = 'الكل');
                        _loadResults();
                      },
                    ),
                    const SizedBox(width: 6),
                    _buildFilterChip(
                      label: 'عميل',
                      isSelected: _selectedTraderType == 'عميل',
                      onTap: () {
                        setState(() => _selectedTraderType = 'عميل');
                        _loadResults();
                      },
                    ),
                    const SizedBox(width: 6),
                    _buildFilterChip(
                      label: 'مورد',
                      isSelected: _selectedTraderType == 'مورد',
                      activeColor: AppTheme.warning,
                      onTap: () {
                        setState(() => _selectedTraderType = 'مورد');
                        _loadResults();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _buildDateButton(
                      label: 'من تاريخ',
                      value: _fromDate,
                      onTap: () => _pickDate(isFrom: true),
                    ),
                    const SizedBox(width: 8),
                    _buildDateButton(
                      label: 'إلى تاريخ',
                      value: _toDate,
                      onTap: () => _pickDate(isFrom: false),
                    ),
                    if (_fromDate != null || _toDate != null) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'مسح التاريخ',
                        onPressed: _clearDateFilter,
                        style: IconButton.styleFrom(
                          backgroundColor:
                              AppTheme.danger.withValues(alpha: 0.1),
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
                : _results.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.manage_search_rounded,
                              size: 64,
                              color: AppTheme.textSecondary
                                  .withValues(alpha: 0.4),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'لا توجد حركات أصناف مطابقة',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        color: AppTheme.primary,
                        onRefresh: _loadResults,
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          itemCount: _results.length,
                          itemBuilder: (context, index) {
                            return _buildResultCard(_results[index]);
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}