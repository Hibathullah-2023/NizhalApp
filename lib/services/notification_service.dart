import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../constants/app_constants.dart';
import '../constants/app_colors.dart';
import '../router/app_router.dart';

/// Service to handle Firebase Cloud Messaging (FCM) push notifications and
/// real-time in-app notification popups.
class NotificationService {
  final FirebaseMessaging _fcm = FirebaseMessaging.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static StreamSubscription? _notifSubscription;
  static DateTime? _appStartupTime;

  /// Start a global real-time notification listener for showing foreground popups.
  static void startGlobalListener(
    BuildContext context,
    String userUid,
    String role,
  ) {
    _appStartupTime ??= DateTime.now();
    _notifSubscription?.cancel();

    Query query = FirebaseFirestore.instance.collection('notifications');

    if (role == 'admin' || role == 'authority') {
      query = query.where(
        'timestamp',
        isGreaterThan: Timestamp.fromDate(_appStartupTime!),
      );
    } else {
      query = query
          .where('target', isEqualTo: userUid)
          .where(
            'timestamp',
            isGreaterThan: Timestamp.fromDate(_appStartupTime!),
          );
    }

    _notifSubscription = query.snapshots().listen((snapshot) {
      for (final change in snapshot.docChanges) {
        if (change.type == DocumentChangeType.added) {
          final data = change.doc.data() as Map<String, dynamic>?;
          if (data == null) continue;
          final timestamp = data['timestamp'] as Timestamp?;
          if (timestamp == null) {
            continue; // Skip local draft writes before sync
          }

          final target = data['target'];
          final isTargetMatch =
              target == 'all' ||
              target == userUid ||
              (role == 'admin' && target == 'admin') ||
              (role == 'authority' && target == 'authority');

          if (isTargetMatch) {
            final senderId = data['senderId'];
            if (senderId == userUid) continue; // Don't notify the sender

            final title = data['title'] ?? 'New Alert';
            final body = data['body'] ?? '';
            if (context.mounted) {
              _showPopup(
                context,
                title,
                body,
                reportId: data['reportId'],
                role: role,
              );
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

  static void _navigateToReport(String reportId, String role) {
    final context = AppRouter.rootNavigatorKey.currentState?.context;
    if (context == null) return;

    if (role == AppConstants.roleAdmin) {
      context.go('/admin/report/$reportId');
    } else if (role == AppConstants.roleAuthority) {
      context.go('/authority/case/$reportId');
    } else {
      context.go('/track/$reportId');
    }
  }

  static void _showPopup(
    BuildContext context,
    String title,
    String body, {
    String? reportId,
    required String role,
  }) {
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
              if (reportId != null) {
                _navigateToReport(reportId, role);
              } else {
                context.push('/notifications');
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.secondary,
              foregroundColor: AppColors.onSecondary,
            ),
            child: Text(reportId != null ? 'View Details' : 'View Center'),
          ),
        ],
      ),
    );
  }

  static StreamSubscription<RemoteMessage>? _onMessageOpenedAppSubscription;

  /// Initialize FCM, request permissions, and set up message handlers.
  Future<void> initialize(String userUid, String role) async {
    try {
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

        try {
          await _fcm.setForegroundNotificationPresentationOptions(
            alert: true,
            badge: true,
            sound: true,
          );
        } catch (_) {}

        // 2. Save/Update FCM token
        try {
          await _saveTokenToDatabase(userUid);
        } catch (e) {
          debugPrint('Error saving FCM token: $e');
        }

        // 3. Subscribe to role-specific topics
        try {
          await _subscribeToRoleTopics(role);
        } catch (e) {
          debugPrint('Error subscribing to FCM topics: $e');
        }

        // 4. Handle token refresh
        _fcm.onTokenRefresh.listen((token) async {
          try {
            await _saveTokenToDatabase(userUid);
          } catch (e) {
            debugPrint('Error saving refreshed token: $e');
          }
        });

        // 5. Handle foreground messages
        FirebaseMessaging.onMessage.listen((RemoteMessage message) {
          if (kDebugMode) {
            print(
              'Received foreground message: ${message.notification?.title}',
            );
          }
        });

        // 6. Handle notification click when app is in background but opened
        await _onMessageOpenedAppSubscription?.cancel();
        _onMessageOpenedAppSubscription = FirebaseMessaging.onMessageOpenedApp
            .listen((RemoteMessage message) {
              if (kDebugMode) {
                print('Notification clicked: ${message.data}');
              }
              final reportId = message.data['reportId'] as String?;
              if (reportId != null) {
                _navigateToReport(reportId, role);
              }
            });

        // 7. Handle initial message when app is launched from terminated state
        _fcm.getInitialMessage().then((RemoteMessage? message) {
          if (message != null) {
            final reportId = message.data['reportId'] as String?;
            if (reportId != null) {
              Future.delayed(const Duration(milliseconds: 1000), () {
                _navigateToReport(reportId, role);
              });
            }
          }
        });
      }
    } catch (e) {
      debugPrint('Error initializing Firebase Messaging: $e');
    }
  }

  /// Save FCM token to Firestore `/users/{uid}/fcmTokens`
  Future<void> _saveTokenToDatabase(String userUid) async {
    try {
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
    } catch (e) {
      debugPrint('Error fetching/saving FCM token: $e');
    }
  }

  /// Subscribe user to topics based on role.
  Future<void> _subscribeToRoleTopics(String role) async {
    if (kIsWeb) {
      debugPrint('FCM topic subscriptions are not supported on the web.');
      return;
    }
    try {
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
    } catch (e) {
      debugPrint('Error subscribing to topics: $e');
    }
  }

  /// Unsubscribe and clean token on logout
  Future<void> cleanUp(String userUid) async {
    try {
      String? token = await _fcm.getToken();
      if (token != null) {
        await _firestore
            .collection(AppConstants.usersCollection)
            .doc(userUid)
            .collection(AppConstants.fcmTokensSubcollection)
            .doc(token)
            .delete();
      }
    } catch (e) {
      debugPrint('Error clearing token on logout: $e');
    }
    if (kIsWeb) {
      debugPrint('FCM topic unsubscriptions are not supported on the web.');
      return;
    }
    try {
      await _fcm.unsubscribeFromTopic('admins');
      await _fcm.unsubscribeFromTopic('authorities');
      await _fcm.unsubscribeFromTopic('all_users');
    } catch (e) {
      debugPrint('Error unsubscribing on logout: $e');
    }
  }
}
