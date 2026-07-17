import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../constants/app_constants.dart';
import '../constants/app_colors.dart';

/// Service to handle Firebase Cloud Messaging (FCM) push notifications and
/// real-time in-app notification popups.
class NotificationService {
  final FirebaseMessaging _fcm = FirebaseMessaging.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static StreamSubscription? _notifSubscription;
  static DateTime? _appStartupTime;

  /// Start a global real-time notification listener for showing foreground popups.
  static void startGlobalListener(BuildContext context, String userUid) {
    _appStartupTime ??= DateTime.now();
    _notifSubscription?.cancel();
    _notifSubscription = FirebaseFirestore.instance
        .collection('notifications')
        .where('timestamp', isGreaterThan: Timestamp.fromDate(_appStartupTime!))
        .snapshots()
        .listen((snapshot) {
          for (final change in snapshot.docChanges) {
            if (change.type == DocumentChangeType.added) {
              final data = change.doc.data();
              if (data == null) continue;
              final timestamp = data['timestamp'] as Timestamp?;
              if (timestamp == null) {
                continue; // Skip local draft writes before sync
              }

              final target = data['target'];
              // Skip if target is someone else, or if the notification is sent by the current user
              if (target == 'all' || target == userUid) {
                final senderId = data['senderId'];
                if (senderId == userUid) continue; // Don't notify the sender

                final title = data['title'] ?? 'New Alert';
                final body = data['body'] ?? '';
                if (context.mounted) {
                  _showPopup(context, title, body);
                }
              }
            }
          }
        });
  }

  /// Stop the global notification listener.
  static void stopGlobalListener() {
    _notifSubscription?.cancel();
    _notifSubscription = null;
  }

  static void _showPopup(BuildContext context, String title, String body) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerHigh,
        title: Row(
          children: [
            const Icon(Icons.notifications_active, color: AppColors.secondary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: AppColors.onSurface,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          body,
          style: const TextStyle(
            color: AppColors.onSurfaceVariant,
            fontSize: 14,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Dismiss'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.push('/notifications');
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.secondary,
              foregroundColor: AppColors.onSecondary,
            ),
            child: const Text('View Center'),
          ),
        ],
      ),
    );
  }

  /// Initialize FCM, request permissions, and set up message handlers.
  Future<void> initialize(String userUid, String role) async {
    // 1. Request notification permissions
    NotificationSettings settings = await _fcm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    if (settings.authorizationStatus == AuthorizationStatus.authorized) {
      if (kDebugMode) {
        print('User granted notification permissions');
      }

      // 2. Save/Update FCM token
      await _saveTokenToDatabase(userUid);

      // 3. Subscribe to role-specific topics
      await _subscribeToRoleTopics(role);

      // 4. Handle token refresh
      _fcm.onTokenRefresh.listen((token) async {
        await _saveTokenToDatabase(userUid);
      });

      // 5. Handle foreground messages
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        if (kDebugMode) {
          print('Received foreground message: ${message.notification?.title}');
        }
      });

      // 6. Handle notification click when app is in background but opened
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        if (kDebugMode) {
          print('Notification clicked: ${message.data}');
        }
      });
    }
  }

  /// Save FCM token to Firestore `/users/{uid}/fcmTokens`
  Future<void> _saveTokenToDatabase(String userUid) async {
    String? token = await _fcm.getToken();
    if (token == null) return;

    await _firestore
        .collection(AppConstants.usersCollection)
        .doc(userUid)
        .collection(AppConstants.fcmTokensSubcollection)
        .doc(token)
        .set({
          'token': token,
          'lastUpdated': FieldValue.serverTimestamp(),
          'platform': defaultTargetPlatform.toString(),
        });
  }

  /// Subscribe user to topics based on role.
  Future<void> _subscribeToRoleTopics(String role) async {
    try {
      await _fcm.unsubscribeFromTopic('admins');
      await _fcm.unsubscribeFromTopic('authorities');
    } catch (_) {}

    await _fcm.subscribeToTopic('all_users');

    if (role == AppConstants.roleAdmin) {
      await _fcm.subscribeToTopic('admins');
    } else if (role == AppConstants.roleAuthority) {
      await _fcm.subscribeToTopic('authorities');
    }
  }

  /// Unsubscribe and clean token on logout
  Future<void> cleanUp(String userUid) async {
    String? token = await _fcm.getToken();
    if (token != null) {
      await _firestore
          .collection(AppConstants.usersCollection)
          .doc(userUid)
          .collection(AppConstants.fcmTokensSubcollection)
          .doc(token)
          .delete();
    }
    await _fcm.unsubscribeFromTopic('admins');
    await _fcm.unsubscribeFromTopic('authorities');
    await _fcm.unsubscribeFromTopic('all_users');
  }
}
