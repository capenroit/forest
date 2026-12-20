import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What offline login keeps on the device: the email address and a salted
/// PBKDF2-HMAC-SHA256 hash of the password, never the password itself.
///
/// Nothing is kept on web, where offline login isn't offered.
class OfflineCredentialStore {
  const OfflineCredentialStore._();

  static const String _emailKey = 'cached_login_email';
  static const String _hashKey = 'cached_login_password_hash';

  /// Where older versions of the app kept the password in plain text.
  static const String _legacyPasswordKey = 'cached_login_password';

  static const int _iterations = 100000;
  static const int _saltLength = 16;

  /// Remembers [email] and [password] for a later offline login.
  static Future<void> save(String email, String password) async {
    if (kIsWeb) return clear();

    final random = Random.secure();
    final salt = List<int>.generate(_saltLength, (_) => random.nextInt(256));
    final hash = await compute(_derive, (password, salt, _iterations));

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_legacyPasswordKey);
    await prefs.setString(_emailKey, email);
    await prefs.setString(
      _hashKey,
      '$_iterations:${base64Encode(salt)}:${base64Encode(hash)}',
    );
  }

  /// Whether [email] and [password] match what [save] last stored.
  static Future<bool> verify(String email, String password) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_emailKey) != email) return false;

    final parts = prefs.getString(_hashKey)?.split(':');
    if (parts == null || parts.length != 3) return false;

    final iterations = int.tryParse(parts[0]);
    if (iterations == null) return false;

    final expected = base64Decode(parts[2]);
    final actual = await compute(
      _derive,
      (password, base64Decode(parts[1]), iterations),
    );
    return listEquals(actual, expected);
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_emailKey);
    await prefs.remove(_hashKey);
    await prefs.remove(_legacyPasswordKey);
  }

  /// Removes a plain-text password left by an older version, hashing it
  /// first so that offline login keeps working after the update. Call once at
  /// startup.
  static Future<void> migrateLegacy() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final password = prefs.getString(_legacyPasswordKey);
      if (password == null) return;

      final email = prefs.getString(_emailKey);
      try {
        if (email != null) await save(email, password);
      } finally {
        await prefs.remove(_legacyPasswordKey);
      }
    } catch (_) {
      // Never block startup. The next online login stores a fresh hash.
    }
  }
}

/// One 32-byte block of PBKDF2 (RFC 8018). Top-level so [compute] can run it
/// off the UI thread.
List<int> _derive((String, List<int>, int) input) {
  final (password, salt, iterations) = input;
  final hmac = Hmac(sha256, utf8.encode(password));

  var block = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  final result = Uint8List.fromList(block);
  for (var i = 1; i < iterations; i++) {
    block = hmac.convert(block).bytes;
    for (var j = 0; j < result.length; j++) {
      result[j] ^= block[j];
    }
  }
  return result;
}
