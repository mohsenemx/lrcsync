import 'package:flutter/material.dart';

import '../../../../core/settings/app_settings_controller.dart';
import '../../../../core/widgets/glass_app_bar.dart';
import '../controllers/now_playing_controller.dart';
import '../widgets/permissions_modal.dart';
import '../widgets/track_card.dart';

class NowPlayingScreen extends StatefulWidget {
  final NowPlayingController controller;
  final AppSettingsController settings;

  const NowPlayingScreen({
    super.key,
    required this.controller,
    required this.settings,
  });

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  Future<void> _handleSaveLyrics() async {
    final result = await widget.controller.saveLyricsToStorage();
    if (!mounted) return;

    final message = result.success
        ? (result.isInternal ? 'Saved to internal cache.' : 'Saved to disk.')
        : (result.error ?? 'Failed to save .lrc file.');

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(behavior: SnackBarBehavior.floating, content: Text(message)),
    );
  }

  Future<void> _openPermissions() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => PermissionsModal(controller: widget.controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final topInset = glassAppBarInset(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        titleSpacing: 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Now Playing',
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              'LRCSYNC',
              style: textTheme.labelSmall?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.8,
                fontSize: 10,
              ),
            ),
          ],
        ),
        actions: [
          if (!widget.controller.hasAllPermissions)
            IconButton(
              icon: Badge(
                child: Icon(Icons.shield_outlined, color: scheme.error),
              ),
              tooltip: 'Permissions Setup',
              onPressed: _openPermissions,
            ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: IconButton.filledTonal(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Refresh Playing Track',
              onPressed: widget.controller.refreshTrack,
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([widget.controller, widget.settings]),
        builder: (context, _) {
          final track = widget.controller.currentTrack;

          return Stack(
            children: [
              // Soft ambient glow anchored behind the hero section.
              Positioned(
                top: -110,
                right: -80,
                child: IgnorePointer(
                  child: Container(
                    width: 260,
                    height: 260,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          scheme.primary.withValues(alpha: 0.16),
                          scheme.primary.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (track != null)
                ListView(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16, topInset + 8, 16, 132),
                  children: [
                    TrackCard(
                      track: track,
                      mediaService: widget.controller.mediaService,
                      lyricsResult: widget.controller.lyricsResult,
                      isFetchingLyrics: widget.controller.isFetchingLyrics,
                      isSavingLyrics: widget.controller.isSavingLyrics,
                      lyricsError: widget.controller.lyricsError,
                      onFetchLyrics: ({title, artist, album}) =>
                          widget.controller.fetchLyrics(
                            widget.settings,
                            customTitle: title,
                            customArtist: artist,
                            customAlbum: album,
                            forceRemote: true,
                          ),
                      onSaveLyrics: _handleSaveLyrics,
                    ),
                  ],
                )
              else
                ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: EdgeInsets.fromLTRB(20, topInset + 28, 20, 132),
                  children: [
                    _EmptyMediaState(
                      hasAllPermissions: widget.controller.hasAllPermissions,
                      onRefresh: widget.controller.refreshTrack,
                      onOpenPermissions: _openPermissions,
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

class _EmptyMediaState extends StatelessWidget {
  final bool hasAllPermissions;
  final VoidCallback onRefresh;
  final VoidCallback onOpenPermissions;

  const _EmptyMediaState({
    required this.hasAllPermissions,
    required this.onRefresh,
    required this.onOpenPermissions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 32),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primaryContainer,
                  scheme.tertiaryContainer.withValues(alpha: 0.85),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: 0.16),
                  blurRadius: 26,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Icon(
              Icons.graphic_eq_rounded,
              size: 46,
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'No Active Music Detected',
            textAlign: TextAlign.center,
            style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Text(
            hasAllPermissions
                ? 'Play a song in your favorite music player and it will appear here automatically with synced lyrics.'
                : 'Grant the required permissions so LRCSync can detect the active media session and fetch synced lyrics.',
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 22),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: const [
              _EmptyHintPill(
                icon: Icons.graphic_eq_rounded,
                label: 'Real-time detection',
              ),
              _EmptyHintPill(
                icon: Icons.lyrics_rounded,
                label: 'Auto lyric fetch',
              ),
              _EmptyHintPill(
                icon: Icons.palette_rounded,
                label: 'Material You',
              ),
            ],
          ),
          const SizedBox(height: 24),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.tonalIcon(
                onPressed: onRefresh,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Scan Now'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              if (!hasAllPermissions)
                OutlinedButton.icon(
                  onPressed: onOpenPermissions,
                  icon: const Icon(Icons.shield_outlined),
                  label: const Text('Permissions'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyHintPill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _EmptyHintPill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.primary),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
