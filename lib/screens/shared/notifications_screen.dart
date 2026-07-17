import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_constants.dart';
import '../../services/auth_service.dart';

/// Notifications screen displaying case status updates and broadcast messages.
/// Admins and Authorities can send broadcast notifications to all users.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  bool _isSending = false;
  String? _userRole;
  String? _userUid;

  @override
  void initState() {
    super.initState();
    _loadUserRole();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _loadUserRole() async {
    final authService = context.read<AuthService>();
    final profile = await authService.getCurrentUserProfile();
    if (mounted) {
      setState(() {
        _userRole = profile?.role;
        _userUid = authService.currentUser?.uid;
      });
      _markAllAsRead();
    }
  }

  Future<void> _markAllAsRead() async {
    if (_userUid == null) return;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('notifications')
          .where('target', isEqualTo: _userUid)
          .where('isRead', isEqualTo: false)
          .get();

      if (snap.docs.isEmpty) return;

      final batch = FirebaseFirestore.instance.batch();
      for (final doc in snap.docs) {
        batch.update(doc.reference, {'isRead': true});
      }
      await batch.commit();
    } catch (e) {
      debugPrint('Error marking notifications as read: $e');
    }
  }

  Future<void> _sendBroadcastNotification() async {
    final title = _titleController.text.trim();
    final body = _bodyController.text.trim();

    if (title.isEmpty || body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please enter both title and message.',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() => _isSending = true);

    try {
      final docRef = FirebaseFirestore.instance
          .collection('notifications')
          .doc();
      await docRef.set({
        'id': docRef.id,
        'title': title,
        'body': body,
        'timestamp': FieldValue.serverTimestamp(),
        'target': 'all',
        'senderId': _userUid ?? 'unknown',
        'senderRole': _userRole ?? 'authority',
        'type': 'broadcast',
        'isRead': false,
      });

      _titleController.clear();
      _bodyController.clear();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Broadcast notification sent successfully!',
              style: TextStyle(color: Colors.white),
            ),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context); // Close dialog
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Failed to send: $e',
              style: const TextStyle(color: Colors.white),
            ),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _showBroadcastDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: AppColors.surfaceContainerHigh,
              title: const Text('Send Broadcast Notification'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: _titleController,
                      style: const TextStyle(color: AppColors.onSurface),
                      decoration: const InputDecoration(
                        labelText: 'Notification Title',
                        hintText: 'e.g., Security Update',
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _bodyController,
                      style: const TextStyle(color: AppColors.onSurface),
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Message Body',
                        hintText: 'Type your announcement here...',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: _isSending
                      ? null
                      : () async {
                          setDialogState(() => _isSending = true);
                          await _sendBroadcastNotification();
                          setDialogState(() => _isSending = false);
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondary,
                  ),
                  child: _isSending
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Send to All'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'submitted':
        return AppColors.statusSubmitted;
      case 'under_review':
        return AppColors.statusUnderReview;
      case 'assigned':
        return AppColors.statusAssigned;
      case 'in_progress':
        return AppColors.statusInProgress;
      case 'resolved':
        return AppColors.statusResolved;
      case 'closed':
        return AppColors.statusClosed;
      case 'fake':
        return AppColors.statusFake;
      default:
        return AppColors.secondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final canBroadcast =
        _userRole == AppConstants.roleAdmin ||
        _userRole == AppConstants.roleAuthority;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Notification Center'),
        actions: [
          if (canBroadcast)
            IconButton(
              icon: const Icon(Icons.campaign, size: 28),
              tooltip: 'Send Broadcast',
              onPressed: _showBroadcastDialog,
            ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('notifications')
            .orderBy('timestamp', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Text(
                'Error: ${snapshot.error}',
                style: const TextStyle(color: AppColors.error),
              ),
            );
          }

          final allDocs = snapshot.data?.docs ?? [];
          final myNotifications = allDocs.where((doc) {
            final data = doc.data() as Map<String, dynamic>;
            final target = data['target'] as String?;
            if (target == 'all') return true;
            if (target == _userUid) return true;
            // Admins & authorities see all notifications
            if (_userRole == AppConstants.roleAdmin ||
                _userRole == AppConstants.roleAuthority) {
              return true;
            }
            return false;
          }).toList();

          if (myNotifications.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.notifications_none_outlined,
                    size: 64,
                    color: AppColors.onSurfaceVariant.withValues(alpha: 0.4),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No notifications yet',
                    style: TextStyle(
                      fontSize: 16,
                      color: AppColors.onSurfaceVariant.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: myNotifications.length,
            itemBuilder: (context, index) {
              final doc = myNotifications[index];
              final data = doc.data() as Map<String, dynamic>;
              final title = data['title'] ?? 'Notification';
              final body = data['body'] ?? '';
              final timestamp = (data['timestamp'] as Timestamp?)?.toDate();
              final type = data['type'] ?? 'broadcast';
              final status = data['status'] as String?;
              final reportId = data['reportId'] as String?;
              final isRead = data['isRead'] ?? false;

              final isBroadcast = type == 'broadcast';

              return Card(
                color: isRead
                    ? AppColors.surfaceContainer
                    : AppColors.surfaceContainerHigh,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: isRead
                      ? BorderSide.none
                      : const BorderSide(
                          color: AppColors.secondary,
                          width: 1.5,
                        ),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: CircleAvatar(
                    backgroundColor: isBroadcast
                        ? AppColors.secondary.withValues(alpha: 0.15)
                        : (status != null
                              ? _statusColor(status).withValues(alpha: 0.15)
                              : AppColors.primary.withValues(alpha: 0.15)),
                    child: Icon(
                      isBroadcast ? Icons.campaign : Icons.receipt_long,
                      color: isBroadcast
                          ? AppColors.secondary
                          : (status != null
                                ? _statusColor(status)
                                : AppColors.primary),
                    ),
                  ),
                  title: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: isRead
                                ? FontWeight.w600
                                : FontWeight.bold,
                            color: AppColors.onSurface,
                          ),
                        ),
                      ),
                      if (timestamp != null)
                        Text(
                          '${timestamp.day}/${timestamp.month} ${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.onSurfaceVariant.withValues(
                              alpha: 0.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 8),
                      Text(
                        body,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                      if (reportId != null) ...[
                        const SizedBox(height: 12),
                        InkWell(
                          onTap: () {
                            if (_userRole == AppConstants.roleAdmin) {
                              context.push('/admin/report/$reportId');
                            } else if (_userRole ==
                                AppConstants.roleAuthority) {
                              context.push('/authority/case/$reportId');
                            } else {
                              context.push('/track/$reportId');
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.divider),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.track_changes,
                                  size: 14,
                                  color: AppColors.secondary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Track report $reportId',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.secondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
