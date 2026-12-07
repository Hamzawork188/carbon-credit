import 'package:flutter/widgets.dart';

/// Bilingual (English + Urdu) localization helper supporting RTL layout.
class AppLocalizations {
  AppLocalizations(this.locale);

  final Locale locale;

  bool get isUrdu => locale.languageCode == 'ur';

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        AppLocalizations(const Locale('en'));
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static const List<Locale> supportedLocales = [
    Locale('en'),
    Locale('ur'),
  ];

  String t(String key) {
    final map = isUrdu ? _ur : _en;
    return map[key] ?? _en[key] ?? key;
  }

  static const Map<String, String> _en = {
    'appTitle': 'Tree Carbon Capture',
    'home': 'Home',
    'calculator': 'Calculator',
    'dashboard': 'Dashboard',
    'settings': 'Settings',
    'estimatedCreditsLabel':
        'Estimated Carbon Credits (not certified, not tradeable)',
    'stock': 'Carbon Stock',
    'annualCapture': 'Annual Capture (Flux)',
    'modelled': 'Modelled',
    'measured': 'Measured',
    'myHouses': 'My Houses',
    'societyTotal': 'Society Total',
    'addHouse': 'Add House',
    'addTree': 'Add Tree',
    'measureTree': 'Measure Tree',
    'species': 'Species',
    'circumference': 'Circumference at 1.3 m (cm)',
    'dbh': 'DBH (cm)',
    'height': 'Height (m)',
    'agb': 'Above-ground Biomass',
    'bgb': 'Root Biomass',
    'totalBiomass': 'Total Biomass',
    'carbon': 'Carbon Stored',
    'co2e': 'CO₂ Equivalent',
    'save': 'Save',
    'cancel': 'Cancel',
    'offlineMode': 'Offline-first mode',
    'syncNow': 'Sync Now',
    'exportPdf': 'Export PDF Report',
    'exportCsv': 'Export CSV',
    'whyNotCertified': 'Why Estimated & Not Certified?',
    'language': 'Language',
    'english': 'English',
    'urdu': 'Urdu (اردو)',
  };

  static const Map<String, String> _ur = {
    'appTitle': 'درخت کاربن کیپچر',
    'home': 'ہوم',
    'calculator': 'کیلکولیٹر',
    'dashboard': 'ڈیش بورڈ',
    'settings': 'ترتیبات',
    'estimatedCreditsLabel':
        'تخمینی کاربن کریڈٹس (غیر تصدیق شدہ، ناقابلِ تجارت)',
    'stock': 'موجودہ کاربن ذخیرہ',
    'annualCapture': 'سالانہ کاربن جذب (فلکس)',
    'modelled': 'تخمینی ماڈل',
    'measured': 'پیمائش شدہ',
    'myHouses': 'میرے گھر',
    'societyTotal': 'سوسائٹی کا مجموعہ',
    'addHouse': 'گھر شامل کریں',
    'addTree': 'درخت شامل کریں',
    'measureTree': 'درخت کی پیمائش',
    'species': 'درخت کی قسم',
    'circumference': '1.3 میٹر پر تنا کا گھیر (سینٹی میٹر)',
    'dbh': 'ڈی بی ایچ قطر (سینٹی میٹر)',
    'height': 'اونچائی (میٹر)',
    'agb': 'زمینی حصے کا بائیوماس',
    'bgb': 'جڑوں کا بائیوماس',
    'totalBiomass': 'کل بائیوماس',
    'carbon': 'محفوظ کاربن',
    'co2e': 'CO₂ مساوی',
    'save': 'محفوظ کریں',
    'cancel': 'منسوخ کریں',
    'offlineMode': 'آف لائن موڈ فعال',
    'syncNow': 'ابھی سنک کریں',
    'exportPdf': 'پی ڈی ایف رپورٹ',
    'exportCsv': 'سی ایس وی ایکسپورٹ',
    'whyNotCertified': 'تخمینی اور غیر تصدیق شدہ کیوں؟',
    'language': 'زبان',
    'english': 'English',
    'urdu': 'اردو',
  };
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'ur';

  @override
  Future<AppLocalizations> load(Locale locale) async {
    return AppLocalizations(locale);
  }

  @override
  bool shouldReload(covariant LocalizationsDelegate<AppLocalizations> old) =>
      false;
}
