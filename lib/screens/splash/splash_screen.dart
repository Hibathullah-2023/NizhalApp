import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_constants.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/report_service.dart';
import '../../services/notification_service.dart';

/// Animated splash screen with Nizhal shield logo.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late AnimationController _logoController;
  late AnimationController _textController;
  late AnimationController _pulseController;
  late Animation<double> _logoScale;
  late Animation<double> _logoOpacity;
  late Animation<double> _textOpacity;
  late Animation<Offset> _textSlide;
  late Animation<double> _pulseScale;

  @override
  void initState() {
    super.initState();

    // Logo animation: scale up + fade in
    _logoController = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    );
    _logoScale = Tween<double>(begin: 0.3, end: 1.0).animate(
      CurvedAnimation(parent: _logoController, curve: Curves.elasticOut),
    );
    _logoOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _logoController,
        curve: const Interval(0.0, 0.5, curve: Curves.easeIn),
      ),
    );

    // Text animation: slide up + fade in
    _textController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _textOpacity = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _textController, curve: Curves.easeIn));
    _textSlide = Tween<Offset>(begin: const Offset(0, 0.5), end: Offset.zero)
        .animate(
          CurvedAnimation(parent: _textController, curve: Curves.easeOutCubic),
        );

    // Pulse animation for the shield glow
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    );
    _pulseScale = Tween<double>(begin: 1.0, end: 1.15).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _startAnimations();
  }

  Future<void> _startAnimations() async {
    // Start logo animation
    _logoController.forward();

    // Delay then start text animation
    await Future.delayed(const Duration(milliseconds: 600));
    _textController.forward();

    // Start pulse loop
    await Future.delayed(const Duration(milliseconds: 400));
    _pulseController.repeat(reverse: true);

    // Navigate after splash
    await Future.delayed(const Duration(milliseconds: 2000));
    if (!mounted) return;
    _navigateToNextScreen();
  }

  Future<void> _navigateToNextScreen() async {
    final authService = context.read<AuthService>();

    // Trigger non-blocking background provisioning of default credentials in Firebase Auth
    authService.seedDefaultUsers().catchError((e) {
      debugPrint('Error seeding default users: $e');
    });

    if (!kIsWeb) {
      try {
        await [
          Permission.location,
          Permission.camera,
          Permission.storage,
        ].request();
      } catch (e) {
        debugPrint('Error requesting startup permissions: $e');
      }
    }

    if (!mounted) return;
    final user = authService.currentUser;

    if (user == null) {
      if (mounted) context.go('/login');
      return;
    }

    // Get user profile to determine role
    UserModel? profile;
    try {
      profile = await authService.getCurrentUserProfile();
    } catch (e) {
      debugPrint('Error fetching user profile at startup: $e');
      // Force logout and route to login on failure to prevent freezing on splash
      try {
        await authService.logout();
      } catch (_) {}
      if (mounted) {
        context.go('/login');
      }
      return;
    }
    if (!mounted) return;

    if (profile == null) {
      // Force logout and route to login if profile doc is missing
      try {
        await authService.logout();
      } catch (_) {}
      if (mounted) {
        context.go('/login');
      }
      return;
    }

    // Check if account is suspended/blocked or reached fake report threshold
    if (profile.isSuspended ||
        profile.status == AppConstants.userBlocked ||
        profile.fakeReportCount >= AppConstants.fakeReportThreshold) {
      if (mounted) {
        context.go('/banned');
      }
      return;
    }

    // Initialize FCM notification service in background
    try {
      NotificationService().initialize(profile.uid, profile.role);
    } catch (e) {
      debugPrint('FCM initialization error in splash: $e');
    }

    // Recalculate aggregates in the background if admin/authority to keep stats accurate
    if (profile.role == 'admin' || profile.role == 'authority') {
      context.read<ReportService>().recalculateGlobalAggregates().catchError((
        e,
      ) {
        debugPrint('Error recalculating aggregates on splash: $e');
      });
    }

    // Route based on role
    switch (profile.role) {
      case 'admin':
        context.go('/admin');
      case 'authority':
        context.go('/authority');
      default:
        context.go('/report');
    }
  }

  @override
  void dispose() {
    _logoController.dispose();
    _textController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // ─── Animated Shield Logo ───
            AnimatedBuilder(
              animation: Listenable.merge([_logoController, _pulseController]),
              builder: (context, child) {
                return Opacity(
                  opacity: _logoOpacity.value,
                  child: Transform.scale(
                    scale: _logoScale.value,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Glow pulse
                        ScaleTransition(
                          scale: _pulseScale,
                          child: Container(
                            width: 140,
                            height: 140,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  AppColors.secondary.withValues(alpha: 0.15),
                                  AppColors.secondary.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Logo image
                        ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: Image.asset(
                            'assets/images/logo.jpeg',
                            width: 180,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            const SizedBox(height: 32),

            // ─── Animated Text ───
            SlideTransition(
              position: _textSlide,
              child: FadeTransition(
                opacity: _textOpacity,
                child: Column(
                  children: [
                    ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        colors: [AppColors.secondary, AppColors.tertiary],
                      ).createShader(bounds),
                      child: const Text(
                        'Nizhal',
                        style: TextStyle(
                          fontSize: 40,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Shadow Against Drugs',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.onSurfaceVariant.withValues(
                          alpha: 0.7,
                        ),
                        letterSpacing: 3,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 48),

            // ─── Loading indicator ───
            FadeTransition(
              opacity: _textOpacity,
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.secondary.withValues(alpha: 0.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
