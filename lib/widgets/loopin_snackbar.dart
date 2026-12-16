import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

enum LoopinSnackBarType { info, success, error }

class CustomSnackBar {
  CustomSnackBar._();

  static OverlayEntry? _currentEntry;
  static Timer? _dismissTimer;
  static VoidCallback? _dismissAnimator;

  static void show(
    BuildContext context, {
    required String message,
    bool isError = false,
    Duration duration = const Duration(seconds: 3),
    Widget? action,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _removeImmediate();

    final mediaQuery = MediaQuery.of(context);
    final screenWidth = mediaQuery.size.width;
    final maxWidth = screenWidth >= 600 ? 460.0 : screenWidth - 36;
    final accentColor = isError ? const Color(0xFFEF5350) : AppColors.accent;

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _AnimatedSnackBar(
        message: message,
        isError: isError,
        accentColor: accentColor,
        maxWidth: maxWidth,
        bottomInset: mediaQuery.viewInsets.bottom,
        action: action,
        onReady: (dismissFn) {
          if (identical(_currentEntry, entry)) {
            _dismissAnimator = dismissFn;
          }
        },
        onDismissed: () {
          if (identical(_currentEntry, entry)) {
            _currentEntry = null;
            _dismissAnimator = null;
          }
          if (entry.mounted) entry.remove();
        },
      ),
    );

    _currentEntry = entry;
    overlay.insert(entry);
    _dismissTimer = Timer(duration, () {
      if (_dismissAnimator != null) {
        _dismissAnimator!.call();
      } else {
        _removeImmediate();
      }
    });
  }

  static void hide() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    if (_dismissAnimator != null) {
      _dismissAnimator!.call();
    } else {
      _removeImmediate();
    }
  }

  static void _removeImmediate() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _dismissAnimator = null;
    _currentEntry?.remove();
    _currentEntry = null;
  }
}

class _AnimatedSnackBar extends StatefulWidget {
  final String message;
  final bool isError;
  final Color accentColor;
  final double maxWidth;
  final double bottomInset;
  final Widget? action;
  final ValueChanged<VoidCallback> onReady;
  final VoidCallback onDismissed;

  const _AnimatedSnackBar({
    required this.message,
    required this.isError,
    required this.accentColor,
    required this.maxWidth,
    required this.bottomInset,
    required this.action,
    required this.onReady,
    required this.onDismissed,
  });

  @override
  State<_AnimatedSnackBar> createState() => _AnimatedSnackBarState();
}

class _AnimatedSnackBarState extends State<_AnimatedSnackBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 180),
    );
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeIn,
      reverseCurve: Curves.easeOut,
    );
    _fade = curved;
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.55),
      end: Offset.zero,
    ).animate(curved);
    widget.onReady(_dismiss);
    _controller.forward();
  }

  Future<void> _dismiss() async {
    if (_dismissing || !mounted) return;
    _dismissing = true;
    await _controller.reverse();
    if (mounted) widget.onDismissed();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: widget.action == null,
      child: SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              12,
              18,
              14 + widget.bottomInset,
            ),
            child: SlideTransition(
              position: _slide,
              child: FadeTransition(
                opacity: _fade,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: widget.maxWidth),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xCC141418),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              widget.isError
                                  ? Icons.error_outline_rounded
                                  : Icons.check_circle_rounded,
                              color: widget.accentColor,
                              size: 18,
                            ),
                            const SizedBox(width: 9),
                            Flexible(
                              child: Text(
                                widget.message,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                  letterSpacing: -0.1,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                            if (widget.action != null) ...[
                              const SizedBox(width: 8),
                              widget.action!,
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// LoopinSnackBar adapter maintaining backwards compatibility with call sites
/// across the application while using the CustomSnackBar presentation style.
class LoopinSnackBar {
  static void show(
    BuildContext context,
    String message, {
    LoopinSnackBarType type = LoopinSnackBarType.info,
    Duration duration = const Duration(seconds: 3),
    Widget? action,
  }) {
    CustomSnackBar.show(
      context,
      message: message,
      isError: type == LoopinSnackBarType.error,
      duration: duration,
      action: action,
    );
  }

  static void dismiss() => CustomSnackBar.hide();
}
