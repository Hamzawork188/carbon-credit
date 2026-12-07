import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

/// Salted SHA-256 password hashing utility for local/demo credential verification.
/// Format: `sha256$<hexSalt>$<hexDigest>`
class PasswordHasher {
  PasswordHasher._();

  static String hash(String password, {String? salt}) {
    final effectiveSalt = salt ?? _generateSalt();
    final digest = sha256.convert(utf8.encode('$effectiveSalt:$password'));
    return 'sha256\$$effectiveSalt\$${digest.toString()}';
  }

  static bool verify(String password, String storedHash) {
    if (storedHash.isEmpty) return false;
    final parts = storedHash.split(r'$');
    if (parts.length != 3 || parts[0] != 'sha256') {
      return false;
    }
    final expected = hash(password, salt: parts[1]);
    return _constantTimeEquals(expected, storedHash);
  }

  static String _generateSalt() {
    final rng = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
