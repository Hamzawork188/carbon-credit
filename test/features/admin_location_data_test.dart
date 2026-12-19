import 'package:carbon_credit/features/auth/admin_location_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses the API country hierarchy and parent ids', () {
    final catalog = CountryAdministrativeData.fromJson({
      'meta': {
        'country': 'pk',
        'levels': [
          {'key': 'province', 'name_en': 'Province'},
          {'key': 'district', 'name_en': 'District'},
          {'key': 'tehsil', 'name_en': 'Tehsil'},
        ],
      },
      'data': {
        'province': [
          {'id': 'PK6', 'name_en': 'Punjab'},
        ],
        'district': [
          {
            'id': 'PK601',
            'name_en': 'Lahore',
            'parent_id': 'PK6',
            'parent_name_en': 'Punjab',
          },
          {
            'id': 'PK602',
            'name_en': 'Rawalpindi',
            'parent_id': 'PK6',
            'parent_name_en': 'Punjab',
          },
        ],
        'tehsil': [
          {
            'id': 'PK60101',
            'name_en': 'Lahore City',
            'parent_id': 'PK601',
            'parent_name_en': 'Lahore',
          },
        ],
      },
    });

    expect(catalog.countryCode, 'pk');
    expect(catalog.regions.single.name, 'Punjab');
    expect(catalog.districts.map((place) => place.name), [
      'Lahore',
      'Rawalpindi',
    ]);
    expect(catalog.districts.every((place) => place.parentId == 'PK6'), isTrue);
    expect(catalog.levels.last.label, 'Tehsil');
  });
}
