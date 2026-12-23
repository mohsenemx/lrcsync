import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The vertical inset needed to keep scrollable content clear of a
/// [GlassAppBar] when a [Scaffold] uses `extendBodyBehindAppBar: true`.
double glassAppBarInset(BuildContext context) =>
    MediaQuery.paddingOf(context).top + kToolbarHeight;

/// A translucent, blurred app bar that keeps its glass look while content
/// scrolls underneath it.
class GlassAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget? title;
  final List<Widget>? actions;
  final double? titleSpacing;
  final double toolbarHeight;
  final bool automaticallyImplyLeading;

  const GlassAppBar({
    super.key,
    this.title,
    this.actions,
    this.titleSpacing,
    this.toolbarHeight = kToolbarHeight,
    this.automaticallyImplyLeading = true,
  });

  @override
  Size get preferredSize => Size.fromHeight(toolbarHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final base = isDark ? scheme.surface : scheme.surfaceContainerLowest;

    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                base.withValues(alpha: isDark ? 0.78 : 0.82),
                base.withValues(alpha: isDark ? 0.60 : 0.66),
              ],
            ),
            border: Border(
              bottom: BorderSide(
                color: scheme.outlineVariant.withValues(
                  alpha: isDark ? 0.26 : 0.36,
                ),
                width: 0.8,
              ),
            ),
          ),
          child: AppBar(
            title: title,
            actions: actions,
            titleSpacing: titleSpacing,
            toolbarHeight: toolbarHeight,
            automaticallyImplyLeading: automaticallyImplyLeading,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            shadowColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            systemOverlayStyle:
                (isDark
                        ? SystemUiOverlayStyle.light
                        : SystemUiOverlayStyle.dark)
                    .copyWith(
                      statusBarColor: Colors.transparent,
                      systemStatusBarContrastEnforced: false,
                    ),
          ),
        ),
      ),
    );
  }
}
