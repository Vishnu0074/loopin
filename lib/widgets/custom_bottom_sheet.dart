import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Shared bottom-aligned modal treatment used by custom sheet flows.
Future<T?> showCustomBottomSheet<T>({
  required BuildContext context,
  required String barrierLabel,
  required WidgetBuilder builder,
  EdgeInsets contentPadding = const EdgeInsets.fromLTRB(24, 28, 24, 20),
  double maxWidth = 420,
  bool avoidKeyboard = false,
  bool blurBackground = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: barrierLabel,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (dialogContext, _, __) => SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            0,
            12,
            (avoidKeyboard ? MediaQuery.of(dialogContext).viewInsets.bottom : 0) + 12,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Material(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(32),
              clipBehavior: Clip.antiAlias,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                padding: contentPadding,
                child: builder(dialogContext),
              ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (dialogContext, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      Widget result = SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.12), end: Offset.zero).animate(curved),
        child: FadeTransition(opacity: curved, child: child),
      );
      if (blurBackground) {
        result = BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 3 * curved.value, sigmaY: 3 * curved.value),
          child: result,
        );
      }
      return result;
    },
  );
}

/// Builds the standard sheet shell when a flow needs to manage its own route.
class CustomBottomSheetShell extends StatelessWidget {
  const CustomBottomSheetShell({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(24, 28, 24, 20),
    this.maxWidth = 420,
  });

  final Widget child;
  final EdgeInsets padding;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: maxWidth),
    child: Material(
      color: AppColors.surfaceElevated,
      borderRadius: BorderRadius.circular(32),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        padding: padding,
        child: child,
      ),
    ),
  );
}
