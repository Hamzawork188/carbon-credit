import 'package:intl/intl.dart';

class AppFormatters {
  AppFormatters._();

  static final NumberFormat _kgFormat = NumberFormat('#,##0.0');
  static final NumberFormat _tonnesFormat = NumberFormat('#,##0.000');
  static final NumberFormat _cmFormat = NumberFormat('#,##0.0');
  static final DateFormat _dateFormat = DateFormat('yyyy-MM-dd');
  static final DateFormat _dateTimeFormat = DateFormat('yyyy-MM-dd HH:mm');

  static String kg(double value) => '${_kgFormat.format(value)} kg';
  static String tonnes(double value) => '${_tonnesFormat.format(value)} t';
  static String cm(double value) => '${_cmFormat.format(value)} cm';
  static String metres(double value) => '${_cmFormat.format(value)} m';
  static String date(DateTime dt) => _dateFormat.format(dt.toLocal());
  static String dateTime(DateTime dt) => _dateTimeFormat.format(dt.toLocal());

  static String co2eRangeKg(double minKg, double maxKg) =>
      '${_kgFormat.format(minKg)} – ${_kgFormat.format(maxKg)} kg CO₂e';

  static String co2eRangeTonnes(double minT, double maxT) =>
      '${_tonnesFormat.format(minT)} – ${_tonnesFormat.format(maxT)} tCO₂e';
}
