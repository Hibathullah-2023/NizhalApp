import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_fonts/google_fonts.dart';

import 'constants/app_theme.dart';
import 'constants/app_colors.dart';
import 'services/auth_service.dart';
import 'services/report_service.dart';
import 'services/accessibility_service.dart';
import 'services/gemini_chat_service.dart';
import 'services/init_service.dart';
import 'router/app_router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  // Set system UI overlay style immediately
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF040E1F),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // Initialize Firebase and other services before running the app
  try {
    await initApp();
  } catch (e) {
    debugPrint('Firebase initialization failed at startup: $e');
  }

  // Always run the app UI immediately
  runApp(const NizhalApp());
}

class NizhalApp extends StatelessWidget {
  const NizhalApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Determine Auth Mode (Mock or Firebase) based on initialization success and dotenv setting
    final isMock =
        !isFirebaseInitialized || (dotenv.env['AUTH_MODE'] == 'mock');
    final AuthService authService = isMock
        ? MockAuthService()
        : FirebaseAuthService();

    return MultiProvider(
      providers: [
        Provider<AuthService>(create: (_) => authService),
        Provider<ReportService>(create: (_) => ReportService()),
        ChangeNotifierProvider<AccessibilityService>(
          create: (_) => AccessibilityService(),
        ),
        Provider<GeminiChatService>(create: (_) => GeminiChatService()),
      ],
      child: Builder(
        builder: (context) {
          final auth = context.read<AuthService>();
          final router = AppRouter.router(auth);

          return MaterialApp.router(
            title: 'Nizhal',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            routerConfig: router,
            builder: (context, child) {
              final accessibility = context.watch<AccessibilityService>();
              return Container(
                color: const Color(
                  0xFFE2E8F0,
                ), // Soft light gray outer background for contrast on desktop/web
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(accessibility.textScale),
                  ),
                  child: Center(
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 520),
                      color: AppColors.background,
                      child: child!,
                    ),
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
