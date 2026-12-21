import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Optional PIN that hides the app after it has been in the background. Stored only on this phone (hashed).
class AppLock {
  static const _key = 'app_pin_hash';
  static String _hash(String pin) => sha256.convert(utf8.encode('period-care:$pin')).toString();

  static Future<bool> hasPin() async => (await SharedPreferences.getInstance()).getString(_key) != null;
  static Future<void> setPin(String pin) async => (await SharedPreferences.getInstance()).setString(_key, _hash(pin));
  static Future<void> clear() async => (await SharedPreferences.getInstance()).remove(_key);
  static Future<bool> check(String pin) async => (await SharedPreferences.getInstance()).getString(_key) == _hash(pin);
}
