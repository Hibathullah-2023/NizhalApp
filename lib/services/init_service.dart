import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import '../firebase_options.dart';

/// Tracks whether Firebase initialized successfully.
bool isFirebaseInitialized = false;

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (_) {}
  debugPrint("Handling a background message: ${message.messageId}");
}

Future<void> initApp() async {
  // 1. Load environment configurations first
  try {
    await dotenv.load(fileName: ".env");
  } catch (e) {
    debugPrint('Dotenv load failed at startup (using offline fallbacks): $e');
  }

  // 2. Initialize Firebase with safety wrapper and 5-second timeout
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      ).timeout(const Duration(seconds: 5));
    }
    isFirebaseInitialized = true;
  } catch (e) {
    debugPrint('Firebase initialization failed or timed out: $e');
    isFirebaseInitialized = false;
  }

  // 3. Register background messaging handler if initialized
  if (isFirebaseInitialized) {
    try {
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    } catch (e) {
      debugPrint('FCM background message registration error: $e');
    }
  }

  // 4. Lock to portrait mode
  try {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  } catch (e) {
    debugPrint('Failed to set preferred orientations: $e');
  }
}
