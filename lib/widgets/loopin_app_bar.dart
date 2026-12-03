import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Shared frosted custom AppBar with a progressive top-to-bottom blur/fade
/// used across Loopin screens.
class LoopinAppBar extends StatelessWidget implements PreferredSizeWidget {
  const LoopinAppBar({
    super.key,
    this.title,
    this.titleWidget,
    this.leading,
    this.actions,
    this.bottom,
    this.centerTitle = false,
    this.automaticallyImplyLeading = true,
    this.toolbarHeight = 60,
    this.horizontalPadding = 16,
  });

  final String? title;
  final Widget? titleWidget;
  final Widget? leading;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final bool centerTitle;
  final bool automaticallyImplyLeading;
  final double toolbarHeight;
  final double horizontalPadding;

  @override
  Size get preferredSize => Size.fromHeight(
    toolbarHeight + (bottom?.preferredSize.height ?? 0),
  );

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final canPop = automaticallyImplyLeading && Navigator.of(context).canPop();
    final effectiveLeading = leading ??
        (canPop
            ? IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 19,
                  color: palette.text,
                ),
              )
            : null);

    final resolvedTitle = titleWidget ??
        (title != null
            ? Text(
                title!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.text,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              )
            : const SizedBox.shrink());

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                palette.background.withValues(alpha: 0.92),
                palette.background.withValues(alpha: 0.72),
                palette.background.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.74, 1.0],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: toolbarHeight,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPadding,
                    ),
                    child: centerTitle
                        ? Stack(
                            alignment: Alignment.center,
                            children: [
                              if (effectiveLeading != null)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: effectiveLeading,
                                ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 48,
                                ),
                                child: resolvedTitle,
                              ),
                              if (actions != null && actions!.isNotEmpty)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: actions!,
                                  ),
                                ),
                            ],
                          )
                        : Row(
                            children: [
                              if (effectiveLeading != null) ...[
                                effectiveLeading,
                                const SizedBox(width: 4),
                              ],
                              Expanded(child: resolvedTitle),
                              if (actions != null && actions!.isNotEmpty)
                                ...actions!,
                            ],
                          ),
                  ),
                ),
                if (bottom != null) bottom!,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
