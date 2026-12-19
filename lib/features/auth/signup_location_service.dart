import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

class SignupLocation {
  const SignupLocation({
    required this.country,
    required this.region,
    required this.district,
    required this.city,
    required this.address,
  });

  final String country;
  final String region;
  final String district;
  final String city;
  final String address;
}

class SignupLocationService {
  const SignupLocationService();

  Future<SignupLocation> detect() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw StateError(
        'Turn on location services, or enter the address manually.',
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw StateError(
        'Location permission was not granted. Enter the address manually.',
      );
    }
    final position = await Geolocator.getCurrentPosition();
    final response = await http
        .get(
          Uri.https('nominatim.openstreetmap.org', '/reverse', {
            'format': 'jsonv2',
            'lat': position.latitude.toString(),
            'lon': position.longitude.toString(),
            'addressdetails': '1',
            'zoom': '18',
          }),
          headers: const {'User-Agent': 'CarbonCreditSignup/1.0'},
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw StateError('Could not look up this location. Enter it manually.');
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final a = (json['address'] as Map?)?.cast<String, dynamic>() ?? const {};
    String first(Iterable<String> keys) {
      for (final key in keys) {
        final value = a[key]?.toString().trim() ?? '';
        if (value.isNotEmpty) return value;
      }
      return '';
    }

    final city = first(const [
      'city',
      'town',
      'village',
      'municipality',
      'suburb',
      'hamlet',
    ]);
    final district = first(const ['county', 'district', 'state_district']);
    final region = first(const ['state', 'province', 'region']);
    final streetAddress = [
      first(const ['house_number']),
      first(const ['road', 'pedestrian', 'footway']),
      first(const ['neighbourhood', 'suburb']),
      city,
      district,
      region,
    ].where((part) => part.isNotEmpty).toSet().join(', ');
    return SignupLocation(
      country: first(const ['country']),
      region: region,
      district: district,
      city: city,
      address: streetAddress,
    );
  }
}
