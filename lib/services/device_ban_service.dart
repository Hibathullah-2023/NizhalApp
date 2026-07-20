
import 'package:flutter/foundation.dart';

/// Service to handle device banning interface.
/// Disabled for testing environments to prevent device lockouts.
class DeviceBanService {
  DeviceBanService._();

  /// Mock ban method - only prints a warning
  static Future<void> banDevice() async {
    debugPrint('WARNING: DeviceBanService.banDevice() was invoked but is disabled in this build.');
  }

  /// Mock check method - always returns false to prevent lockout
  static Future<bool> isDeviceBanned() async {
    debugPrint('DeviceBanService.isDeviceBanned() called - returning false.');
    return false;
  }
}
