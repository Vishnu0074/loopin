import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Unified custom app bar used across Loopin screens with a continuous
/// progressive blur shader on Impeller-backed targets.
class LoopinAppBar extends StatefulWidget implements PreferredSizeWidget {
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
  State<LoopinAppBar> createState() => _LoopinAppBarState();
}

class _LoopinAppBarState extends State<LoopinAppBar> {
  static FragmentProgram? _program;
  static Future<FragmentProgram?>? _programLoad;

  @override
  void initState() {
    super.initState();
    _ensureShaderLoaded();
  }

  void _ensureShaderLoaded() {
    if (_program != null || !ImageFilter.isShaderFilterSupported) return;
    _programLoad ??= FragmentProgram.fromAsset('shaders/progressive_blur.frag')
        .then<FragmentProgram?>((p) {
      _program = p;
      return p;
    }).catchError((Object _) => null);
    _programLoad!.then((loaded) {
      if (loaded != null && mounted) setState(() {});
    });
  }

  ImageFilter _buildBackdropFilter() {
    final program = _program;
    if (program != null && ImageFilter.isShaderFilterSupported) {
      return ImageFilter.shader(program.fragmentShader());
    }
    return ImageFilter.blur(sigmaX: 14, sigmaY: 14);
  }

  @override
  Widget build(BuildContext context) {
    final canPop =
        widget.automaticallyImplyLeading && Navigator.of(context).canPop();
    final effectiveLeading = widget.leading ??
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

    final titleContent = widget.titleWidget ??
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: widget.centerTitle
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            if (widget.title != null)
              Text(
                widget.title!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
            if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
              Text(
                widget.subtitle!,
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

    return Stack(
      children: [
        Positioned.fill(
          child: ClipRect(
            child: BackdropFilter(
              filter: _buildBackdropFilter(),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColors.background.withValues(alpha: 0.90),
                  AppColors.background.withValues(alpha: 0.58),
                  AppColors.background.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.60, 1.0],
              ),
            ),
          ),
        ),
        SafeArea(
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: widget.toolbarHeight,
                child: Padding(
                  padding: widget.padding ??
                      const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      if (effectiveLeading != null) effectiveLeading,
                      if (widget.centerTitle) ...[
                        if (effectiveLeading == null &&
                            (widget.actions?.isNotEmpty ?? false))
                          const SizedBox(width: 42),
                        Expanded(child: Center(child: titleContent)),
                      ] else
                        Expanded(child: titleContent),
                      if (widget.actions != null && widget.actions!.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: widget.actions!,
                        )
                      else if (widget.centerTitle && effectiveLeading != null)
                        const SizedBox(width: 42),
                    ],
                  ),
                ),
              ),
              if (widget.bottom != null) widget.bottom!,
            ],
          ),
        ),
      ],
    );
  }
}
