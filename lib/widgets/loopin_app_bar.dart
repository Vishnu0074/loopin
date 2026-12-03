import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Smooth gradient-masked progressive top blur for headers and app bars.
class ProgressiveBlur extends StatelessWidget {
  const ProgressiveBlur({
    super.key,
    this.height = 160,
    this.tintColor = const Color(0xFF000000),
  });

  final double height;
  final Color tintColor;

  Widget _blurLayer({
    required double sigma,
    required double opacity,
    required double start,
  }) {
    return Positioned.fill(
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) {
          return LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              Colors.transparent,
              Colors.black.withValues(alpha: opacity),
              Colors.black.withValues(alpha: opacity),
            ],
            stops: [0, start, 1],
          ).createShader(bounds);
        },
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ClipRect(
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _blurLayer(sigma: 3, opacity: 0.25, start: 0.0),
              _blurLayer(sigma: 7, opacity: 0.35, start: 0.25),
              _blurLayer(sigma: 12, opacity: 0.45, start: 0.50),
              _blurLayer(sigma: 18, opacity: 0.60, start: 0.72),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      tintColor.withValues(alpha: 0.0),
                      tintColor.withValues(alpha: 0.16),
                      tintColor.withValues(alpha: 0.45),
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Unified custom app bar used across Loopin screens.
class LoopinAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String? title;
  final Widget? titleWidget;
  final String? subtitle;
  final Widget? leading;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final bool centerTitle;
  final bool automaticallyImplyLeading;
  final EdgeInsetsGeometry? padding;
  final double toolbarHeight;

  const LoopinAppBar({
    super.key,
    this.title,
    this.titleWidget,
    this.subtitle,
    this.leading,
    this.actions,
    this.bottom,
    this.centerTitle = false,
    this.automaticallyImplyLeading = true,
    this.padding,
    this.toolbarHeight = 60,
  });

  @override
  Size get preferredSize => Size.fromHeight(
        toolbarHeight + (bottom?.preferredSize.height ?? 0),
      );

  @override
  Widget build(BuildContext context) {
    final canPop = automaticallyImplyLeading && Navigator.of(context).canPop();
    final effectiveLeading = leading ??
        (canPop
            ? Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Material(
                  color: Colors.white.withValues(alpha: 0.06),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.of(context).maybePop(),
                    child: const SizedBox(
                      width: 36,
                      height: 36,
                      child: Icon(
                        Icons.arrow_back_rounded,
                        size: 19,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              )
            : null);

    final titleContent = titleWidget ??
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              centerTitle ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            if (title != null)
              Text(
                title!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        );

    final topPadding = MediaQuery.paddingOf(context).top;
    final blurHeight = topPadding + preferredSize.height + 28;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ProgressiveBlur(
            height: blurHeight,
            tintColor: AppColors.background,
          ),
        ),
        SafeArea(
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: toolbarHeight,
                child: Padding(
                  padding: padding ??
                      const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      if (effectiveLeading != null) effectiveLeading,
                      if (centerTitle) ...[
                        if (effectiveLeading == null &&
                            (actions?.isNotEmpty ?? false))
                          const SizedBox(width: 42),
                        Expanded(child: Center(child: titleContent)),
                      ] else
                        Expanded(child: titleContent),
                      if (actions != null && actions!.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: actions!,
                        )
                      else if (centerTitle && effectiveLeading != null)
                        const SizedBox(width: 42),
                    ],
                  ),
                ),
              ),
              if (bottom != null) bottom!,
            ],
          ),
        ),
      ],
    );
  }
}
