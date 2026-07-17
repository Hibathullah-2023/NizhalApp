import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Provides global text scaling controls for accessibility and popup persistence.
class AccessibilityService extends ChangeNotifier {
  double _textScale = 1.0;
  bool _hasShownPopup = false;

  double get textScale => _textScale;
  bool get hasShownPopup => _hasShownPopup;

  AccessibilityService() {
    _loadFromPrefs();
  }

  Future<void> _loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _textScale = prefs.getDouble('accessibility_text_scale') ?? 1.0;
      _hasShownPopup = prefs.getBool('accessibility_popup_shown') ?? false;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> increaseTextSize() async {
    if (_textScale < 1.4) {
      _textScale += 0.1;
      notifyListeners();
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setDouble('accessibility_text_scale', _textScale);
      } catch (_) {}
    }
  }

  Future<void> decreaseTextSize() async {
    if (_textScale > 0.8) {
      _textScale -= 0.1;
      notifyListeners();
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setDouble('accessibility_text_scale', _textScale);
      } catch (_) {}
    }
  }

  Future<void> resetTextScale() async {
    _textScale = 1.0;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('accessibility_text_scale', _textScale);
    } catch (_) {}
  }

  Future<void> markPopupAsShown() async {
    _hasShownPopup = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('accessibility_popup_shown', true);
    } catch (_) {}
  }

  Future<void> resetPopupFlag() async {
    _hasShownPopup = false;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('accessibility_popup_shown');
    } catch (_) {}
  }
}
