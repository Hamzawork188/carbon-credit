/// Pure location matcher for filtering Groups / Estates (societies) by city,
/// region/province, country, or name when building or managing a Pool.
class PoolLocationFilter {
  const PoolLocationFilter._();

  static const Map<String, Set<String>> _regionCities = {
    'punjab': {
      'lahore',
      'rawalpindi',
      'faisalabad',
      'multan',
      'gujranwala',
      'sialkot',
      'bahawalpur',
      'sargodha',
      'gujrat',
      'jhelum',
      'sheikhupura',
      'rahim yar khan',
      'sahiwal',
      'chakwal',
      'attock',
      'okara',
      'kasur',
      'wah',
      'taxila',
      'dera ghazi khan',
      'jhang',
    },
    'sindh': {
      'karachi',
      'hyderabad',
      'sukkur',
      'larkana',
      'mirpurkhas',
      'nawabshah',
      'thatta',
      'badin',
    },
    'kpk': {
      'peshawar',
      'abbottabad',
      'mardan',
      'swat',
      'mingora',
      'kohat',
      'bannu',
      'mansehra',
      'nowshera',
      'swabi',
      'charsadda',
      'dera ismail khan',
    },
    'khyber pakhtunkhwa': {
      'peshawar',
      'abbottabad',
      'mardan',
      'swat',
      'mingora',
      'kohat',
      'bannu',
      'mansehra',
      'nowshera',
      'swabi',
      'charsadda',
      'dera ismail khan',
    },
    'balochistan': {
      'quetta',
      'gwadar',
      'turbat',
      'khuzdar',
      'sibi',
      'zhob',
      'chaman',
    },
    'islamabad': {'islamabad'},
    'ict': {'islamabad'},
    'gilgit baltistan': {'gilgit', 'skardu', 'hunza', 'ghizer'},
    'gb': {'gilgit', 'skardu', 'hunza', 'ghizer'},
    'azad kashmir': {'muzaffarabad', 'mirpur', 'rawalakot', 'kotli'},
    'ajk': {'muzaffarabad', 'mirpur', 'rawalakot', 'kotli'},
  };

  /// Returns true if a society with [name], [city], [country] matches [query].
  /// Matches direct substrings on city/name/country OR region-to-city mappings
  /// (e.g. "Punjab" matches Lahore, Rawalpindi, Faisalabad, Multan, etc.).
  static bool matches({
    required String name,
    required String city,
    required String country,
    required String query,
  }) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;

    final c = city.trim().toLowerCase();
    final n = name.trim().toLowerCase();
    final co = country.trim().toLowerCase();

    if (c.contains(q) || n.contains(q) || co.contains(q)) {
      return true;
    }

    for (final entry in _regionCities.entries) {
      if (entry.key.contains(q) || q.contains(entry.key)) {
        if (entry.value.any((rc) => c.contains(rc) || rc == c)) {
          return true;
        }
      }
    }

    return false;
  }
}
