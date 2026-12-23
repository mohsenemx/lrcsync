import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../../core/services/update_service.dart';
import '../../../../core/settings/app_settings_controller.dart';
import '../../../../core/widgets/glass_app_bar.dart';
import '../../../now_playing/presentation/controllers/now_playing_controller.dart';
import '../../../now_playing/presentation/widgets/permissions_modal.dart';

class SettingsScreen extends StatelessWidget {
  final AppSettingsController settings;
  final NowPlayingController nowPlayingController;

  const SettingsScreen({
    super.key,
    required this.settings,
    required this.nowPlayingController,
  });

  void _openSubpage(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final topInset = glassAppBarInset(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Settings')),
      body: ListenableBuilder(
        listenable: Listenable.merge([settings, nowPlayingController]),
        builder: (context, _) {
          return ListView(
            padding: EdgeInsets.fromLTRB(16, topInset + 12, 16, 120),
            children: [
              _SettingsCategoryTile(
                icon: Icons.palette_outlined,
                iconBgColor: scheme.primaryContainer,
                iconColor: scheme.onPrimaryContainer,
                title: 'Customization & Typography',
                subtitle:
                    'Theme, Material You, app font (${settings.appFont.label}) & lyrics size',
                onTap: () => _openSubpage(
                  context,
                  _CustomizationSubpage(settings: settings),
                ),
              ),
              const SizedBox(height: 12),
              _SettingsCategoryTile(
                icon: Icons.picture_in_picture_alt_rounded,
                iconBgColor: scheme.tertiaryContainer,
                iconColor: scheme.onTertiaryContainer,
                title: 'Floating Lyrics Window',
                subtitle: !nowPlayingController.hasOverlayPermission
                    ? 'Overlay permission required to display over other apps'
                    : '${settings.overlayShape.label} • ${settings.overlayBackgroundStyle.label} • ${(settings.overlayOpacity * 100).round()}% opacity',
                onTap: () => _openSubpage(
                  context,
                  _FloatingOverlaySubpage(
                    settings: settings,
                    nowPlayingController: nowPlayingController,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _SettingsCategoryTile(
                icon: Icons.tune_rounded,
                iconBgColor: scheme.secondaryContainer,
                iconColor: scheme.onSecondaryContainer,
                title: 'Lyrics & Behavior',
                subtitle:
                    'Provider priority (${settings.primaryProvider.name} first), LRC vs eLRC & fallback',
                onTap: () =>
                    _openSubpage(context, _BehaviorSubpage(settings: settings)),
              ),
              const SizedBox(height: 12),
              _SettingsCategoryTile(
                icon: Icons.folder_special_outlined,
                iconBgColor: scheme.tertiaryContainer,
                iconColor: scheme.onTertiaryContainer,
                title: 'Storage & Permissions',
                subtitle:
                    'Notification access, storage permissions & internal cache',
                onTap: () => _openSubpage(
                  context,
                  _StoragePermissionsSubpage(
                    nowPlayingController: nowPlayingController,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _SettingsCategoryTile(
                icon: Icons.info_outline_rounded,
                iconBgColor: scheme.surfaceContainerHighest,
                iconColor: scheme.onSurfaceVariant,
                title: 'About & Updates',
                subtitle: UpdateService.isFdroidBuild
                    ? 'Version ${UpdateService.currentVersion}, feature overview, repo & credits'
                    : 'Version ${UpdateService.currentVersion}, feature overview, releases & credits',
                onTap: () => _openSubpage(
                  context,
                  _AboutSubpage(nowPlayingController: nowPlayingController),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SettingsCategoryTile extends StatelessWidget {
  final IconData icon;
  final Color iconBgColor;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingsCategoryTile({
    required this.icon,
    required this.iconBgColor,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 10,
        ),
        leading: CircleAvatar(
          radius: 24,
          backgroundColor: iconBgColor,
          child: Icon(icon, color: iconColor),
        ),
        title: Text(
          title,
          style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(subtitle, style: textTheme.bodySmall),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}

// ============================================================================
// 1. CUSTOMIZATION & TYPOGRAPHY SUBMENU
// ============================================================================

class _CustomizationSubpage extends StatelessWidget {
  final AppSettingsController settings;

  const _CustomizationSubpage({required this.settings});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final topInset = glassAppBarInset(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Customization')),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          return ListView(
            padding: EdgeInsets.fromLTRB(16, topInset + 16, 16, 16),
            children: [
              const _SectionHeader(title: 'Theme & Colors'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Theme Mode', style: textTheme.titleSmall),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ThemeMode>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: ThemeMode.system,
                              icon: Icon(
                                Icons.brightness_auto_rounded,
                                size: 18,
                              ),
                              label: Text(
                                'System',
                                maxLines: 1,
                                softWrap: false,
                              ),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              icon: Icon(Icons.light_mode_rounded, size: 18),
                              label: Text(
                                'Light',
                                maxLines: 1,
                                softWrap: false,
                              ),
                            ),
                            ButtonSegment(
                              value: ThemeMode.dark,
                              icon: Icon(Icons.dark_mode_rounded, size: 18),
                              label: Text('Dark', maxLines: 1, softWrap: false),
                            ),
                          ],
                          selected: {settings.themeMode},
                          onSelectionChanged: (s) =>
                              settings.setThemeMode(s.first),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Material You Dynamic Color'),
                        subtitle: const Text(
                          'Use wallpaper colors on Android 12+',
                        ),
                        value: settings.useDynamicColor,
                        onChanged: settings.setUseDynamicColor,
                      ),
                      if (!settings.useDynamicColor) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Custom Accent Color',
                          style: textTheme.titleSmall,
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          children: AppSettingsController.availableSeedColors
                              .map((color) {
                                final isSelected = settings.seedColor == color;
                                return GestureDetector(
                                  onTap: () => settings.setSeedColor(color),
                                  child: CircleAvatar(
                                    radius: 18,
                                    backgroundColor: color,
                                    child: isSelected
                                        ? const Icon(
                                            Icons.check,
                                            color: Colors.white,
                                            size: 18,
                                          )
                                        : null,
                                  ),
                                );
                              })
                              .toList(),
                        ),
                        const SizedBox(height: 8),
                      ],
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Pure Black (AMOLED)'),
                        subtitle: const Text(
                          'Pitch black background in dark mode',
                        ),
                        value: settings.amoledDark,
                        onChanged: settings.setAmoledDark,
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Blur Unfocused Lyrics'),
                        subtitle: const Text(
                          'Apply a depth-of-field blur to inactive lines in Live Lyrics',
                        ),
                        value: settings.blurInactiveLyrics,
                        onChanged: settings.setBlurInactiveLyrics,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              const _SectionHeader(title: 'Typography & Lyrics Text Size'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      //const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Center Lyrics'),
                        subtitle: const Text(
                          'Center the lyrics in Live Lyrics',
                        ),
                        value: settings.centerLyrics,
                        onChanged: settings.setCenterLyrics,
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Animate Letters'),
                        subtitle: const Text(
                          'Letters grow one by one in word-by-word lyrics',
                        ),
                        value: settings.animateLetters,
                        onChanged: settings.setAnimateLetters,
                      ),
                      const SizedBox(height: 12),
                      Text('App Font', style: textTheme.titleSmall),

                      const SizedBox(height: 10),
                      DropdownMenu<AppFont>(
                        initialSelection: settings.appFont,
                        expandedInsets: EdgeInsets.zero,
                        leadingIcon: const Icon(Icons.font_download_outlined),
                        textStyle: TextStyle(
                          fontFamily: settings.appFont.fontFamily,
                          fontWeight: FontWeight.w600,
                        ),

                        inputDecorationTheme: InputDecorationTheme(
                          filled: true,
                          fillColor: scheme.surface,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(
                              color: scheme.outlineVariant,
                            ),
                          ),
                          outlineBorder: BorderSide(
                            strokeAlign: 10,
                            width: 10,
                            style: BorderStyle.solid,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(
                              color: scheme.outlineVariant,
                            ),
                          ),
                        ),
                        onSelected: (font) {
                          if (font != null) {
                            settings.setAppFont(font);
                          }
                        },
                        dropdownMenuEntries: AppFont.values.map((font) {
                          return DropdownMenuEntry<AppFont>(
                            value: font,
                            label: font.label,
                            style: MenuItemButton.styleFrom(
                              textStyle: TextStyle(
                                fontFamily: font.fontFamily,
                                fontSize: 15,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Fallback font for Persian/Arabic is Vazirmatn.',
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Lyrics Text Size', style: textTheme.titleSmall),
                          Text(
                            '${settings.lyricsFontSize.round()} pt',
                            style: textTheme.labelLarge?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: settings.lyricsFontSize,
                        min: 16.0,
                        max: 36.0,
                        divisions: 10,
                        label: '${settings.lyricsFontSize.round()} pt',
                        onChanged: settings.setLyricsFontSize,
                      ),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          '♪ Preview of live synced lyrics text',
                          style: TextStyle(
                            fontSize: settings.lyricsFontSize,
                            fontWeight: FontWeight.w800,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ============================================================================
// 2. LYRICS & BEHAVIOR SUBMENU
// ============================================================================

class _BehaviorSubpage extends StatelessWidget {
  final AppSettingsController settings;

  const _BehaviorSubpage({required this.settings});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final topInset = glassAppBarInset(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Lyrics & Behavior')),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final providers = settings.providerPriority;

          return ListView(
            padding: EdgeInsets.fromLTRB(16, topInset + 16, 16, 16),
            children: [
              const _SectionHeader(title: 'General Behavior'),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('Keep screen awake'),
                      subtitle: const Text(
                        'Prevent the screen from turning off when on Live Lyrics page',
                      ),
                      value: settings.keepScreenAwake,
                      onChanged: settings.setKeepScreenAwake,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              const _SectionHeader(title: 'Lyrics Timing'),
              _LyricsOffsetCard(settings: settings),
              const SizedBox(height: 20),

              const _SectionHeader(title: 'Format & Fetching Behavior'),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('Prefer Standard LRC over eLRC'),
                      subtitle: const Text(
                        'Save line-by-line .lrc instead of word-by-word eLRC (applies to single & batch downloads)',
                      ),
                      value: settings.preferStandardLrcOverElrc,
                      onChanged: settings.setPreferStandardLrcOverElrc,
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    SwitchListTile(
                      title: const Text('Prefer Local / Cached .lrc First'),
                      subtitle: const Text(
                        'Load existing lyrics from storage before querying online',
                      ),
                      value: settings.preferLocalLrcFirst,
                      onChanged: settings.setPreferLocalLrcFirst,
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    SwitchListTile(
                      title: const Text('Cascade Fallback Across Providers'),
                      subtitle: Text(
                        'Active chain: ${settings.activeProvidersInOrder.map((p) => p.name).join(' → ')}',
                      ),
                      value: settings.useFallbackProvider,
                      onChanged: settings.setUseFallbackProvider,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              const _SectionHeader(title: 'Provider Priority Order'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          'Drag to reorder priority. LRCSync queries #1 first and falls back down the list.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: providers.length,
                        onReorder: settings.reorderProviders,
                        itemBuilder: (context, index) {
                          final provider = providers[index];
                          final isEnabled = settings.isProviderEnabled(
                            provider,
                          );

                          return ListTile(
                            key: ValueKey(provider.name),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            leading: CircleAvatar(
                              radius: 16,
                              backgroundColor: isEnabled
                                  ? scheme.primaryContainer
                                  : scheme.surfaceContainerHighest,
                              child: Text(
                                '#${index + 1}',
                                style: textTheme.labelMedium?.copyWith(
                                  color: isEnabled
                                      ? scheme.onPrimaryContainer
                                      : scheme.outline,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            title: Text(
                              provider.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: isEnabled
                                    ? scheme.onSurface
                                    : scheme.outline,
                              ),
                            ),
                            subtitle: Text(
                              '${provider.description}\n${provider.baseUrl}',
                              style: textTheme.bodySmall?.copyWith(
                                color: isEnabled
                                    ? scheme.onSurfaceVariant
                                    : scheme.outline,
                              ),
                            ),
                            isThreeLine: true,
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Switch(
                                  value: isEnabled,
                                  onChanged: (val) => settings
                                      .toggleProviderEnabled(provider, val),
                                ),
                                ReorderableDragStartListener(
                                  index: index,
                                  child: Padding(
                                    padding: const EdgeInsets.all(8.0),
                                    child: Icon(
                                      Icons.drag_indicator_rounded,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ============================================================================
// 3. STORAGE & PERMISSIONS SUBMENU
// ============================================================================

class _StoragePermissionsSubpage extends StatelessWidget {
  final NowPlayingController nowPlayingController;

  const _StoragePermissionsSubpage({required this.nowPlayingController});

  @override
  Widget build(BuildContext context) {
    final topInset = glassAppBarInset(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Storage & Permissions')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, topInset + 16, 16, 16),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.security_rounded),
                  title: const Text('Permissions Status'),
                  subtitle: const Text(
                    'Review notification listener & audio storage access',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    showDragHandle: true,
                    builder: (_) =>
                        PermissionsModal(controller: nowPlayingController),
                  ),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: const Icon(Icons.delete_sweep_outlined),
                  title: const Text('Clear Internal Lyrics Cache'),
                  subtitle: const Text(
                    'Delete cached lyrics saved for Spotify, YouTube Music & Telegram',
                  ),
                  onTap: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Clear Cached Lyrics?'),
                        content: const Text(
                          'This deletes all streaming lyrics stored in LRCSync\'s internal cache. Local .lrc files in your music folders will not be touched.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Delete Cache'),
                          ),
                        ],
                      ),
                    );

                    if (confirm == true && context.mounted) {
                      final deleted = await nowPlayingController
                          .clearInternalCache();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            behavior: SnackBarBehavior.floating,
                            content: Text(
                              deleted > 0
                                  ? 'Deleted $deleted cached lyrics file${deleted == 1 ? '' : 's'}.'
                                  : 'Internal lyrics cache is already empty.',
                            ),
                          ),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 4. ABOUT & UPDATES SUBMENU
// ============================================================================

class _AboutSubpage extends StatelessWidget {
  final NowPlayingController nowPlayingController;

  const _AboutSubpage({required this.nowPlayingController});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final topInset = glassAppBarInset(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('About & Updates')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, topInset + 8, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primaryContainer,
                  scheme.tertiaryContainer.withValues(alpha: 0.88),
                ],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundColor: scheme.surface.withValues(alpha: 0.72),
                      child: Icon(
                        Icons.lyrics_rounded,
                        color: scheme.primary,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'LRCSync',
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Version ${UpdateService.currentVersion}',
                            style: textTheme.labelLarge?.copyWith(
                              color: scheme.onPrimaryContainer.withValues(
                                alpha: 0.78,
                              ),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surface.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Text(
                        'Material You',
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Real-time Android media session & local/streaming LRC synchronizer built with Flutter and Material You.',
                  style: textTheme.bodyLarge?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'LRCSync listens to your active music player, identifies the song in real time, and finds synced lyrics automatically. It can write .lrc files directly beside local audio, keep a private cache for streaming apps, and display karaoke-style lyrics in-app or in a floating window over other apps.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onPrimaryContainer.withValues(alpha: 0.85),
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const _SectionHeader(title: 'What LRCSync Does'),
          Card(
            margin: EdgeInsets.zero,
            child: const Column(
              children: [
                _AboutFeatureTile(
                  icon: Icons.graphic_eq_rounded,
                  title: 'Live Synced Lyrics',
                  description: 'Follows playback in real time with word-by-word eLRC karaoke, line-synced LRC, and plain lyrics. Tap any line or word to seek.',
                ),
                Divider(height: 1, indent: 64, endIndent: 16),
                _AboutFeatureTile(
                  icon: Icons.picture_in_picture_alt_rounded,
                  title: 'Floating Window & Lyrics Cards',
                  description: 'Float lyrics over other apps while listening, or turn your favorite lines and cover art into shareable lyric cards.',
                ),
                Divider(height: 1, indent: 64, endIndent: 16),
                _AboutFeatureTile(
                  icon: Icons.library_music_rounded,
                  title: 'Local Library & Batch Sync',
                  description: 'Browse your local music with instant search, see existing .lrc formats at a glance, and download lyrics for the whole library with configurable rate limiting.',
                ),
                Divider(height: 1, indent: 64, endIndent: 16),
                _AboutFeatureTile(
                  icon: Icons.cloud_download_rounded,
                  title: 'Multi-Provider Lyrics',
                  description: 'Searches LRCMux, LRCLIB, and LRC.red in your preferred order with automatic fallback, local-first caching, and a manual query editor for messy tags.',
                ),
                Divider(height: 1, indent: 64, endIndent: 16),
                _AboutFeatureTile(
                  icon: Icons.palette_rounded,
                  title: 'Material You Design',
                  description: 'Adapts to your wallpaper with dynamic color, custom seed palettes, light/dark themes, AMOLED black, bundled fonts, and adjustable lyric sizing.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const _SectionHeader(title: 'Updates & Source'),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                if (!UpdateService.isFdroidBuild) ...[
                  ListTile(
                    leading: const Icon(Icons.system_update_rounded),
                    title: const Text('Check for Updates'),
                    subtitle: const Text(
                      'Query GitHub Releases for a newer version',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => UpdateService.checkAndShowModalIfNeeded(
                      context,
                      nowPlayingController.mediaService,
                      isManualCheck: true,
                    ),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    leading: const Icon(Icons.code_rounded),
                    title: const Text('GitHub Repository'),
                    subtitle: const Text('github.com/mohsenemx/lrcsync'),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => nowPlayingController.mediaService.openUrl(
                      'https://github.com/mohsenemx/lrcsync',
                    ),
                  ),
                ],
                if (UpdateService.isFdroidBuild) ...[
                  ListTile(
                    leading: const Icon(Icons.system_update_rounded),
                    title: const Text('Updates'),
                    subtitle: const Text(
                      'Updates are provided through F-Droid.',
                    ),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    leading: const Icon(Icons.code_rounded),
                    title: const Text('GitHub Repository'),
                    subtitle: const Text('github.com/mohsenemx/lrcsync'),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => nowPlayingController.mediaService.openUrl(
                      'https://github.com/mohsenemx/lrcsync',
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          const _SectionHeader(title: 'Credits'),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Lyrics are provided by the community through LRCMux, LRCLIB, and LRC.red. LRCSync is open source under the MIT License and is built with Flutter using Material 3, Dynamic Color, and bundled open-source fonts (Inter, Poppins, Roboto, Ubuntu, Vazirmatn, and JetBrains Mono).',
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        Icons.favorite_outline_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Thanks for using LRCSync and supporting free, community-driven lyrics.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutFeatureTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const _AboutFeatureTile({
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: scheme.onSecondaryContainer),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LyricsOffsetCard extends StatelessWidget {
  final AppSettingsController settings;

  const _LyricsOffsetCard({required this.settings});

  static String formatOffset(double seconds) {
    if (seconds.abs() < 0.05) return '0.0 s';
    final sign = seconds > 0 ? '+' : '-';
    return '$sign${seconds.abs().toStringAsFixed(1)} s';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final offset = settings.lyricsOffsetSeconds;
    final isZero = offset == 0;
    final directionLabel = offset > 0
        ? 'Lyrics appear later'
        : (offset < 0 ? 'Lyrics appear earlier' : 'Lyrics are in sync');
    final directionIcon = offset > 0
        ? Icons.fast_forward_rounded
        : (offset < 0 ? Icons.fast_rewind_rounded : Icons.check_circle_rounded);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.timer_outlined,
                    color: scheme.onSecondaryContainer,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Global Lyrics Offset',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Shift lyric timing for every player and the floating window.',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: isZero
                        ? scheme.surfaceContainerHighest
                        : scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: Text(
                    formatOffset(offset),
                    style: textTheme.labelLarge?.copyWith(
                      color: isZero
                          ? scheme.onSurfaceVariant
                          : scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(
                  directionIcon,
                  size: 16,
                  color: isZero ? scheme.onSurfaceVariant : scheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    isZero
                        ? 'Lyrics are in sync with playback'
                        : '$directionLabel by ${offset.abs().toStringAsFixed(1)} s',
                    style: textTheme.labelMedium?.copyWith(
                      color: isZero ? scheme.onSurfaceVariant : scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (!isZero)
                  TextButton.icon(
                    onPressed: settings.resetLyricsOffset,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(Icons.restart_alt_rounded, size: 16),
                    label: const Text('Reset'),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Stack(
              alignment: Alignment.center,
              children: [
                IgnorePointer(
                  child: Container(
                    width: 1.6,
                    height: 16,
                    color: scheme.outline.withValues(alpha: 0.55),
                  ),
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    tickMarkShape: SliderTickMarkShape.noTickMark,
                    trackHeight: 5,
                    inactiveTrackColor: scheme.surfaceContainerHighest,
                    activeTrackColor: scheme.primary,
                    thumbColor: scheme.primary,
                    overlayColor: scheme.primary.withValues(alpha: 0.14),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 16,
                    ),
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 7.5,
                    ),
                  ),
                  child: Slider(
                    value: offset
                        .clamp(
                          AppSettingsController.minLyricsOffsetSeconds,
                          AppSettingsController.maxLyricsOffsetSeconds,
                        )
                        .toDouble(),
                    min: AppSettingsController.minLyricsOffsetSeconds,
                    max: AppSettingsController.maxLyricsOffsetSeconds,
                    divisions: 200,
                    label: formatOffset(offset),
                    allowedInteraction: SliderInteraction.tapAndSlide,
                    onChanged: settings.setLyricsOffsetSeconds,
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '-10 s',
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    '0',
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    '+10 s',
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _OffsetNudgeButton(
                    label: '-1.0 s',
                    onTap: () => settings.nudgeLyricsOffset(-1.0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _OffsetNudgeButton(
                    label: '-0.1 s',
                    onTap: () => settings.nudgeLyricsOffset(-0.1),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _OffsetNudgeButton(
                    label: '+0.1 s',
                    onTap: () => settings.nudgeLyricsOffset(0.1),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _OffsetNudgeButton(
                    label: '+1.0 s',
                    onTap: () => settings.nudgeLyricsOffset(1.0),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Positive values delay lyrics; negative values show them earlier. Fine-tune in 0.1 s steps. Applies to Live Lyrics and Floating Lyrics.',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OffsetNudgeButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _OffsetNudgeButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return SizedBox(
      height: 36,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          visualDensity: VisualDensity.compact,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
          textStyle: textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, maxLines: 1, softWrap: false),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8, bottom: 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

// ============================================================================
// 5. FLOATING LYRICS WINDOW SUBMENU
// ============================================================================

class _FloatingOverlaySubpage extends StatefulWidget {
  final AppSettingsController settings;
  final NowPlayingController nowPlayingController;

  const _FloatingOverlaySubpage({
    required this.settings,
    required this.nowPlayingController,
  });

  @override
  State<_FloatingOverlaySubpage> createState() =>
      _FloatingOverlaySubpageState();
}

class _FloatingOverlaySubpageState extends State<_FloatingOverlaySubpage>
    with WidgetsBindingObserver {
  static const ColorFilter _grayscaleFilter = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  static const ColorFilter _identityFilter = ColorFilter.mode(
    Colors.transparent,
    BlendMode.srcOver,
  );

  late Listenable _listenable;

  AppSettingsController get settings => widget.settings;
  NowPlayingController get controller => widget.nowPlayingController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listenable = Listenable.merge([settings, controller]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(controller.checkPermissions());
      }
    });
  }

  @override
  void didUpdateWidget(covariant _FloatingOverlaySubpage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != settings ||
        oldWidget.nowPlayingController != controller) {
      _listenable = Listenable.merge([settings, controller]);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(controller.checkPermissions());
    }
  }

  Color _previewBgColor(ColorScheme scheme, bool isDark) {
    switch (settings.overlayBackgroundStyle) {
      case OverlayBackgroundStyle.themeSurface:
        final base = (isDark && settings.amoledDark)
            ? Colors.black
            : scheme.surfaceContainerHigh;
        return base.withValues(alpha: settings.overlayOpacity);
      case OverlayBackgroundStyle.amoledBlack:
        return Colors.black.withValues(alpha: settings.overlayOpacity);
      case OverlayBackgroundStyle.frostedDark:
        return const Color(0xFF14151A)
            .withValues(alpha: settings.overlayOpacity);
      case OverlayBackgroundStyle.frostedLight:
        return const Color(0xFFF6F7FB)
            .withValues(alpha: settings.overlayOpacity);
      case OverlayBackgroundStyle.transparent:
        return Colors.transparent;
      case OverlayBackgroundStyle.customColor:
        return settings.overlayCustomColor.withValues(
          alpha: settings.overlayOpacity,
        );
    }
  }

  Color _previewFgColor(ColorScheme scheme) {
    switch (settings.overlayBackgroundStyle) {
      case OverlayBackgroundStyle.amoledBlack:
      case OverlayBackgroundStyle.frostedDark:
      case OverlayBackgroundStyle.transparent:
        return Colors.white;
      case OverlayBackgroundStyle.frostedLight:
        return const Color(0xFF1A1C1E);
      case OverlayBackgroundStyle.customColor:
        return ThemeData.estimateBrightnessForColor(
                  settings.overlayCustomColor,
                ) ==
                Brightness.dark
            ? Colors.white
            : const Color(0xFF1A1C1E);
      case OverlayBackgroundStyle.themeSurface:
        return scheme.onSurface;
    }
  }

  IconData _shapeIcon(OverlayShape shape) {
    switch (shape) {
      case OverlayShape.rounded:
        return Icons.rounded_corner_rounded;
      case OverlayShape.pill:
        return Icons.stadium_outlined;
      case OverlayShape.softSquare:
        return Icons.crop_square_rounded;
      case OverlayShape.sharp:
        return Icons.square_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final topInset = glassAppBarInset(context);
        final hasPermission = controller.hasOverlayPermission;
        final isTransparent =
            settings.overlayBackgroundStyle ==
            OverlayBackgroundStyle.transparent;

        return Scaffold(
          extendBodyBehindAppBar: true,
          appBar: GlassAppBar(
            title: const Text('Floating Lyrics'),
            actions: [
              TextButton(
                onPressed: hasPermission ? settings.resetOverlayDefaults : null,
                child: const Text('Reset'),
              ),
            ],
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(16, topInset + 12, 16, 40),
            children: [
              if (!hasPermission) ...[
                _OverlayPermissionGate(
                  onGrant: () =>
                      unawaited(controller.requestOverlayPermission()),
                ),
                const SizedBox(height: 16),
              ],
              AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                opacity: hasPermission ? 1.0 : 0.55,
                child: ColorFiltered(
                  colorFilter: hasPermission
                      ? _identityFilter
                      : _grayscaleFilter,
                  child: IgnorePointer(
                    ignoring: !hasPermission,
                    child: ExcludeSemantics(
                      excluding: !hasPermission,
                      child: _buildSettingsContent(
                        context,
                        scheme,
                        isDark,
                        isTransparent,
                        hasPermission,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSettingsContent(
    BuildContext context,
    ColorScheme scheme,
    bool isDark,
    bool isTransparent,
    bool hasPermission,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final sliderTheme = SliderTheme.of(context).copyWith(
      trackHeight: 5,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.5),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      inactiveTrackColor: scheme.surfaceContainerHighest,
      activeTrackColor: scheme.primary,
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: 0.14),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPreviewCard(
          context,
          scheme,
          isDark,
          isTransparent,
          hasPermission,
        ),
        const SizedBox(height: 20),

        _OverlaySettingsCard(
          icon: Icons.palette_outlined,
          title: 'Shape & Background',
          subtitle: 'Choose the floating window silhouette, surface & opacity.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _OptionLabel(
                label: 'Window Shape',
                trailing: settings.overlayShape.label,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: OverlayShape.values.map((shape) {
                  return _OverlayChoiceChip(
                    label: shape.label,
                    icon: _shapeIcon(shape),
                    selected: settings.overlayShape == shape,
                    onSelected: () => settings.setOverlayShape(shape),
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              _OptionLabel(
                label: 'Background Style',
                trailing: settings.overlayBackgroundStyle.label,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: OverlayBackgroundStyle.values.map((style) {
                  return _OverlayChoiceChip(
                    label: style.label,
                    selected: settings.overlayBackgroundStyle == style,
                    onSelected: () => settings.setOverlayBackgroundStyle(style),
                  );
                }).toList(),
              ),
              if (settings.overlayBackgroundStyle ==
                  OverlayBackgroundStyle.customColor) ...[
                const SizedBox(height: 18),
                const _OptionLabel(label: 'Custom Color'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: AppSettingsController.availableOverlayColors.map((
                    color,
                  ) {
                    return _OverlayColorSwatch(
                      color: color,
                      selected: settings.overlayCustomColor == color,
                      onTap: () => settings.setOverlayCustomColor(color),
                    );
                  }).toList(),
                ),
              ],
              if (!isTransparent) ...[
                const SizedBox(height: 18),
                _OptionLabel(
                  label: 'Background Opacity',
                  trailing: '${(settings.overlayOpacity * 100).round()}%',
                ),
                SliderTheme(
                  data: sliderTheme,
                  child: Slider(
                    value: settings.overlayOpacity,
                    min: 0.15,
                    max: 1.0,
                    divisions: 17,
                    label: '${(settings.overlayOpacity * 100).round()}%',
                    onChanged: settings.setOverlayOpacity,
                  ),
                ),
                const SizedBox(height: 4),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Show Window Border',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    'Add a subtle outline around the floating card',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  value: settings.overlayShowBorder,
                  onChanged: settings.setOverlayShowBorder,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        _OverlaySettingsCard(
          icon: Icons.aspect_ratio_rounded,
          title: 'Default Size',
          subtitle: 'Set how much screen space the floating lyrics occupy.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Full Screen Width',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  'Span edge-to-edge, or disable to customize width',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                value: settings.overlayFullWidth,
                onChanged: settings.setOverlayFullWidth,
              ),
              if (!settings.overlayFullWidth) ...[
                const SizedBox(height: 10),
                _OptionLabel(
                  label: 'Window Width',
                  trailing: '${settings.overlayWidthDp.round()} dp',
                ),
                SliderTheme(
                  data: sliderTheme,
                  child: Slider(
                    value: settings.overlayWidthDp,
                    min: 220.0,
                    max: 420.0,
                    divisions: 20,
                    label: '${settings.overlayWidthDp.round()} dp',
                    onChanged: settings.setOverlayWidthDp,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              _OptionLabel(
                label: 'Window Height',
                trailing: '${settings.overlayHeightDp.round()} dp',
              ),
              SliderTheme(
                data: sliderTheme,
                child: Slider(
                  value: settings.overlayHeightDp,
                  min: 120.0,
                  max: 400.0,
                  divisions: 28,
                  label: '${settings.overlayHeightDp.round()} dp',
                  onChanged: settings.setOverlayHeightDp,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.32),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.lightbulb_outline_rounded,
                      size: 18,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tip: You can also resize directly on the floating window using the ⤢ icon.',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.tertiaryContainer.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: scheme.tertiary.withValues(alpha: 0.18)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: scheme.onTertiaryContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  hasPermission
                      ? 'Changes apply live while the floating window is active.'
                      : 'Grant overlay permission above to unlock these controls.',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onTertiaryContainer,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewCard(
    BuildContext context,
    ColorScheme scheme,
    bool isDark,
    bool isTransparent,
    bool hasPermission,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final previewBg = _previewBgColor(scheme, isDark);
    final previewFg = _previewFgColor(scheme);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.42),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Icons.visibility_rounded,
                  size: 20,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Live Preview',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'See how the floating window looks over apps',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _PreviewStatusChip(ready: hasPermission),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          scheme.primary.withValues(alpha: 0.52),
                          scheme.tertiary.withValues(alpha: 0.42),
                          scheme.secondaryContainer,
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: -28,
                  right: -24,
                  child: _PreviewBlob(
                    size: 120,
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                Positioned(
                  bottom: -38,
                  left: -30,
                  child: _PreviewBlob(
                    size: 140,
                    color: scheme.primary.withValues(alpha: 0.18),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                    decoration: BoxDecoration(
                      color: previewBg,
                      borderRadius: BorderRadius.circular(
                        settings.overlayShape.borderRadius,
                      ),
                      border: settings.overlayShowBorder && !isTransparent
                          ? Border.all(color: previewFg.withValues(alpha: 0.18))
                          : null,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.drag_indicator_rounded,
                              size: 14,
                              color: previewFg.withValues(alpha: 0.65),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Song Title • Artist',
                                style: textTheme.labelSmall?.copyWith(
                                  color: previewFg.withValues(alpha: 0.75),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.open_in_full_rounded,
                              size: 15,
                              color: previewFg.withValues(alpha: 0.7),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.pause_rounded,
                              size: 18,
                              color: scheme.primary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Previous lyric line...',
                          style: textTheme.bodySmall?.copyWith(
                            color: previewFg.withValues(alpha: 0.4),
                            fontSize: 11.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Active synced lyric line',
                          textAlign: TextAlign.center,
                          style: textTheme.titleMedium?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w800,
                            shadows: isTransparent
                                ? const [
                                    Shadow(
                                      color: Colors.black87,
                                      blurRadius: 8,
                                      offset: Offset(0, 1),
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Next upcoming lyric line',
                          style: textTheme.bodySmall?.copyWith(
                            color: previewFg.withValues(alpha: 0.55),
                            fontSize: 11.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: 0.42,
                            minHeight: 3,
                            backgroundColor: previewFg.withValues(alpha: 0.16),
                            color: scheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayPermissionGate extends StatelessWidget {
  final VoidCallback onGrant;

  const _OverlayPermissionGate({required this.onGrant});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.errorContainer.withValues(alpha: 0.82),
            scheme.surfaceContainerHighest.withValues(alpha: 0.65),
          ],
        ),
        border: Border.all(color: scheme.error.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: scheme.surface.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  Icons.layers_outlined,
                  color: scheme.error,
                  size: 23,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Display over other apps',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Permission required for Floating Lyrics',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'LRCSync needs overlay permission to draw live lyrics above other apps. Turn it on in system settings, then return here — the controls below unlock automatically once permission is granted.',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurface,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton.icon(
              onPressed: onGrant,
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                textStyle: textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Grant Display Over Other Apps'),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlaySettingsCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  const _OverlaySettingsCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, size: 20, color: scheme.onSecondaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

class _OptionLabel extends StatelessWidget {
  final String label;
  final String? trailing;

  const _OptionLabel({required this.label, this.trailing});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(100),
            ),
            child: Text(
              trailing!,
              style: textTheme.labelSmall?.copyWith(
                color: scheme.onPrimaryContainer,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _OverlayChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onSelected;
  final IconData? icon;

  const _OverlayChoiceChip({
    required this.label,
    required this.selected,
    required this.onSelected,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      avatar: icon == null
          ? null
          : Icon(
              icon,
              size: 16,
              color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
            ),
      onSelected: onSelected == null ? null : (_) => onSelected!(),
      selectedColor: scheme.primary,
      backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      disabledColor: scheme.surfaceContainerHighest.withValues(alpha: 0.3),
      side: BorderSide(
        color: selected
            ? scheme.primary
            : scheme.outlineVariant.withValues(alpha: 0.55),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      labelStyle: textTheme.labelMedium?.copyWith(
        fontWeight: FontWeight.w700,
        color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
      ),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    );
  }
}

class _OverlayColorSwatch extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _OverlayColorSwatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final checkColor =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 46,
        height: 46,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: selected
                ? scheme.primary
                : scheme.outlineVariant.withValues(alpha: 0.6),
            width: selected ? 2.5 : 1.2,
          ),
        ),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          child: selected
              ? Icon(Icons.check_rounded, color: checkColor, size: 18)
              : null,
        ),
      ),
    );
  }
}

class _PreviewStatusChip extends StatelessWidget {
  final bool ready;

  const _PreviewStatusChip({required this.ready});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bg = ready ? scheme.tertiaryContainer : scheme.errorContainer;
    final fg = ready ? scheme.onTertiaryContainer : scheme.onErrorContainer;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ready ? Icons.check_circle_rounded : Icons.lock_outline_rounded,
            size: 13,
            color: fg,
          ),
          const SizedBox(width: 4),
          Text(
            ready ? 'Ready' : 'Locked',
            style: textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewBlob extends StatelessWidget {
  final double size;
  final Color color;

  const _PreviewBlob({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
