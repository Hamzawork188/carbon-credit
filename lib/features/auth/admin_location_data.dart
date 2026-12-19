import 'dart:convert';

import 'package:http/http.dart' as http;

class AdministrativeCountry {
  const AdministrativeCountry({required this.code, required this.name});

  final String code;
  final String name;
}

class AdministrativePlace {
  const AdministrativePlace({
    required this.id,
    required this.name,
    required this.parentId,
    required this.parentName,
  });

  final String id;
  final String name;
  final String parentId;
  final String parentName;
}

class AdministrativeLevel {
  const AdministrativeLevel({required this.key, required this.label});

  final String key;
  final String label;
}

class CountryAdministrativeData {
  const CountryAdministrativeData({
    required this.countryCode,
    required this.levels,
    required this.placesByLevel,
  });

  final String countryCode;
  final List<AdministrativeLevel> levels;
  final Map<String, List<AdministrativePlace>> placesByLevel;

  List<AdministrativePlace> get regions =>
      levels.isEmpty ? const [] : placesByLevel[levels.first.key] ?? const [];

  List<AdministrativePlace> get districts =>
      levels.length < 2 ? const [] : placesByLevel[levels[1].key] ?? const [];

  factory CountryAdministrativeData.fromJson(Map<String, dynamic> json) {
    final meta = (json['meta'] as Map?)?.cast<String, dynamic>() ?? const {};
    final data = (json['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    final rawLevels = meta['levels'] as List? ?? const [];
    final levels = rawLevels
        .whereType<Map>()
        .map((item) => item.cast<String, dynamic>())
        .map(
          (item) => AdministrativeLevel(
            key: (item['key'] ?? '').toString(),
            label: (item['name_en'] ?? item['name_local'] ?? '').toString(),
          ),
        )
        .where((level) => level.key.isNotEmpty)
        .toList(growable: false);

    final placesByLevel = <String, List<AdministrativePlace>>{};
    for (final level in levels) {
      final rows = data[level.key] as List? ?? const [];
      placesByLevel[level.key] = rows
          .whereType<Map>()
          .map((row) => row.cast<String, dynamic>())
          .map(
            (row) => AdministrativePlace(
              id: (row['id'] ?? '').toString(),
              name: (row['name_en'] ?? row['name'] ?? '').toString(),
              parentId: (row['parent_id'] ?? '').toString(),
              parentName: (row['parent_name_en'] ?? '').toString(),
            ),
          )
          .where((place) => place.name.trim().isNotEmpty)
          .toList(growable: false);
    }

    return CountryAdministrativeData(
      countryCode: (meta['country'] ?? '').toString(),
      levels: levels,
      placesByLevel: placesByLevel,
    );
  }
}

class AdminLocationDataService {
  AdminLocationDataService._();

  static final AdminLocationDataService instance = AdminLocationDataService._();
  static const _host = 'api.openadmindata.org';
  static const _timeout = Duration(seconds: 20);

  Future<List<AdministrativeCountry>>? _countriesFuture;
  final Map<String, Future<Map<String, dynamic>>> _countryData = {};
  final Map<String, Future<CountryAdministrativeData?>> _catalogs = {};

  Future<List<AdministrativeCountry>> _loadCountries() {
    return _countriesFuture ??=
        () async {
          final response = await http
              .get(Uri.https(_host, '/api/v1/countries.json'))
              .timeout(_timeout);
          if (response.statusCode != 200) {
            throw StateError('Country region list is unavailable');
          }
          final payload = jsonDecode(response.body) as Map<String, dynamic>;
          final entries = (payload['countries'] as List? ?? const [])
              .whereType<Map>()
              .map((row) => row.cast<String, dynamic>())
              .map(
                (row) => AdministrativeCountry(
                  code: (row['code'] ?? '').toString().toLowerCase(),
                  name: (row['name_en'] ?? '').toString(),
                ),
              )
              .where(
                (country) => country.code.isNotEmpty && country.name.isNotEmpty,
              )
              .toList(growable: false);
          return entries;
        }().catchError((Object error) {
          _countriesFuture = null;
          throw error;
        });
  }

  Future<CountryAdministrativeData?> loadCountry(String countryName) {
    final nameKey = _normalizeCountry(countryName);
    return _catalogs.putIfAbsent(
      nameKey,
      () => _loadCountry(countryName).catchError((Object _) {
        _catalogs.remove(nameKey);
        return null;
      }),
    );
  }

  Future<CountryAdministrativeData?> _loadCountry(String countryName) async {
    final countries = await _loadCountries();
    final target = _normalizeCountry(countryName);
    AdministrativeCountry? country;
    for (final entry in countries) {
      if (_normalizeCountry(entry.name) == target) {
        country = entry;
        break;
      }
    }
    country ??= _countryAlias(target, countries);
    if (country == null) return null;

    final json = await (_countryData[country.code] ??=
        _loadCountryData(country.code).catchError((Object error) {
          _countryData.remove(country!.code);
          throw error;
        }));
    return CountryAdministrativeData.fromJson(json);
  }

  Future<Map<String, dynamic>> _loadCountryData(String code) async {
    final response = await http
        .get(Uri.https(_host, '/api/v1/countries/$code.json'))
        .timeout(_timeout);
    if (response.statusCode != 200) {
      throw StateError('Country region list is unavailable');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static String _normalizeCountry(String name) => name
      .toLowerCase()
      .replaceAll('à', 'a')
      .replaceAll('á', 'a')
      .replaceAll('â', 'a')
      .replaceAll('ä', 'a')
      .replaceAll('å', 'a')
      .replaceAll('ç', 'c')
      .replaceAll('è', 'e')
      .replaceAll('é', 'e')
      .replaceAll('ê', 'e')
      .replaceAll('ë', 'e')
      .replaceAll('ì', 'i')
      .replaceAll('í', 'i')
      .replaceAll('î', 'i')
      .replaceAll('ï', 'i')
      .replaceAll('ñ', 'n')
      .replaceAll('ò', 'o')
      .replaceAll('ó', 'o')
      .replaceAll('ô', 'o')
      .replaceAll('ö', 'o')
      .replaceAll('ù', 'u')
      .replaceAll('ú', 'u')
      .replaceAll('û', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('&', 'and')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');

  static AdministrativeCountry? _countryAlias(
    String target,
    List<AdministrativeCountry> countries,
  ) {
    const aliases = {
      'cotedivoire': 'ivorycoast',
      'congodrc': 'drcongo',
      'congodemocraticrepublic': 'drcongo',
      'congo': 'republicofthecongo',
    };
    final mapped = aliases[target];
    if (mapped == null) return null;
    for (final country in countries) {
      if (_normalizeCountry(country.name) == mapped) return country;
    }
    return null;
  }
}
