import 'dart:ui' as ui;

import 'package:flutter/material.dart';

class FloatingNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const FloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(100);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1.0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.32 : 0.16),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: Material(
                  color: scheme.surfaceContainerHigh.withValues(
                    alpha: isDark ? 0.72 : 0.78,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(
                          alpha: isDark ? 0.28 : 0.42,
                        ),
                        width: 0.8,
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _NavIconItem(
                          icon: Icons.music_note_outlined,
                          selectedIcon: Icons.music_note_rounded,
                          tooltip: 'Now Playing',
                          isSelected: currentIndex == 0,
                          onTap: () => onTap(0),
                        ),
                        const SizedBox(width: 4),
                        _NavIconItem(
                          icon: Icons.lyrics_outlined,
                          selectedIcon: Icons.lyrics_rounded,
                          tooltip: 'Live Lyrics',
                          isSelected: currentIndex == 1,
                          onTap: () => onTap(1),
                        ),
                        const SizedBox(width: 4),
                        _NavIconItem(
                          icon: Icons.library_music_outlined,
                          selectedIcon: Icons.library_music_rounded,
                          tooltip: 'Local Library',
                          isSelected: currentIndex == 2,
                          onTap: () => onTap(2),
                        ),
                        const SizedBox(width: 4),
                        _NavIconItem(
                          icon: Icons.settings_outlined,
                          selectedIcon: Icons.settings_rounded,
                          tooltip: 'Settings & About',
                          isSelected: currentIndex == 3,
                          onTap: () => onTap(3),
                        ),
                      ],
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

class _NavIconItem extends StatelessWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String tooltip;
  final bool isSelected;
  final VoidCallback onTap;

  const _NavIconItem({
    required this.icon,
    required this.selectedIcon,
    required this.tooltip,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(100),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
          decoration: BoxDecoration(
            color: isSelected ? scheme.secondaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(100),
          ),
          child: Icon(
            isSelected ? selectedIcon : icon,
            size: 24,
            color: isSelected
                ? scheme.onSecondaryContainer
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
