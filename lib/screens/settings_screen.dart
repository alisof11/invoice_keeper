import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../services/app_settings_service.dart';
import '../theme/app_theme.dart';
import 'backup_screen.dart';
import 'home_screen.dart';
import 'my_info_screen.dart';
import 'thermal_print_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const String _githubOwner = 'alisof11';
  static const String _githubRepo = 'invoice_keeper';
  static const String _currentAppVersion = '1.0.0';

  final AppSettingsService _settings = AppSettingsService.instance;

  late final TextEditingController _symbolController;
  late final TextEditingController _rateController;

  String _currency = 'USD';
  bool _showSypEquivalent = false;
  String _defaultPaymentType = 'نقدي';
  String _priceSuggestion = 'آخر سعر';
  String _thermalPaperWidth = 'mm80';
  bool _showSypInPrint = true;
  bool _showSignatureInPdf = true;
  bool _showCreditAlert = true;
  bool _isDarkMode = false;
  String _languageCode = 'ar';
  bool _isCheckingUpdates = false;

  String _lastSavedSymbol = '\$';
  String _lastSavedRate = '13000';

  @override
  void initState() {
    super.initState();
    _syncFromService();

    _symbolController = TextEditingController(text: _lastSavedSymbol);
    _rateController = TextEditingController(text: _lastSavedRate);

    _symbolController.addListener(_onDraftChanged);
    _rateController.addListener(_onDraftChanged);
  }

  void _syncFromService() {
    _currency = _settings.currency == 'SYP' ? 'SYP' : 'USD';
    _showSypEquivalent = _settings.showSypEquivalent;
    _defaultPaymentType = _settings.defaultPaymentType;
    _priceSuggestion = _settings.priceSuggestion;
    _thermalPaperWidth = _settings.thermalPaperWidth;
    _showSypInPrint = _settings.showSypInPrint;
    _showSignatureInPdf = _settings.showSignatureInPdf;
    _showCreditAlert = _settings.showCreditAlert;
    _isDarkMode = _settings.isDarkMode;
    _languageCode = _settings.languageCode;

    final initialSymbol = _settings.customCurrencySymbol.trim().isEmpty
        ? (_currency == 'USD' ? '\$' : 'ل.س')
        : _settings.customCurrencySymbol.trim();
    final initialRate = _formatRate(_settings.usdToSypRate);

    _lastSavedSymbol = initialSymbol;
    _lastSavedRate = initialRate;
  }

  void _onDraftChanged() {
    if (mounted) setState(() {});
  }

  String _formatRate(double rate) {
    if (rate <= 0) return '13000';
    if (rate == rate.roundToDouble()) return rate.toInt().toString();
    return rate.toString();
  }

  double get _savedRateValue =>
      AppSettingsService.parseFlexibleDouble(_lastSavedRate) ??
      _settings.usdToSypRate;

  bool get _hasSymbolChanges {
    final current = _symbolController.text.trim();
    return current.isNotEmpty && current != _lastSavedSymbol.trim();
  }

  bool get _hasRateChanges {
    final parsed = AppSettingsService.parseFlexibleDouble(_rateController.text);
    if (parsed == null || parsed <= 0) return false;
    return (parsed - _savedRateValue).abs() > 0.0001;
  }

  void _openHomeScreen() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
      (route) => false,
    );
  }

  Future<void> _saveSymbol() async {
    final symbol = _symbolController.text.trim();
    if (symbol.isEmpty) return;
    await _settings.setCustomCurrencySymbol(symbol);
    _lastSavedSymbol = symbol;
    if (!mounted) return;
    setState(() {});
    _showToast('تم حفظ رمز العملة');
  }

  Future<void> _saveRate() async {
    final rate = AppSettingsService.parseFlexibleDouble(_rateController.text);
    if (rate == null || rate <= 0) {
      _showToast('أدخل سعر تصريف صحيحاً أكبر من 0', isError: true);
      return;
    }
    await _settings.setUsdToSypRate(rate);
    final formatted = _formatRate(rate);
    _rateController.text = formatted;
    _lastSavedRate = formatted;
    if (!mounted) return;
    setState(() {});
    _showToast('تم حفظ سعر التصريف');
  }

  Future<void> _selectCurrency(String value) async {
    final suggestedSymbol = value == 'USD' ? '\$' : 'ل.س';
    await _settings.setCurrency(value);
    await _settings.setCustomCurrencySymbol(suggestedSymbol);
    if (!mounted) return;
    setState(() {
      _currency = value;
      _symbolController.value = TextEditingValue(
        text: suggestedSymbol,
        selection: TextSelection.collapsed(offset: suggestedSymbol.length),
      );
      _lastSavedSymbol = suggestedSymbol;
    });
    _showToast('تم تحديث العملة الأساسية');
  }

  Future<void> _confirmResetDefaults() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إعادة ضبط الإعدادات'),
        content: const Text(
          'سيتم إرجاع جميع إعدادات التطبيق إلى القيم الافتراضية دون المساس بالفواتير أو الحسابات.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إعادة ضبط'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    await _settings.resetToDefaults();
    _syncFromService();
    _symbolController.text = _lastSavedSymbol;
    _rateController.text = _lastSavedRate;
    if (!mounted) return;
    setState(() {});
    _showToast('تمت إعادة الإعدادات إلى الافتراضي');
  }

  List<int> _parseVersion(String raw) {
    final cleaned = raw.replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
    return cleaned
        .split('.')
        .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
  }

  bool _isNewerVersion(String currentVersion, String latestTag) {
    final currentParts = _parseVersion(currentVersion);
    final latestParts = _parseVersion(latestTag);
    final maxLen = currentParts.length > latestParts.length
        ? currentParts.length
        : latestParts.length;

    for (int i = 0; i < maxLen; i++) {
      final c = i < currentParts.length ? currentParts[i] : 0;
      final l = i < latestParts.length ? latestParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  Future<void> _copyUpdateUrl(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    _showToast('تم نسخ رابط التحديث، الصقه في المتصفح للتحميل');
  }

  Future<void> _checkForUpdates() async {
    if (_isCheckingUpdates) return;
    setState(() => _isCheckingUpdates = true);

    try {
      final uri = Uri.parse(
        'https://api.github.com/repos/$_githubOwner/$_githubRepo/releases/latest',
      );
      final response = await http.get(
        uri,
        headers: {'Accept': 'application/vnd.github+json'},
      );

      if (!mounted) return;

      if (response.statusCode == 404) {
        _showToast('لا توجد إصدارات منشورة على GitHub بعد');
        return;
      }

      if (response.statusCode != 200) {
        _showToast(
          'تعذر التحقق من التحديثات (${response.statusCode})',
          isError: true,
        );
        return;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final tagName = (data['tag_name'] ?? '').toString().trim();
      final htmlUrl = (data['html_url'] ??
              'https://github.com/$_githubOwner/$_githubRepo/releases')
          .toString()
          .trim();
      final notes = (data['body'] ?? '').toString().trim();

      String? apkUrl;
      final assets = data['assets'];
      if (assets is List) {
        for (final asset in assets) {
          if (asset is Map<String, dynamic>) {
            final name = (asset['name'] ?? '').toString().toLowerCase();
            final url = (asset['browser_download_url'] ?? '').toString();
            if (name.endsWith('.apk') && url.isNotEmpty) {
              apkUrl = url;
              break;
            }
          }
        }
      }

      if (tagName.isEmpty) {
        _showToast('تعذر قراءة رقم أحدث إصدار', isError: true);
        return;
      }

      final hasUpdate = _isNewerVersion(_currentAppVersion, tagName);
      final downloadUrl = apkUrl ?? htmlUrl;

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(hasUpdate ? 'يتوفر تحديث جديد ($tagName)' : 'التطبيق محدّث'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('الإصدار الحالي: $_currentAppVersion'),
                const SizedBox(height: 4),
                Text('أحدث إصدار: $tagName'),
                if (hasUpdate) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'رابط التحميل:',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    downloadUrl,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ],
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'ملاحظات الإصدار:',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(notes),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
            if (hasUpdate)
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _copyUpdateUrl(downloadUrl);
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('نسخ الرابط'),
              ),
          ],
        ),
      );
    } catch (_) {
      if (!mounted) return;
      _showToast('تحقق من الاتصال بالإنترنت ثم أعد المحاولة', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isCheckingUpdates = false);
      }
    }
  }

  void _showToast(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppTheme.danger : AppTheme.primaryDark,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  void dispose() {
    _symbolController.dispose();
    _rateController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rate = AppSettingsService.parseFlexibleDouble(_rateController.text) ?? 0;
    const sampleUsd = 100;
    final sampleSyp = (sampleUsd * rate).round();
    final activeSymbol = _symbolController.text.trim().isEmpty
        ? (_currency == 'USD' ? '\$' : 'ل.س')
        : _symbolController.text.trim();

    final saveButtonStyle = FilledButton.styleFrom(
      backgroundColor: AppTheme.primary,
      foregroundColor: Colors.white,
      disabledBackgroundColor: AppTheme.borderOf(context),
      disabledForegroundColor: AppTheme.textSecondaryOf(context),
    );

    final segmentedStyle = SegmentedButton.styleFrom(
      selectedBackgroundColor: AppTheme.primary,
      selectedForegroundColor: Colors.white,
      foregroundColor: AppTheme.textPrimaryOf(context),
    );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _openHomeScreen();
        },
        child: Scaffold(
          backgroundColor: AppTheme.backgroundOf(context),
          appBar: AppBar(
            title: const Text('الإعدادات'),
            centerTitle: true,
            leading: IconButton(
              tooltip: 'الشاشة الرئيسية',
              icon: const Icon(Icons.arrow_forward_rounded),
              onPressed: _openHomeScreen,
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              // 1. هوية المتجر والشعار
              _AccordionSection(
                initiallyExpanded: true,
                icon: Icons.storefront_rounded,
                title: 'معلوماتي وهوية المتجر',
                subtitle: _settings.storeName.isEmpty
                    ? 'شركة المهند'
                    : _settings.storeName,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.badge_outlined, color: AppTheme.primary),
                    title: Text(
                      _settings.storeName.isEmpty ? 'شركة المهند' : _settings.storeName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      _settings.storePhone.isEmpty ? '0959097995' : _settings.storePhone,
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const MyInfoScreen()),
                        );
                        if (mounted) setState(() {});
                      },
                      child: const Text('تعديل الشعار والبيانات'),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // 2. العملات وسعر التصريف
              _AccordionSection(
                initiallyExpanded: true,
                icon: Icons.currency_exchange_rounded,
                title: 'العملات وسعر التصريف',
                subtitle: 'العملة: $_currency • الرمز: $activeSymbol',
                children: [
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'العملة الأساسية',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    style: segmentedStyle,
                    showSelectedIcon: true,
                    segments: const [
                      ButtonSegment(value: 'USD', label: Text('دولار (\$)')),
                      ButtonSegment(value: 'SYP', label: Text('ليرة سورية (ل.س)')),
                    ],
                    selected: {_currency},
                    onSelectionChanged: (selection) => _selectCurrency(selection.first),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _symbolController,
                          textAlign: TextAlign.center,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'رمز العملة المخصص',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 54,
                        child: FilledButton.icon(
                          style: saveButtonStyle,
                          onPressed: _hasSymbolChanges ? _saveSymbol : null,
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: const Text('حفظ'),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _showSypEquivalent,
                    title: const Text(
                      'إظهار المعادل بالليرة السورية (ل.س)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'عرض القيمة المقابلة بجانب المبالغ',
                      style: TextStyle(fontSize: 12.5),
                    ),
                    onChanged: (val) async {
                      setState(() => _showSypEquivalent = val);
                      await _settings.setShowSypEquivalent(val);
                    },
                  ),
                  if (_showSypEquivalent) ...[
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _rateController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            textAlign: TextAlign.center,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'سعر التصريف (1 \$ = ؟ ل.س)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          height: 54,
                          child: FilledButton.icon(
                            style: saveButtonStyle,
                            onPressed: _hasRateChanges ? _saveRate : null,
                            icon: const Icon(Icons.save_rounded, size: 18),
                            label: const Text('حفظ'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppTheme.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'معاينة: 1 $activeSymbol = ${_formatRate(rate)} ل.س  •  $sampleUsd $activeSymbol = $sampleSyp ل.س',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppTheme.success,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ],
              ),

              const SizedBox(height: 12),

              // 3. الطباعة الحرارية وملفات PDF
              _AccordionSection(
                icon: Icons.print_rounded,
                title: 'الطباعة الحرارية وملفات PDF',
                subtitle: 'ورق $_thermalPaperWidth',
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.print_outlined, color: AppTheme.primary),
                    title: const Text('شاشة الطباعة الحرارية'),
                    subtitle: const Text('معاينة وطباعة الفواتير الحرارية'),
                    trailing: const Icon(Icons.chevron_left_rounded),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ThermalPrintScreen()),
                      );
                    },
                  ),
                  const Divider(height: 16),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'عرض ورق الطابعة الحرارية',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    style: segmentedStyle,
                    segments: const [
                      ButtonSegment(value: 'mm80', label: Text('80 mm')),
                      ButtonSegment(value: 'mm58', label: Text('58 mm')),
                    ],
                    selected: {_thermalPaperWidth},
                    onSelectionChanged: (selection) async {
                      final next = selection.first;
                      setState(() => _thermalPaperWidth = next);
                      await _settings.setThermalPaperWidth(next);
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _showSypInPrint,
                    title: const Text('إظهار المعادل بالليرة في الطباعة'),
                    onChanged: (val) async {
                      setState(() => _showSypInPrint = val);
                      await _settings.setShowSypInPrint(val);
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _showSignatureInPdf,
                    title: const Text('إظهار التوقيع في ملف PDF'),
                    onChanged: (val) async {
                      setState(() => _showSignatureInPdf = val);
                      await _settings.setShowSignatureInPdf(val);
                    },
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // 4. النسخ الاحتياطي والمزامنة
              _AccordionSection(
                icon: Icons.cloud_sync_rounded,
                title: 'النسخ الاحتياطي والمزامنة',
                subtitle: 'Google Drive وملفات النسخ المحلية',
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.backup_outlined, color: AppTheme.primary),
                    title: const Text('إدارة النسخ الاحتياطي'),
                    subtitle: const Text('تصدير، استيراد، أو رفع نسخة إلى Google Drive'),
                    trailing: FilledButton.tonal(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const BackupScreen()),
                        );
                      },
                      child: const Text('فتح النسخ'),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // 5. تفضيلات الفواتير والأسعار
              _AccordionSection(
                icon: Icons.receipt_long_rounded,
                title: 'تفضيلات الفواتير والأسعار',
                subtitle: 'الدفع الافتراضي: $_defaultPaymentType',
                children: [
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'طريقة الدفع الافتراضية للفاتورة الجديدة',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    style: segmentedStyle,
                    segments: const [
                      ButtonSegment(value: 'نقدي', label: Text('نقدي')),
                      ButtonSegment(value: 'آجل', label: Text('آجل')),
                    ],
                    selected: {_defaultPaymentType},
                    onSelectionChanged: (selection) async {
                      final next = selection.first;
                      setState(() => _defaultPaymentType = next);
                      await _settings.setDefaultPaymentType(next);
                    },
                  ),
                  const SizedBox(height: 14),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'اقتراح الأسعار عند الفوترة',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    style: segmentedStyle,
                    segments: const [
                      ButtonSegment(value: 'آخر سعر', label: Text('آخر سعر')),
                      ButtonSegment(value: 'بدون اقتراح', label: Text('بدون اقتراح')),
                    ],
                    selected: {_priceSuggestion},
                    onSelectionChanged: (selection) async {
                      final next = selection.first;
                      setState(() => _priceSuggestion = next);
                      await _settings.setPriceSuggestion(next);
                    },
                  ),
                  const Divider(height: 20),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _showCreditAlert,
                    title: const Text('تنبيه سقف الائتمان / الديون'),
                    onChanged: (val) async {
                      setState(() => _showCreditAlert = val);
                      await _settings.setShowCreditAlert(val);
                    },
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // 6. المظهر واللغة والصيانة
              _AccordionSection(
                icon: Icons.tune_rounded,
                title: 'المظهر واللغة والصيانة',
                subtitle: _isDarkMode ? 'الوضع الليلي' : 'الوضع النهاري',
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _isDarkMode,
                    title: const Text('الوضع الليلي'),
                    onChanged: (val) async {
                      setState(() => _isDarkMode = val);
                      await _settings.setDarkMode(val);
                    },
                  ),
                  const SizedBox(height: 8),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'لغة التطبيق',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    style: segmentedStyle,
                    segments: const [
                      ButtonSegment(value: 'ar', label: Text('العربية')),
                      ButtonSegment(value: 'en', label: Text('English')),
                    ],
                    selected: {_languageCode},
                    onSelectionChanged: (selection) async {
                      final next = selection.first;
                      setState(() => _languageCode = next);
                      await _settings.setLanguageCode(next);
                    },
                  ),
                  const Divider(height: 20),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.system_update_rounded, color: AppTheme.primary),
                    title: const Text('التحقق من التحديثات'),
                    subtitle: const Text('الإصدار الحالي: 1.0.0 • GitHub Releases'),
                    trailing: FilledButton.tonal(
                      onPressed: _isCheckingUpdates ? null : _checkForUpdates,
                      child: _isCheckingUpdates
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('فحص'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _confirmResetDefaults,
                      icon: const Icon(Icons.restore_rounded),
                      label: const Text('إعادة ضبط الإعدادات الافتراضية'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccordionSection extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;
  final bool initiallyExpanded;

  const _AccordionSection({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
    this.initiallyExpanded = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surfaceOf(context),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.borderOf(context)),
        ),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: initiallyExpanded,
            tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: AppTheme.primary, size: 22),
            ),
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
            subtitle: Text(
              subtitle,
              style: TextStyle(
                color: AppTheme.textSecondaryOf(context),
                fontSize: 12.5,
              ),
            ),
            children: children,
          ),
        ),
      ),
    );
  }
}