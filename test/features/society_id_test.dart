import 'package:carbon_credit/features/providers/app_providers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('isUuidValue accepts cloud ids and rejects seed ids', () {
    expect(isUuidValue('11111111-0000-4000-8000-000000000002'), isTrue);
    expect(isUuidValue(' 11111111-0000-4000-8000-000000000002 '), isTrue);
    expect(isUuidValue('seed-soc-islamabad'), isFalse);
    expect(isUuidValue(''), isFalse);
    expect(isUuidValue('11111111-0000-4000-8000'), isFalse);
  });
}
