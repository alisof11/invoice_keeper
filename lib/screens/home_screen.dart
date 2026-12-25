import 'package:flutter/material.dart';

import '../database/db_helper.dart';
import '../services/app_settings_service.dart';
import '../theme/app_theme.dart';
import 'invoices_search_screen.dart';
import 'items_screen.dart';
import 'items_search_screen.dart';
import 'new_invoice_screen.dart';
import 'settings_screen.dart';
import 'traders_screen.dart';
import 'transactions_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  double _customersTotal = 0.0;
  double _suppliersTotal = 0.0;
  int _todayInvoicesCount = 0;
  int _totalInvoicesCount = 0;
  int _openInvoicesCount = 0;
  double _openInvoicesRemaining = 0.0;
  bool _isLoadingStats = true;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    try {
      final traders = await DBHelper.instance.getAllTraders();
      final invoices = await DBHelper.instance.getInvoices();

      double customersSum = 0.0;
      double suppliersSum = 0.0;

      for (final trader in traders) {
        if (trader.type == 'عميل') {
          customersSum += trader.balance;
        } else if (trader.type == 'مورد') {
          suppliersSum += trader.balance;
        }
      }

      final now = DateTime.now();
      final todayStr =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

      int todayCount = 0;
      int openCount = 0;
      double openRemaining = 0.0;

      for (final invoice in invoices) {
        if (invoice.date == todayStr) {
          todayCount++;
        }
        if (invoice.remaining > 0.0001) {
          openCount++;
          openRemaining += invoice.remaining;
        }
      }

      if (!mounted) return;
      setState(() {
        _customersTotal = customersSum;
        _suppliersTotal = suppliersSum;
        _todayInvoicesCount = todayCount;
        _totalInvoicesCount = invoices.length;
        _openInvoicesCount = openCount;
        _openInvoicesRemaining = openRemaining;
        _isLoadingStats = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingStats = false;
      });
    }
  }

  String _formatAmount(double value) {
    if (value.abs() < 0.0001) return '0';
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  Future<void> _openNewInvoice() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const NewInvoiceScreen()),
    );
    await _loadDashboardData();
  }

  Future<void> _openTradersScreen() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const TradersScreen()),
    );
    await _loadDashboardData();
  }

  Future<void> _openItemsScreen() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ItemsScreen()),
    );
    await _loadDashboardData();
  }

  Future<void> _openTransactionsScreen({
    String initialTraderType = 'الكل',
    int initialTab = 0,
  }) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TransactionsScreen(
          initialTraderType: initialTraderType,
          initialTab: initialTab,
        ),
      ),
    );
    await _loadDashboardData();
  }

  Future<void> _openInvoicesSearchScreen() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const InvoicesSearchScreen()),
    );
    await _loadDashboardData();
  }

  Future<void> _openItemsSearchScreen() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ItemsSearchScreen()),
    );
    await _loadDashboardData();
  }

  Future<void> _openSettingsScreen() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
    await _loadDashboardData();
  }

  Widget _buildHeaderDashboard(AppSettingsService settings) {
    final isAr = settings.isArabic;
    final showSyp = settings.shouldShowSypEquivalent && !_isLoadingStats;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: AppTheme.isDark(context)
              ? const [AppTheme.primaryDark, Color(0xFF0F172A)]
              : const [AppTheme.primary, AppTheme.primaryDark],
        ),
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  title: isAr ? 'حسابات العملاء' : 'Customers',
                  subtitle: isAr ? 'لنا' : 'Receivable',
                  value: _isLoadingStats
                      ? '...'
                      : '${_formatAmount(_customersTotal)} ${settings.currency}',
                  secondaryValue: showSyp
                      ? '≈ ${settings.formatSypEquivalent(_customersTotal)}'
                      : null,
                  icon: Icons.south_west_rounded,
                  accentColor: AppTheme.success,
                  onTap: () => _openTransactionsScreen(
                    initialTraderType: 'عميل',
                    initialTab: 0,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildStatCard(
                  title: isAr ? 'حسابات الموردين' : 'Suppliers',
                  subtitle: isAr ? 'علينا' : 'Payable',
                  value: _isLoadingStats
                      ? '...'
                      : '${_formatAmount(_suppliersTotal)} ${settings.currency}',
                  secondaryValue: showSyp
                      ? '≈ ${settings.formatSypEquivalent(_suppliersTotal)}'
                      : null,
                  icon: Icons.north_east_rounded,
                  accentColor: AppTheme.danger,
                  onTap: () => _openTransactionsScreen(
                    initialTraderType: 'مورد',
                    initialTab: 0,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _buildMiniStat(
                    isAr ? 'فواتير اليوم' : 'Today',
                    _isLoadingStats ? '-' : '$_todayInvoicesCount',
                    onTap: _openInvoicesSearchScreen,
                  ),
                ),
                Container(width: 1, height: 26, color: Colors.white24),
                Expanded(
                  child: _buildMiniStat(
                    isAr ? 'إجمالي الفواتير' : 'Total',
                    _isLoadingStats ? '-' : '$_totalInvoicesCount',
                    onTap: _openInvoicesSearchScreen,
                  ),
                ),
                Container(width: 1, height: 26, color: Colors.white24),
                Expanded(
                  child: _buildMiniStat(
                    isAr ? 'العملة' : 'Currency',
                    settings.currency,
                    onTap: _openSettingsScreen,
                  ),
                ),
              ],
            ),
          ),
          if (settings.showCreditAlert &&
              !_isLoadingStats &&
              _openInvoicesCount > 0) ...[
            const SizedBox(height: 10),
            Material(
              color: AppTheme.warning.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _openTransactionsScreen(
                  initialTraderType: 'الكل',
                  initialTab: 0,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.warning.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.pending_actions_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                isAr
                                    ? 'فواتير آجلة مفتوحة: $_openInvoicesCount (${_formatAmount(_openInvoicesRemaining)} ${settings.currency})'
                                    : 'Open credit invoices: $_openInvoicesCount (${_formatAmount(_openInvoicesRemaining)} ${settings.currency})',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            if (showSyp)
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  '≈ ${settings.formatSypEquivalent(_openInvoicesRemaining)}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.white.withValues(alpha: 0.88),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isAr ? 'تسديد' : 'Settle',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatCard({
    required String title,
    required String subtitle,
    required String value,
    String? secondaryValue,
    required IconData icon,
    required Color accentColor,
    required VoidCallback onTap,
  }) {
    final isDark = AppTheme.isDark(context);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: isDark ? Border.all(color: AppTheme.borderOf(context)) : null,
        boxShadow: isDark
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: Material(
        color: AppTheme.surfaceOf(context),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(icon, size: 16, color: accentColor),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: accentColor,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: AppTheme.textSecondaryOf(context),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textSecondaryOf(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimaryOf(context),
                    ),
                  ),
                ),
                if (secondaryValue != null) ...[
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      secondaryValue,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: accentColor,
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

  Widget _buildMiniStat(
    String label,
    String value, {
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.5,
                  color: Colors.white.withValues(alpha: 0.82),
                ),
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroActionCard(bool isAr) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _openNewInvoice,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppTheme.primaryLight, AppTheme.primary],
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withValues(alpha: 0.25),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.post_add_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAr ? 'فاتورة جديدة' : 'New Invoice',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isAr
                          ? 'إصدار فاتورة عميل أو مورد وحفظها'
                          : 'Create and save a customer or supplier invoice',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.white,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 16,
            decoration: BoxDecoration(
              color: AppTheme.isDark(context)
                  ? AppTheme.primaryLight
                  : AppTheme.primary,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPrimaryOf(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGridCard({
    required String title,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: AppTheme.cardDecorationOf(context),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 28, color: color),
              ),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimaryOf(context),
                  ),
                ),
              ),
            ],
          ),
        ),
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
        final suggestionText = isAr
            ? settings.priceSuggestion
            : (settings.priceSuggestion == 'آخر سعر'
                ? 'Last price'
                : 'No suggestion');

        return Scaffold(
          appBar: AppBar(
            title: Text(isAr ? 'حفظ الفواتير والحسابات' : 'Invoice Keeper'),
            actions: [
              IconButton(
                icon: const Icon(Icons.settings_outlined),
                tooltip: isAr ? 'الإعدادات' : 'Settings',
                onPressed: _openSettingsScreen,
              ),
            ],
          ),
          body: RefreshIndicator(
            color: AppTheme.isDark(context)
                ? AppTheme.primaryLight
                : AppTheme.primary,
            onRefresh: _loadDashboardData,
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _buildHeaderDashboard(settings),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeroActionCard(isAr),
                      const SizedBox(height: 20),
                      _buildSectionTitle(
                        isAr ? 'الإدارة والحسابات' : 'Management & Accounts',
                      ),
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 1.38,
                        children: [
                          _buildGridCard(
                            title: isAr ? 'الموردون والعملاء' : 'Traders',
                            icon: Icons.groups_rounded,
                            color: AppTheme.primaryLight,
                            onTap: _openTradersScreen,
                          ),
                          _buildGridCard(
                            title: isAr ? 'الأصناف' : 'Items',
                            icon: Icons.inventory_2_rounded,
                            color: const Color(0xFF0D9488),
                            onTap: _openItemsScreen,
                          ),
                          _buildGridCard(
                            title: isAr
                                ? 'التحصيل والمديونية'
                                : 'Payments & Debt',
                            icon: Icons.account_balance_wallet_rounded,
                            color: AppTheme.success,
                            onTap: () => _openTransactionsScreen(),
                          ),
                          _buildGridCard(
                            title: isAr ? 'بحث الفواتير' : 'Search Invoices',
                            icon: Icons.receipt_long_rounded,
                            color: const Color(0xFF6366F1),
                            onTap: _openInvoicesSearchScreen,
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      _buildSectionTitle(
                        isAr ? 'البحث والخدمات' : 'Search & Tools',
                      ),
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 1.38,
                        children: [
                          _buildGridCard(
                            title: isAr ? 'بحث الأصناف' : 'Search Items',
                            icon: Icons.manage_search_rounded,
                            color: AppTheme.warning,
                            onTap: _openItemsSearchScreen,
                          ),
                          _buildGridCard(
                            title: isAr ? 'الإعدادات' : 'Settings',
                            icon: Icons.tune_rounded,
                            color: const Color(0xFF0284C7),
                            onTap: _openSettingsScreen,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.surfaceOf(context),
                border: Border(top: BorderSide(color: AppTheme.borderOf(context))),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      isAr
                          ? 'اقتراح السعر: $suggestionText'
                          : 'Price: $suggestionText',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondaryOf(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: _openSettingsScreen,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.currency_exchange_rounded,
                            size: 16,
                            color: AppTheme.isDark(context)
                                ? AppTheme.primaryLight
                                : AppTheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isAr
                                ? 'العملة: ${settings.currency}'
                                : 'Currency: ${settings.currency}',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.isDark(context)
                                  ? AppTheme.primaryLight
                                  : AppTheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}