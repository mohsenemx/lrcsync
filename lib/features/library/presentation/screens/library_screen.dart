import 'package:flutter/material.dart';

import '../../../../core/settings/app_settings_controller.dart';
import '../../../../core/widgets/album_art_view.dart';
import '../../../../core/widgets/glass_app_bar.dart';
import '../../../now_playing/data/models/lyrics_result.dart';
import '../../../now_playing/data/models/track_info.dart';
import '../../../now_playing/data/services/lyrics_service.dart';
import '../../../now_playing/data/services/native_media_service.dart';
import '../../../now_playing/presentation/widgets/lyrics_workspace.dart';
import '../../../now_playing/data/models/parsed_lyrics.dart';
import '../controllers/library_controller.dart';

import 'dart:io';

class LibraryScreen extends StatefulWidget {
  final LibraryController controller;
  final AppSettingsController settings;
  final LyricsService lyricsService;

  const LibraryScreen({
    super.key,
    required this.controller,
    required this.settings,
    required this.lyricsService,
  });

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.controller.loadTracks();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openTrackLyricsModal(TrackInfo track) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _TrackLyricsModalSheet(
        track: track,
        mediaService: widget.controller.mediaService,
        lyricsService: widget.lyricsService,
        settings: widget.settings,
        onLrcSaved: (String lrcType) =>
            widget.controller.markTrackHasLrc(track.filePath, lrcType: lrcType),
      ),
    );
  }

  void _openBatchDownloadModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _BatchDownloadModalSheet(
        controller: widget.controller,
        lyricsService: widget.lyricsService,
        settings: widget.settings,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: GlassAppBar(
        title: const Text('Local Library'),
        actions: [
          IconButton(
            icon: const Icon(Icons.downloading_rounded),
            tooltip: 'Download Lyrics for All Songs',
            onPressed: _openBatchDownloadModal,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Rescan Local Library',
            onPressed: widget.controller.loadTracks,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final tracks = widget.controller.filteredTracks;

          return Column(
            children: [
              // Active Batch Banner if running in background
              if (widget.controller.isBatchRunning)
                _ActiveBatchBanner(
                  controller: widget.controller,
                  onTap: _openBatchDownloadModal,
                ),

              // Filter Search Bar
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
                child: SearchBar(
                  controller: _searchCtrl,
                  hintText: 'Filter songs, artists, or albums...',
                  leading: const Icon(Icons.search_rounded),
                  trailing: [
                    if (widget.controller.searchQuery.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _searchCtrl.clear();
                          widget.controller.setSearchQuery('');
                        },
                      ),
                  ],
                  onChanged: widget.controller.setSearchQuery,
                  elevation: const WidgetStatePropertyAll(0),
                  backgroundColor: WidgetStatePropertyAll(
                    scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                  ),
                ),
              ),

              Expanded(
                child: widget.controller.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : tracks.isEmpty
                    ? Center(
                        child: Text(
                          'No audio files found.',
                          style: textTheme.bodyLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 120),
                        itemCount: tracks.length,
                        itemBuilder: (context, index) {
                          final track = tracks[index];
                          return ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            leading: AlbumArtView(
                              track: track,
                              mediaService: widget.controller.mediaService,
                              size: 52,
                              borderRadius: 12,
                            ),
                            title: Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${track.artist} • ${track.album}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (track.hasLocalLrc)
                                  _LrcTypeBadge(
                                    type: track.localLrcType ?? 'LRC',
                                  )
                                else
                                  Icon(
                                    Icons.download_for_offline_outlined,
                                    color: scheme.onSurfaceVariant,
                                  ),
                              ],
                            ),
                            onTap: () => _openTrackLyricsModal(track),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ActiveBatchBanner extends StatelessWidget {
  final LibraryController controller;
  final VoidCallback onTap;

  const _ActiveBatchBanner({required this.controller, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final total = controller.batchTotal;
    final processed = controller.batchProcessed;
    final progress = total > 0 ? (processed / total).clamp(0.0, 1.0) : 0.0;
    final percent = (progress * 100).round();
    final current = controller.currentBatchTrackTitle;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primaryContainer,
                  Color.alphaBlend(
                    scheme.tertiaryContainer.withValues(alpha: 0.72),
                    scheme.surface,
                  ),
                ],
              ),
              border: Border.all(color: scheme.primary.withValues(alpha: 0.18)),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: 0.12),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 4,
                          strokeCap: StrokeCap.round,
                          backgroundColor: scheme.onPrimaryContainer.withValues(
                            alpha: 0.14,
                          ),
                          color: scheme.onPrimaryContainer,
                        ),
                        Text(
                          '$percent%',
                          style: textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.onPrimaryContainer,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Batch downloading lyrics',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$processed / $total',
                              style: textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: scheme.onPrimaryContainer.withValues(
                                  alpha: 0.8,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          current ?? 'Preparing next track...',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onPrimaryContainer.withValues(
                              alpha: 0.78,
                            ),
                            fontSize: 11.5,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Row(
                          children: [
                            _BatchMiniCount(
                              icon: Icons.check_circle_rounded,
                              count: controller.batchSucceeded,
                              color: scheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: 10),
                            _BatchMiniCount(
                              icon: Icons.skip_next_rounded,
                              count: controller.batchSkipped,
                              color: scheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: 10),
                            _BatchMiniCount(
                              icon: Icons.error_rounded,
                              count: controller.batchFailed,
                              color: scheme.onPrimaryContainer,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Stop batch download',
                    onPressed: controller.cancelBatchDownload,
                    icon: Icon(
                      Icons.stop_circle_outlined,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: scheme.onPrimaryContainer.withValues(alpha: 0.85),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BatchMiniCount extends StatelessWidget {
  final IconData icon;
  final int count;
  final Color color;

  const _BatchMiniCount({
    required this.icon,
    required this.count,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color.withValues(alpha: 0.72)),
        const SizedBox(width: 3),
        Text(
          '$count',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: color.withValues(alpha: 0.82),
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _BatchDownloadModalSheet extends StatelessWidget {
  final LibraryController controller;
  final LyricsService lyricsService;
  final AppSettingsController settings;

  const _BatchDownloadModalSheet({
    required this.controller,
    required this.lyricsService,
    required this.settings,
  });

  static const List<int> _delayOptionsMs = [100, 500, 1000, 2000, 2500];

  String _formatDelay(int ms) {
    if (ms % 1000 == 0) return '${ms ~/ 1000}s';
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }

  Widget _buildDelayOption(BuildContext context, int ms) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final selected = controller.delayMilliseconds == ms;
    final isRunning = controller.isBatchRunning;
    final caution = ms <= 500;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: isRunning && !selected ? 0.55 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: isRunning ? null : () => controller.setDelayMilliseconds(ms),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: BoxDecoration(
              color: selected
                  ? scheme.primary
                  : scheme.surfaceContainerHigh.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? scheme.primary
                    : scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (caution) ...[
                  Icon(
                    Icons.bolt_rounded,
                    size: 14,
                    color: selected ? scheme.onPrimary : scheme.error,
                  ),
                  const SizedBox(width: 3),
                ],
                Text(
                  _formatDelay(ms),
                  style: textTheme.labelLarge?.copyWith(
                    color: selected
                        ? scheme.onPrimary
                        : scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final totalSongs = controller.allTracks.length;
        final existingLrcCount = controller.allTracks
            .where((t) => t.hasLocalLrc)
            .length;
        final missingCount = totalSongs > existingLrcCount
            ? totalSongs - existingLrcCount
            : 0;
        final isRunning = controller.isBatchRunning;
        final progress = controller.batchTotal > 0
            ? (controller.batchProcessed / controller.batchTotal).clamp(
                0.0,
                1.0,
              )
            : 0.0;
        final percent = (progress * 100).round();
        final hasActivity = isRunning || controller.batchProcessed > 0;
        final delayMs = controller.delayMilliseconds;

        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              scheme.primaryContainer,
                              scheme.tertiaryContainer,
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: scheme.primary.withValues(alpha: 0.18),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.downloading_rounded,
                          color: scheme.onPrimaryContainer,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Batch Lyrics Downloader',
                              style: textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              totalSongs == 0
                                  ? 'No local tracks found yet'
                                  : '$totalSongs local tracks • $existingLrcCount already synced',
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: Icon(
                          Icons.close_rounded,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Library summary
                  Row(
                    children: [
                      Expanded(
                        child: _BatchSummaryTile(
                          icon: Icons.library_music_rounded,
                          value: '$totalSongs',
                          label: 'Tracks',
                          accent: scheme.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _BatchSummaryTile(
                          icon: Icons.offline_pin_rounded,
                          value: '$existingLrcCount',
                          label: 'Synced',
                          accent: scheme.tertiary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _BatchSummaryTile(
                          icon: Icons.pending_actions_rounded,
                          value: '$missingCount',
                          label: 'Missing',
                          accent: scheme.secondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Options
                  Container(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(
                        alpha: 0.42,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.32),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        SwitchListTile(
                          contentPadding: const EdgeInsets.fromLTRB(
                            16,
                            4,
                            12,
                            0,
                          ),
                          secondary: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer.withValues(
                                alpha: 0.8,
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.fact_check_outlined,
                              size: 19,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                          title: Text(
                            'Skip songs with lyrics',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            'Ignore tracks that already have a local .lrc file',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          value: controller.skipExistingLrc,
                          onChanged: isRunning
                              ? null
                              : controller.setSkipExistingLrc,
                        ),
                        Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: scheme.outlineVariant.withValues(alpha: 0.32),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.speed_rounded,
                                    size: 18,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Delay between requests',
                                      style: textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${_formatDelay(delayMs)} selected',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Longer delays reduce the chance of rate limiting from public lyrics providers.',
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  height: 1.35,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final ms in _delayOptionsMs)
                                    _buildDelayOption(context, ms),
                                ],
                              ),
                              if (delayMs <= 500) ...[
                                const SizedBox(height: 12),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: scheme.errorContainer.withValues(
                                      alpha: 0.85,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: scheme.error.withValues(
                                        alpha: 0.15,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        Icons.warning_amber_rounded,
                                        color: scheme.onErrorContainer,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          'A ${delayMs}ms delay is very short and may cause providers like LRCLIB or LRC.red to rate-limit or temporarily block requests.',
                                          style: textTheme.bodySmall?.copyWith(
                                            color: scheme.onErrorContainer,
                                            fontWeight: FontWeight.w600,
                                            height: 1.35,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Progress & results
                  if (hasActivity) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            scheme.primaryContainer.withValues(alpha: 0.55),
                            scheme.surfaceContainerHighest.withValues(
                              alpha: 0.5,
                            ),
                          ],
                        ),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.14),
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
                                  color: scheme.surface.withValues(alpha: 0.7),
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: isRunning
                                    ? SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.4,
                                          color: scheme.primary,
                                        ),
                                      )
                                    : Icon(
                                        Icons.check_circle_rounded,
                                        size: 22,
                                        color: scheme.primary,
                                      ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isRunning
                                          ? 'Downloading lyrics...'
                                          : 'Batch download finished',
                                      style: textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      '${controller.batchProcessed} of ${controller.batchTotal} tracks processed',
                                      style: textTheme.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '$percent%',
                                style: textTheme.titleLarge?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 8,
                              backgroundColor: scheme.surface.withValues(
                                alpha: 0.65,
                              ),
                            ),
                          ),
                          if (controller.currentBatchTrackTitle != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surface.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.music_note_rounded,
                                    size: 16,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      controller.currentBatchTrackTitle!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodySmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _BatchResultTile(
                                  icon: Icons.check_circle_rounded,
                                  label: 'Saved',
                                  count: controller.batchSucceeded,
                                  color: scheme.primary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _BatchResultTile(
                                  icon: Icons.skip_next_rounded,
                                  label: 'Skipped',
                                  count: controller.batchSkipped,
                                  color: scheme.tertiary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _BatchResultTile(
                                  icon: Icons.error_rounded,
                                  label: 'Not found',
                                  count: controller.batchFailed,
                                  color: scheme.error,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: isRunning
                        ? FilledButton.tonalIcon(
                            onPressed: controller.cancelBatchDownload,
                            style: FilledButton.styleFrom(
                              backgroundColor: scheme.errorContainer,
                              foregroundColor: scheme.onErrorContainer,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                              textStyle: textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            icon: const Icon(Icons.stop_circle_outlined),
                            label: const Text('Stop Batch Download'),
                          )
                        : FilledButton.icon(
                            onPressed: totalSongs == 0
                                ? null
                                : () => controller.startBatchDownload(
                                    lyricsService: lyricsService,
                                    settings: settings,
                                  ),
                            style: FilledButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                              textStyle: textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Start Batch Download'),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BatchSummaryTile extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color accent;

  const _BatchSummaryTile({
    required this.icon,
    required this.value,
    required this.label,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 16, color: accent),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _BatchResultTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final int count;
  final Color color;

  const _BatchResultTile({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.16)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Text(
                '$count',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackLyricsModalSheet extends StatefulWidget {
  final TrackInfo track;
  final NativeMediaService mediaService;
  final LyricsService lyricsService;
  final AppSettingsController settings;
  final ValueChanged<String> onLrcSaved;

  const _TrackLyricsModalSheet({
    required this.track,
    required this.mediaService,
    required this.lyricsService,
    required this.settings,
    required this.onLrcSaved,
  });

  @override
  State<_TrackLyricsModalSheet> createState() => _TrackLyricsModalSheetState();
}

class _TrackLyricsModalSheetState extends State<_TrackLyricsModalSheet> {
  LyricsResult? _lyricsResult;
  bool _isFetching = false;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadExistingLocalLrc();
  }

  Future<void> _loadExistingLocalLrc() async {
    final lrcPath = widget.track.expectedLrcPath;
    if (lrcPath == null) return;
    final file = File(lrcPath);
    if (await file.exists()) {
      final content = (await file.readAsString()).trim();
      if (content.isNotEmpty && mounted) {
        setState(() {
          _lyricsResult = LyricsResult(
            content: content,
            syncType: ParsedLyrics.detectSyncType(content),
            sourceName: 'Local Storage',
          );
        });
      }
    }
  }

  Future<void> _fetchLyrics({
    String? title,
    String? artist,
    String? album,
  }) async {
    setState(() {
      _isFetching = true;
      _error = null;
    });

    final res = await widget.lyricsService.fetchLyrics(
      track: widget.track,
      providersInOrder: widget.settings.activeProvidersInOrder,
      useFallback: widget.settings.useFallbackProvider,
      preferLocalFirst: false,
      preferStandardLrc: widget.settings.preferStandardLrcOverElrc,
      mediaService: widget.mediaService,
      customTitle: title,
      customArtist: artist,
      customAlbum: album,
    );

    if (!mounted) return;
    setState(() {
      _isFetching = false;
      if (res != null) {
        _lyricsResult = res;
      } else {
        final queriedTitle = title?.isNotEmpty == true
            ? title!
            : widget.track.title;
        _error = 'No lyrics found online for "$queriedTitle".';
      }
    });
  }

  Future<void> _saveLyrics() async {
    if (_lyricsResult == null || _isSaving) return;
    setState(() => _isSaving = true);

    final res = await widget.mediaService.saveLrcFile(
      targetPath: widget.track.expectedLrcPath,
      title: widget.track.title,
      artist: widget.track.artist,
      content: _lyricsResult!.content,
    );

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (res.success) {
      final badgeType = _lyricsResult!.isWordSynced
          ? 'eLRC'
          : (_lyricsResult!.isSynced ? 'LRC' : 'Plain');
      widget.onLrcSaved(badgeType);
      Navigator.of(context).pop();
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          res.success ? 'Saved' : (res.error ?? 'Failed to save .lrc file.'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 8,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AlbumArtView(
                  track: widget.track,
                  mediaService: widget.mediaService,
                  size: 64,
                  borderRadius: 16,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.track.artist} • ${widget.track.album}',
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
            const SizedBox(height: 20),
            LyricsWorkspace(
              track: widget.track,
              lyricsResult: _lyricsResult,
              isFetchingLyrics: _isFetching,
              isSavingLyrics: _isSaving,
              lyricsError: _error,
              onFetchLyrics: _fetchLyrics,
              onSaveLyrics: _saveLyrics,
            ),
          ],
        ),
      ),
    );
  }
}

class _LrcTypeBadge extends StatelessWidget {
  final String type; // 'eLRC', 'LRC', or 'Plain'

  const _LrcTypeBadge({required this.type});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final isElrc = type == 'eLRC';
    final isPlain = type == 'Plain';

    final bgColor = isElrc
        ? scheme.tertiaryContainer
        : (isPlain ? scheme.surfaceContainerHighest : scheme.primaryContainer);
    final fgColor = isElrc
        ? scheme.onTertiaryContainer
        : (isPlain ? scheme.onSurfaceVariant : scheme.onPrimaryContainer);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isElrc) ...[
            Icon(Icons.auto_awesome_rounded, size: 12, color: fgColor),
            const SizedBox(width: 4),
          ],
          Text(
            type,
            style: textTheme.labelSmall?.copyWith(
              color: fgColor,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
