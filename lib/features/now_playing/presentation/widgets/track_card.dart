import 'package:flutter/material.dart';

import '../../../../core/widgets/album_art_view.dart';
import '../../data/models/lyrics_result.dart';
import '../../data/models/track_info.dart';
import '../../data/services/native_media_service.dart';
import 'lyrics_workspace.dart';

class TrackCard extends StatelessWidget {
  final TrackInfo track;
  final NativeMediaService mediaService;
  final LyricsResult? lyricsResult;
  final bool isFetchingLyrics;
  final bool isSavingLyrics;
  final String? lyricsError;
  final void Function({String? title, String? artist, String? album})
  onFetchLyrics;
  final VoidCallback onSaveLyrics;

  const TrackCard({
    super.key,
    required this.track,
    required this.mediaService,
    required this.lyricsResult,
    required this.isFetchingLyrics,
    required this.isSavingLyrics,
    required this.lyricsError,
    required this.onFetchLyrics,
    required this.onSaveLyrics,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _TrackHeroCard(track: track, mediaService: mediaService),
        const SizedBox(height: 16),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.lyrics_rounded,
                        size: 19,
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Lyrics',
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            'Fetch, edit metadata, preview & save .lrc',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                LyricsWorkspace(
                  track: track,
                  lyricsResult: lyricsResult,
                  isFetchingLyrics: isFetchingLyrics,
                  isSavingLyrics: isSavingLyrics,
                  lyricsError: lyricsError,
                  onFetchLyrics: onFetchLyrics,
                  onSaveLyrics: onSaveLyrics,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TrackHeroCard extends StatelessWidget {
  final TrackInfo track;
  final NativeMediaService mediaService;

  const _TrackHeroCard({required this.track, required this.mediaService});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    final topGradient = Color.alphaBlend(
      scheme.primaryContainer.withValues(alpha: 0.72),
      scheme.surface,
    );
    final midGradient = scheme.surfaceContainerHigh;
    final bottomGradient = Color.alphaBlend(
      scheme.tertiaryContainer.withValues(alpha: 0.42),
      scheme.surface,
    );

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.09),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [topGradient, midGradient, bottomGradient],
              stops: const [0.0, 0.55, 1.0],
            ),
            border: Border.all(color: scheme.primary.withValues(alpha: 0.12)),
            borderRadius: BorderRadius.circular(32),
          ),
          child: Stack(
            children: [
              Positioned(
                top: -64,
                right: -42,
                child: _AmbientOrb(
                  size: 190,
                  color: scheme.primary.withValues(alpha: 0.16),
                ),
              ),
              Positioned(
                bottom: -78,
                left: -56,
                child: _AmbientOrb(
                  size: 210,
                  color: scheme.tertiary.withValues(alpha: 0.18),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  track.isPlaying
                                      ? Icons.graphic_eq_rounded
                                      : Icons.pause_rounded,
                                  size: 16,
                                  color: scheme.onPrimary,
                                ),
                                const SizedBox(width: 7),
                                Flexible(
                                  child: Text(
                                    '${track.isPlaying ? 'Now Playing' : 'Paused'} • ${track.sourceAppName}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: textTheme.labelMedium?.copyWith(
                                      color: scheme.onPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surface.withValues(alpha: 0.74),
                            borderRadius: BorderRadius.circular(100),
                            border: Border.all(
                              color: scheme.outlineVariant.withValues(
                                alpha: 0.35,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.schedule_rounded,
                                size: 15,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                track.formattedDuration,
                                style: textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            scheme.primary.withValues(alpha: 0.78),
                            scheme.tertiary.withValues(alpha: 0.42),
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: scheme.primary.withValues(alpha: 0.24),
                            blurRadius: 26,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: AlbumArtView(
                        track: track,
                        mediaService: mediaService,
                        size: 128,
                        borderRadius: 27,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          height: 1.18,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: textTheme.titleMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _MetadataPill(
                          icon: track.isStreamingOrExternal
                              ? Icons.cloud_outlined
                              : Icons.folder_rounded,
                          label: track.isStreamingOrExternal
                              ? 'Streaming'
                              : 'Local file',
                        ),
                        if (track.hasLocalLrc)
                          _MetadataPill(
                            icon: Icons.offline_pin_rounded,
                            label: '${track.localLrcType ?? 'LRC'} on disk',
                            accent: true,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AmbientOrb extends StatelessWidget {
  final double size;
  final Color color;

  const _AmbientOrb({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0.0)],
          ),
        ),
      ),
    );
  }
}

class _MetadataPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool accent;

  const _MetadataPill({
    required this.icon,
    required this.label,
    this.accent = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final bg = accent
        ? scheme.tertiaryContainer.withValues(alpha: 0.85)
        : scheme.surface.withValues(alpha: 0.72);
    final fg = accent ? scheme.onTertiaryContainer : scheme.onSurfaceVariant;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(
          color: accent
              ? scheme.tertiary.withValues(alpha: 0.25)
              : scheme.outlineVariant.withValues(alpha: 0.32),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 6),
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
