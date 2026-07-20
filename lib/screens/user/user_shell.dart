import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'dart:async';
import '../../constants/app_colors.dart';
import '../../constants/app_constants.dart';
import '../../services/auth_service.dart';
import '../../services/notification_service.dart';
import '../../services/accessibility_service.dart';
import '../../services/device_ban_service.dart';
import '../../models/user_model.dart';

/// Bottom navigation shell for end user screens.
class UserShell extends StatefulWidget {
  final Widget child;

  const UserShell({super.key, required this.child});

  @override
  State<UserShell> createState() => _UserShellState();
}

class _UserShellState extends State<UserShell> {
  DateTime? _lastBackPress;
  StreamSubscription<UserModel?>? _profileSubscription;

  int _currentIndex(BuildContext context) {
    final location = GoRouterState.of(context).matchedLocation;
    if (location.startsWith('/home')) return 0;
    if (location.startsWith('/track')) return 1;
    if (location.startsWith('/report')) return 2;
    if (location.startsWith('/rehab')) return 3;
    if (location.startsWith('/profile')) return 4;
    return 0;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authService = context.read<AuthService>();
      final uid = authService.currentUser?.uid;
      if (uid != null) {
        NotificationService.startGlobalListener(context, uid, 'user');
      }
      _checkAccessibilityPopup();

      _profileSubscription = authService.userProfileStream().listen((
        profile,
      ) async {
        if (profile != null) {
          if (profile.isSuspended ||
              profile.status == AppConstants.userBlocked ||
              profile.fakeReportCount >= AppConstants.fakeReportThreshold) {
            await DeviceBanService.banDevice();
            await authService.logout();
            if (mounted) {
              context.go('/banned');
            }
          }
        }
      });
    });
  }

  void _checkAccessibilityPopup() {
    final accessibility = context.read<AccessibilityService>();
    if (!accessibility.hasShownPopup) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceContainerHigh,
          title: const Row(
            children: [
              Icon(Icons.accessibility_new, color: AppColors.secondary),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Accessibility Option',
                  style: TextStyle(
                    color: AppColors.onSurface,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
          content: const Text(
            'You can adjust the text size of the app to your liking at any time from the Profile & Settings page.',
            style: TextStyle(color: AppColors.onSurfaceVariant, fontSize: 14),
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                accessibility.markPopupAsShown();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.secondary,
                foregroundColor: AppColors.onSecondary,
              ),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
    }
  }

  @override
  void dispose() {
    _profileSubscription?.cancel();
    NotificationService.stopGlobalListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final index = _currentIndex(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;

        // 1. If GoRouter has nested sub-pages, pop them first!
        if (context.canPop()) {
          context.pop();
          return;
        }

        // 2. If we are on a tab other than Home, navigate back to Home!
        final location = GoRouterState.of(context).matchedLocation;
        if (location != '/home') {
          context.go('/home');
          return;
        }

        // 3. We are on the Home tab. Double press exits.
        final now = DateTime.now();
        if (_lastBackPress != null &&
            now.difference(_lastBackPress!) < const Duration(seconds: 2)) {
          SystemNavigator.pop();
        } else {
          _lastBackPress = now;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Press back again to exit.'),
              duration: Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      },
      child: Scaffold(
        body: widget.child,
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: AppColors.surfaceContainerLowest,
            border: Border(top: BorderSide(color: AppColors.divider, width: 1)),
          ),
          child: SafeArea(
            child: SizedBox(
              height: 64,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _NavItem(
                    icon: Icons.dashboard_outlined,
                    activeIcon: Icons.dashboard,
                    label: 'Home',
                    isActive: index == 0,
                    onTap: () => context.go('/home'),
                  ),
                  _NavItem(
                    icon: Icons.receipt_long_outlined,
                    activeIcon: Icons.receipt_long,
                    label: 'Track',
                    isActive: index == 1,
                    onTap: () => context.go('/track'),
                  ),

                  // ─── Large Center Report Button ───
                  GestureDetector(
                    onTap: () => context.go('/report'),
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [AppColors.secondary, Color(0xFFFF6B35)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.secondary.withValues(alpha: 0.45),
                            blurRadius: 16,
                            spreadRadius: 2,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Icon(
                        index == 2 ? Icons.edit_note : Icons.add,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                  ),

                  _NavItem(
                    icon: Icons.psychology_outlined,
                    activeIcon: Icons.psychology,
                    label: 'Rehab',
                    isActive: index == 3,
                    onTap: () => context.go('/rehab/chat'),
                  ),
                  _NavItem(
                    icon: Icons.person_outline,
                    activeIcon: Icons.person,
                    label: 'Profile',
                    isActive: index == 4,
                    onTap: () => context.go('/profile'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = isActive
        ? AppColors.secondary
        : AppColors.onSurfaceVariant.withValues(alpha: 0.6);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: isActive
            ? BoxDecoration(
                color: AppColors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(20),
              )
            : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(isActive ? activeIcon : icon, color: color, size: 24),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
