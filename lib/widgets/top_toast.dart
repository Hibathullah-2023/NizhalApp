import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

enum TopToastType { success, error, warning, info }

/// Top-floating alert banner for NIZHAL — The Shadow.
/// Displays on TOP of the screen with a crisp white card background,
/// soft shadow, non-harsh colored text, and rounded corners. Never overlaps buttons or inputs.
class TopToast {
  TopToast._();

  static void showSuccess(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _show(
      context: context,
      message: message,
      type: TopToastType.success,
      duration: duration,
    );
  }

  static void showError(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _show(
      context: context,
      message: message,
      type: TopToastType.error,
      duration: duration,
    );
  }

  static void showWarning(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _show(
      context: context,
      message: message,
      type: TopToastType.warning,
      duration: duration,
    );
  }

  static void showInfo(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _show(
      context: context,
      message: message,
      type: TopToastType.info,
      duration: duration,
    );
  }

  static void _show({
    required BuildContext context,
    required String message,
    required TopToastType type,
    required Duration duration,
  }) {
    final overlay = Overlay.of(context);
    late OverlayEntry entry;

    entry = OverlayEntry(
      builder: (context) => _TopToastWidget(
        message: message,
        type: type,
        onDismissed: () {
          entry.remove();
        },
        duration: duration,
      ),
    );

    overlay.insert(entry);
  }
}

class _TopToastWidget extends StatefulWidget {
  final String message;
  final TopToastType type;
  final VoidCallback onDismissed;
  final Duration duration;

  const _TopToastWidget({
    required this.message,
    required this.type,
    required this.onDismissed,
    required this.duration,
  });

  @override
  State<_TopToastWidget> createState() => _TopToastWidgetState();
}

class _TopToastWidgetState extends State<_TopToastWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );

    _fadeAnim = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, -0.5),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));

    _controller.forward();

    _timer = Timer(widget.duration, () async {
      if (mounted) {
        await _controller.reverse();
        widget.onDismissed();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;

    final Color textColor;
    final IconData iconData;
    final Color borderColor;
    final Color iconBgColor;

    switch (widget.type) {
      case TopToastType.success:
        textColor = const Color(0xFF16A34A);
        iconData = Icons.check_circle_outline_rounded;
        borderColor = const Color(0xFFDCFCE7);
        iconBgColor = const Color(0xFFF0FDF4);
        break;
      case TopToastType.error:
        textColor = const Color(0xFFDC2626);
        iconData = Icons.error_outline_rounded;
        borderColor = const Color(0xFFFEE2E2);
        iconBgColor = const Color(0xFFFFEBEE);
        break;
      case TopToastType.warning:
        textColor = const Color(0xFFD97706);
        iconData = Icons.warning_amber_rounded;
        borderColor = const Color(0xFFFEF3C7);
        iconBgColor = const Color(0xFFFFFBEB);
        break;
      case TopToastType.info:
        textColor = const Color(0xFF2563EB);
        iconData = Icons.info_outline_rounded;
        borderColor = const Color(0xFFDBEAFE);
        iconBgColor = const Color(0xFFEFF6FF);
        break;
    }

    return Positioned(
      top: topPadding + 12,
      left: 16,
      right: 16,
      child: Material(
        color: Colors.transparent,
        child: SlideTransition(
          position: _slideAnim,
          child: FadeTransition(
            opacity: _fadeAnim,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderColor, width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 20,
                    spreadRadius: 2,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: iconBgColor,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(iconData, color: textColor, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.message,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: textColor,
                        height: 1.4,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.close,
                      size: 18,
                      color: textColor.withValues(alpha: 0.6),
                    ),
                    onPressed: () async {
                      await _controller.reverse();
                      widget.onDismissed();
                    },
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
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
