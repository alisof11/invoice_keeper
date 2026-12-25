import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettingsService extends ChangeNotifier {
  AppSettingsService._();
  static final AppSettingsService instance = AppSettingsService._();

  // مفاتيح الحفظ الأساسية (متوافقة مع النسخة القديمة)
  static const String _currencyKey = 'currency';
  static const String _customSymbolKey = 'custom_currency_symbol';
  static const String _priceSuggestionKey = 'price_suggestion';
  static const String _showSypKey = 'show_syp';
  static const String _exchangeRateSypKey = 'exchange_rate_syp';
  static const String _thermalPaperWidthKey = 'thermal_paper_width';
  static const String _languageCodeKey = 'app_language';
  static const String _darkModeKey = 'dark_mode';

  // مفاتيح الإعدادات الإضافية
  static const String _defaultPaymentTypeKey = 'default_payment_type';
  static const String _showSypInPrintKey = 'show_syp_in_print';
  static const String _showSignatureInPdfKey = 'show_signature_in_pdf';
  static const String _showCreditAlertKey = 'show_credit_alert';

  // هوية المتجر
  static const String _storeNameKey = 'store_name';
  static const String _storePhoneKey = 'store_phone';

  String _currency = 'USD';
  String _customCurrencySymbol = '\$';
  String _priceSuggestion = 'آخر سعر';
  bool _showSyp = false;
  double _exchangeRateSyp = 13000.0;
  String _thermalPaperWidth = 'mm80';
  String _languageCode = 'ar';
  bool _isDarkMode = false;

  String _defaultPaymentType = 'نقدي';
  bool _showSypInPrint = true;
  bool _showSignatureInPdf = true;
  bool _showCreditAlert = true;

  String _storeName = 'شركة المهند';
  String _storePhone = '0959097995';

  bool _loaded = false;

  String get currency => _currency;
  String get customCurrencySymbol => _customCurrencySymbol;
  String get priceSuggestion => _priceSuggestion;
  bool get showSyp => _showSyp;
  bool get showSypEquivalent => _showSyp;
  double get exchangeRateSyp => _exchangeRateSyp;
  double get usdToSypRate => _exchangeRateSyp;
  String get thermalPaperWidth => _thermalPaperWidth;
  String get languageCode => _languageCode;
  bool get isDarkMode => _isDarkMode;
  bool get isArabic => _languageCode != 'en';

  String get defaultPaymentType => _defaultPaymentType;
  bool get showSypInPrint => _showSypInPrint;
  bool get showSignatureInPdf => _showSignatureInPdf;
  bool get showCreditAlert => _showCreditAlert;

  String get storeName => _storeName;
  String get storePhone => _storePhone;

  Locale get locale =>
      _languageCode == 'en' ? const Locale('en', 'US') : const Locale('ar', 'AE');

  ThemeMode get themeMode => _isDarkMode ? ThemeMode.dark : ThemeMode.light;

  bool get shouldShowSypEquivalent =>
      _showSyp &&
      _exchangeRateSyp > 0 &&
      _currency.trim() != 'ل.س' &&
      _currency.trim().toUpperCase() != 'SYP';

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();

    final rawCurrency = (prefs.getString(_currencyKey) ?? 'USD').trim();
    if (rawCurrency == '\$' || rawCurrency.toUpperCase() == 'USD') {
      _currency = 'USD';
    } else if (rawCurrency == 'ل.س' || rawCurrency.toUpperCase() == 'SYP') {
      _currency = 'SYP';
    } else {
      _currency = rawCurrency.isEmpty ? 'USD' : rawCurrency;
    }

    final savedSymbol = (prefs.getString(_customSymbolKey) ?? '').trim();
    _customCurrencySymbol = savedSymbol.isEmpty
        ? (_currency == 'SYP' ? 'ل.س' : '\$')
        : savedSymbol;

    final savedSuggestion = prefs.getString(_priceSuggestionKey) ?? 'آخر سعر';
    _priceSuggestion =
        (savedSuggestion == 'آخر سعر' || savedSuggestion == 'بدون اقتراح')
            ? savedSuggestion
            : 'آخر سعر';

    _showSyp = prefs.getBool(_showSypKey) ?? false;

    final savedRate = prefs.getDouble(_exchangeRateSypKey) ?? 13000.0;
    _exchangeRateSyp = savedRate > 0 ? savedRate : 13000.0;

    final savedWidth = prefs.getString(_thermalPaperWidthKey) ?? 'mm80';
    _thermalPaperWidth = savedWidth == 'mm58' ? 'mm58' : 'mm80';

    final savedLang = prefs.getString(_languageCodeKey) ?? 'ar';
    _languageCode = savedLang == 'en' ? 'en' : 'ar';

    _isDarkMode = prefs.getBool(_darkModeKey) ?? false;

    final savedPayType = prefs.getString(_defaultPaymentTypeKey) ?? 'نقدي';
    _defaultPaymentType = savedPayType == 'آجل' ? 'آجل' : 'نقدي';

    _showSypInPrint = prefs.getBool(_showSypInPrintKey) ?? true;
    _showSignatureInPdf = prefs.getBool(_showSignatureInPdfKey) ?? true;
    _showCreditAlert = prefs.getBool(_showCreditAlertKey) ?? true;

    _storeName = (prefs.getString(_storeNameKey) ?? 'شركة المهند').trim();
    _storePhone = (prefs.getString(_storePhoneKey) ?? '0959097995').trim();

    _loaded = true;
    notifyListeners();
  }

  Future<void> setCurrency(String value) async {
    final clean = value.trim().isEmpty ? 'USD' : value.trim();
    _currency = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_currencyKey, clean);
    notifyListeners();
  }

  Future<void> setCustomCurrencySymbol(String symbol) async {
    final clean = symbol.trim().isEmpty ? '\$' : symbol.trim();
    _customCurrencySymbol = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_customSymbolKey, clean);
    notifyListeners();
  }

  Future<void> setPriceSuggestion(String value) async {
    final clean = value == 'بدون اقتراح' ? 'بدون اقتراح' : 'آخر سعر';
    _priceSuggestion = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_priceSuggestionKey, clean);
    notifyListeners();
  }

  Future<void> setShowSyp(bool enabled) async {
    _showSyp = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showSypKey, enabled);
    notifyListeners();
  }

  Future<void> setShowSypEquivalent(bool enabled) => setShowSyp(enabled);

  Future<void> setExchangeRateSyp(double rate) async {
    if (rate <= 0) return;
    _exchangeRateSyp = rate;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_exchangeRateSypKey, rate);
    notifyListeners();
  }

  Future<void> setUsdToSypRate(double rate) => setExchangeRateSyp(rate);

  Future<void> setThermalPaperWidth(String width) async {
    final clean = width == 'mm58' ? 'mm58' : 'mm80';
    _thermalPaperWidth = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_thermalPaperWidthKey, clean);
    notifyListeners();
  }

  Future<void> setLanguageCode(String code) async {
    final clean = code == 'en' ? 'en' : 'ar';
    _languageCode = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languageCodeKey, clean);
    notifyListeners();
  }

  Future<void> setDarkMode(bool enabled) async {
    _isDarkMode = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_darkModeKey, enabled);
    notifyListeners();
  }

  Future<void> setDefaultPaymentType(String type) async {
    final clean = type == 'آجل' ? 'آجل' : 'نقدي';
    _defaultPaymentType = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_defaultPaymentTypeKey, clean);
    notifyListeners();
  }

  Future<void> setShowSypInPrint(bool enabled) async {
    _showSypInPrint = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showSypInPrintKey, enabled);
    notifyListeners();
  }

  Future<void> setShowSignatureInPdf(bool enabled) async {
    _showSignatureInPdf = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showSignatureInPdfKey, enabled);
    notifyListeners();
  }

  Future<void> setShowCreditAlert(bool enabled) async {
    _showCreditAlert = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showCreditAlertKey, enabled);
    notifyListeners();
  }

  Future<void> updateStoreInfo({required String name, required String phone}) async {
    _storeName = name.trim();
    _storePhone = phone.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storeNameKey, _storeName);
    await prefs.setString(_storePhoneKey, _storePhone);
    notifyListeners();
  }

  Future<void> resetToDefaults() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in [
      _currencyKey,
      _customSymbolKey,
      _priceSuggestionKey,
      _showSypKey,
      _exchangeRateSypKey,
      _thermalPaperWidthKey,
      _languageCodeKey,
      _darkModeKey,
      _defaultPaymentTypeKey,
      _showSypInPrintKey,
      _showSignatureInPdfKey,
      _showCreditAlertKey,
    ]) {
      await prefs.remove(key);
    }

    _currency = 'USD';
    _customCurrencySymbol = '\$';
    _priceSuggestion = 'آخر سعر';
    _showSyp = false;
    _exchangeRateSyp = 13000.0;
    _thermalPaperWidth = 'mm80';
    _languageCode = 'ar';
    _isDarkMode = false;
    _defaultPaymentType = 'نقدي';
    _showSypInPrint = true;
    _showSignatureInPdf = true;
    _showCreditAlert = true;
    notifyListeners();
  }

  String formatSypEquivalent(double baseAmount) {
    final sypValue = baseAmount * _exchangeRateSyp;
    final rounded = sypValue.round();
    final isNegative = rounded < 0;
    final digits = rounded.abs().toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]},',
        );
    final symbol = isArabic ? 'ل.س' : 'SYP';
    return '${isNegative ? '-' : ''}$digits $symbol';
  }

  static double? parseFlexibleDouble(String raw) {
    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    const persianDigits = '۰۱۲۳۴۵۶۷۸۹';
    var cleaned = raw.trim();
    for (int i = 0; i < 10; i++) {
      cleaned = cleaned.replaceAll(arabicDigits[i], '$i');
      cleaned = cleaned.replaceAll(persianDigits[i], '$i');
    }
    cleaned = cleaned.replaceAll(',', '').replaceAll('،', '').replaceAll(' ', '');
    return double.tryParse(cleaned);
  }
}