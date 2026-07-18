import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Service to handle persistent device banning using SharedPreferences and FlutterSecureStorage.
class DeviceBanService {
  DeviceBanService._();

  static const String _banKey = 'device_banned_nizhal';
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  /// Persistently ban the current device
  static Future<void> banDevice() async {
    try {
      await _secureStorage.write(key: _banKey, value: 'true');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_banKey, true);
      debugPrint('Device has been successfully banned.');
    } catch (e) {
      debugPrint('Error writing device ban: $e');
    }
  }

  /// Check if this device is banned
  static Future<bool> isDeviceBanned() async {
    try {
      final secureVal = await _secureStorage.read(key: _banKey);
      if (secureVal == 'true') {
        return true;
      }
      final prefs = await SharedPreferences.getInstance();
      final prefsVal = prefs.getBool(_banKey);
      if (prefsVal == true) {
        return true;
      }
    } catch (e) {
      debugPrint('Error reading device ban: $e');
    }
    return false;
  }
}
