import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/carplay_controller.dart';
import '../theme/carplay_theme.dart';
import '../widgets/album_artwork.dart';
import '../widgets/karaoke_lyrics.dart';
import '../widgets/liquid_glass.dart';

class MediaView extends StatefulWidget {
  const MediaView({
    super.key,
    required this.controller,
    required this.isLandscape,
  });

  final CarPlayController controller;
  final bool isLandscape;

  @override
  State<MediaView> createState() => _MediaViewState();
}

class _MediaViewState extends State<MediaView> {
  bool _showLyrics = true;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final media = c.nowPlaying;

    return LiquidGlassSurface(
      quality: c.glassQuality,
      avoidLiveBlur: true,
      borderRadius: 28,
      opacity: 0.56,
      accentGlow: media.primaryColor,
      padding: EdgeInsets.all(widget.isLandscape ? 14 : 16),
      child: widget.isLandscape
          ? Row(
              children: [
                Expanded(
                  flex: 48,
                  child: _NowPlayingStage(controller: c, media: media),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 52,
                  child: _RightMediaPane(
                    controller: c,
                    showLyrics: _showLyrics,
                    onToggleMode: (v) => setState(() => _showLyrics = v),
                  ),
                ),
              ],
            )
          : Column(
              children: [
                SizedBox(
                  height: 295,
                  child: _NowPlayingStage(controller: c, media: media),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _RightMediaPane(
                    controller: c,
                    showLyrics: _showLyrics,
                    onToggleMode: (v) => setState(() => _showLyrics = v),
                  ),
                ),
              ],
            ),
    );
  }
}

/// Responsive Now Playing stage — dynamically adapts artwork, typography, and
/// transport button sizes to available height so phone landscape screens
/// (e.g., Galaxy A30 360dp height) have ZERO bottom overflow.
class _NowPlayingStage extends StatelessWidget {
  const _NowPlayingStage({
    required this.controller,
    required this.media,
  });

  final CarPlayController controller;
  final MediaNowPlaying media;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        final compact = h < 340;
        final artSize = (h * (compact ? 0.30 : 0.34)).clamp(76.0, 148.0);
        final playSize = compact ? 50.0 : 58.0;
        final skipSize = compact ? 42.0 : 48.0;
        final smallSize = compact ? 36.0 : 40.0;
        final gap = compact ? 6.0 : 11.0;

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Source Status Pill
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: media.primaryColor.withValues(alpha: 0.22),
                border: Border.all(
                  color: media.primaryColor.withValues(alpha: 0.50),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LiveEqualizerBars(
                    isPlaying: media.isPlaying,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      media.sourceLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: gap),

            // Responsive Album Cover
            AlbumArtwork(
              media: media,
              size: artSize,
              borderRadius: artSize * 0.16,
            ),
            SizedBox(height: gap),

            Text(
              media.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: compact ? 17 : 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              media.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: CarPlayText.subhead.copyWith(fontSize: compact ? 12 : 13),
            ),
            SizedBox(height: compact ? 4 : 8),

            // Seek Slider (isolated via playbackTick for smooth real-time progress)
            ValueListenableBuilder<int>(
              valueListenable: controller.playbackTick,
              builder: (context, _, _) {
                final live = controller.nowPlaying;
                final liveRatio = live.durationSec > 0
                    ? (live.elapsedSec / live.durationSec).clamp(0.0, 1.0)
                    : 0.0;
                return SizedBox(
                  height: 28,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 34,
                        child: Text(
                          CarPlayController.formatDuration(live.elapsedSec),
                          style: CarPlayText.caption.copyWith(
                            fontSize: 10,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value: liveRatio,
                          onChanged: controller.seekTrackRatio,
                        ),
                      ),
                      SizedBox(
                        width: 34,
                        child: Text(
                          CarPlayController.formatDuration(live.durationSec),
                          textAlign: TextAlign.right,
                          style: CarPlayText.caption.copyWith(
                            fontSize: 10,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            SizedBox(height: compact ? 4 : 8),

            // Responsive Spring Transport Controls
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _SmallGlassAction(
                    size: smallSize,
                    icon: CupertinoIcons.shuffle,
                    active: controller.shuffleEnabled,
                    onTap: controller.toggleShuffle,
                  ),
                  const SizedBox(width: 10),
                  GlassMotionButton(
                    onTap: controller.previousTrack,
                    borderRadius: 15,
                    child: Container(
                      width: skipSize,
                      height: skipSize,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(15),
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                      child: const Icon(CupertinoIcons.backward_fill, size: 19),
                    ),
                  ),
                  const SizedBox(width: 10),
                  GlassMotionButton(
                    onTap: controller.togglePlayPause,
                    borderRadius: playSize / 2,
                    child: Container(
                      width: playSize,
                      height: playSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: media.primaryColor.withValues(alpha: 0.55),
                            blurRadius: 20,
                          ),
                        ],
                      ),
                      child: Icon(
                        media.isPlaying
                            ? CupertinoIcons.pause_fill
                            : CupertinoIcons.play_fill,
                        size: compact ? 24 : 27,
                        color: Colors.black,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  GlassMotionButton(
                    onTap: controller.nextTrack,
                    borderRadius: 15,
                    child: Container(
                      width: skipSize,
                      height: skipSize,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(15),
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                      child: const Icon(CupertinoIcons.forward_fill, size: 19),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _SmallGlassAction(
                    size: smallSize,
                    icon: CupertinoIcons.repeat,
                    active: controller.repeatEnabled,
                    onTap: controller.toggleRepeat,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RightMediaPane extends StatelessWidget {
  const _RightMediaPane({
    required this.controller,
    required this.showLyrics,
    required this.onToggleMode,
  });

  final CarPlayController controller;
  final bool showLyrics;
  final ValueChanged<bool> onToggleMode;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top Liquid Glass Segmented Switch: Lirik Live | Antrean + MediaSession Status
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: Colors.black.withValues(alpha: 0.30),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _SegmentPill(
                        label: 'Lirik',
                        icon: CupertinoIcons.quote_bubble_fill,
                        selected: showLyrics,
                        onTap: () => onToggleMode(true),
                      ),
                    ),
                    Expanded(
                      child: _SegmentPill(
                        label: 'Antrean',
                        icon: CupertinoIcons.music_note_list,
                        selected: !showLyrics,
                        onTap: () => onToggleMode(false),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            GlassMotionButton(
              onTap: controller.openAndroidMediaPermissionSettings,
              borderRadius: 12,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: controller.androidMediaPermissionGranted
                      ? CarPlayColors.systemGreen.withValues(alpha: 0.22)
                      : CarPlayColors.systemBlue,
                  border: Border.all(
                    color: (controller.androidMediaPermissionGranted
                            ? CarPlayColors.systemGreen
                            : CarPlayColors.systemBlue)
                        .withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.waveform,
                      size: 13,
                      color: controller.androidMediaPermissionGranted
                          ? CarPlayColors.systemGreen
                          : Colors.white,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      controller.androidMediaPermissionGranted ? 'Aktif' : 'Izin',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Quick Sync Offset (-0.5s / 0.0s / +0.5s) & Version Switcher (saved per song!)
        if (showLyrics &&
            !controller.isLoadingLyrics &&
            controller.lyricsCandidates.isNotEmpty) ...[
          _LyricsSyncControlBar(controller: controller),
          const SizedBox(height: 6),
        ],

        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            switchInCurve: Curves.easeOutCubic,
            child: showLyrics
                ? FullscreenCenteredLyrics(
                    key: const ValueKey('lyrics-pane'),
                    controller: controller,
                  )
                : _PlaylistQueuePane(
                    key: const ValueKey('queue-pane'),
                    controller: controller,
                  ),
          ),
        ),
      ],
    );
  }
}

class _PlaylistQueuePane extends StatelessWidget {
  const _PlaylistQueuePane({super.key, required this.controller});

  final CarPlayController controller;

  @override
  Widget build(BuildContext context) {
    final media = controller.nowPlaying;
    final hasRealQueue = controller.nativeQueue.isNotEmpty;
    final isNativeActive = media.isNativeSession;

    // 1. REAL ANDROID PLAYER QUEUE (from MediaController.queue — tap to jump!)
    if (hasRealQueue) {
      final queue = controller.nativeQueue;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _QueueInfoBanner(
            icon: CupertinoIcons.music_note_list,
            color: CarPlayColors.spotifyGreen,
            text:
                'Antrean Asli (${media.sourceLabel}) — ketuk lagu untuk langsung memutar.',
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.separated(
              itemCount: queue.length,
              separatorBuilder: (_, _) => const SizedBox(height: 7),
              itemBuilder: (context, index) {
                final item = queue[index];
                final isCurrent = item.isCurrent ||
                    item.title.toLowerCase() == media.title.toLowerCase();
                return GlassMotionButton(
                  onTap: () => controller.skipToQueueItem(item.queueId),
                  borderRadius: 14,
                  scaleDown: 0.97,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: isCurrent
                          ? media.primaryColor.withValues(alpha: 0.24)
                          : Colors.white.withValues(alpha: 0.06),
                      border: Border.all(
                        color: isCurrent
                            ? media.primaryColor.withValues(alpha: 0.65)
                            : Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            color: isCurrent
                                ? media.primaryColor
                                : Colors.white.withValues(alpha: 0.10),
                          ),
                          child: Center(
                            child: isCurrent
                                ? LiveEqualizerBars(
                                    isPlaying: media.isPlaying,
                                    color: Colors.white,
                                  )
                                : Text(
                                    '${index + 1}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white70,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (item.artist.isNotEmpty)
                                Text(
                                  item.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: CarPlayText.caption,
                                ),
                            ],
                          ),
                        ),
                        Icon(
                          isCurrent
                              ? CupertinoIcons.volume_up
                              : CupertinoIcons.play_arrow_solid,
                          size: 14,
                          color: isCurrent ? Colors.white : Colors.white38,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    }

    // 2. REAL SESSION HISTORY (when native player like Spotify doesn't publish queue to Android)
    if (isNativeActive && controller.sessionHistory.isNotEmpty) {
      final history = controller.sessionHistory;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _QueueInfoBanner(
            icon: CupertinoIcons.clock_fill,
            color: CarPlayColors.systemCyan,
            text:
                '${media.sourceLabel} tidak membagikan antrean berikutnya ke Android. Menampilkan riwayat putar asli sesi ini.',
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.separated(
              itemCount: history.length,
              separatorBuilder: (_, _) => const SizedBox(height: 7),
              itemBuilder: (context, index) {
                final item = history[index];
                final isCurrent = index == 0;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: isCurrent
                        ? media.primaryColor.withValues(alpha: 0.24)
                        : Colors.white.withValues(alpha: 0.06),
                    border: Border.all(
                      color: isCurrent
                          ? media.primaryColor.withValues(alpha: 0.65)
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          color: isCurrent
                              ? media.primaryColor
                              : Colors.white.withValues(alpha: 0.10),
                        ),
                        child: Center(
                          child: isCurrent
                              ? LiveEqualizerBars(
                                  isPlaying: media.isPlaying,
                                  color: Colors.white,
                                )
                              : const Icon(
                                  CupertinoIcons.music_note,
                                  size: 15,
                                  color: Colors.white60,
                                ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              item.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: CarPlayText.caption,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        isCurrent ? 'Diputar' : 'Baru saja',
                        style: CarPlayText.caption.copyWith(
                          color: isCurrent
                              ? CarPlayColors.systemMint
                              : Colors.white38,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      );
    }

    // 3. DEMO PLAYLIST FALLBACK (when no Android player is running)
    final activeTitle = media.title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _QueueInfoBanner(
          icon: CupertinoIcons.checkmark_shield_fill,
          color: CarPlayColors.spotifyGreen,
          text:
              'Putar lagu di aplikasi musik HP agar antrean asli otomatis muncul di sini.',
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.separated(
            itemCount: CarPlayController.demoTracks.length,
            separatorBuilder: (_, _) => const SizedBox(height: 7),
            itemBuilder: (context, index) {
              final tr = CarPlayController.demoTracks[index];
              final isCurrent = !isNativeActive && activeTitle == tr.title;
              return GlassMotionButton(
                onTap: () => controller.selectDemoTrack(index),
                borderRadius: 14,
                scaleDown: 0.97,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: isCurrent
                        ? tr.primaryColor.withValues(alpha: 0.24)
                        : Colors.white.withValues(alpha: 0.06),
                    border: Border.all(
                      color: isCurrent
                          ? tr.primaryColor.withValues(alpha: 0.65)
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          gradient: LinearGradient(
                            colors: [tr.primaryColor, tr.secondaryColor],
                          ),
                        ),
                        child: Center(
                          child: Text(
                            tr.monogram,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              tr.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: CarPlayText.caption,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        CarPlayController.formatDuration(tr.durationSec),
                        style: CarPlayText.caption.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _LyricsSyncControlBar extends StatelessWidget {
  const _LyricsSyncControlBar({required this.controller});

  final CarPlayController controller;

  @override
  Widget build(BuildContext context) {
    final offsetSec = controller.lyricOffsetMs / 1000.0;
    final offsetLabel = offsetSec == 0
        ? '0.0s'
        : '${offsetSec > 0 ? '+' : ''}${offsetSec.toStringAsFixed(1)}s';
    final totalVersions = controller.lyricsCandidates.length;
    final activeCand = controller.activeLyricsCandidate;

    return Row(
      children: [
        _SyncMiniButton(
          label: '-0.5s',
          onTap: () => controller.adjustLyricOffsetMs(-500),
        ),
        const SizedBox(width: 5),
        GlassMotionButton(
          onTap: controller.resetLyricOffset,
          borderRadius: 9,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              color: offsetSec != 0
                  ? CarPlayColors.systemBlue.withValues(alpha: 0.25)
                  : Colors.white.withValues(alpha: 0.07),
              border: Border.all(
                color: offsetSec != 0
                    ? CarPlayColors.systemBlue.withValues(alpha: 0.60)
                    : Colors.white.withValues(alpha: 0.12),
              ),
            ),
            child: Text(
              offsetLabel,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(width: 5),
        _SyncMiniButton(
          label: '+0.5s',
          onTap: () => controller.adjustLyricOffsetMs(500),
        ),
        const Spacer(),
        if (totalVersions > 1 && activeCand != null)
          GlassMotionButton(
            onTap: controller.cycleLyricsCandidate,
            borderRadius: 9,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                color: Colors.white.withValues(alpha: 0.10),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.16),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    CupertinoIcons.arrow_2_circlepath,
                    size: 11,
                    color: CarPlayColors.systemCyan,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'V${controller.selectedLyricsIndex + 1}/$totalVersions • ${activeCand.shortDuration}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SyncMiniButton extends StatelessWidget {
  const _SyncMiniButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 9,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: Colors.white.withValues(alpha: 0.09),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _QueueInfoBanner extends StatelessWidget {
  const _QueueInfoBanner({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: Colors.white.withValues(alpha: 0.06),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 10.5, color: Colors.white70),
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentPill extends StatelessWidget {
  const _SegmentPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 11,
      scaleDown: 0.96,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          color: selected
              ? Colors.white.withValues(alpha: 0.18)
              : Colors.transparent,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 13,
                color: selected ? Colors.white : Colors.white60,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.white : Colors.white60,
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

class _SmallGlassAction extends StatelessWidget {
  const _SmallGlassAction({
    required this.size,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final double size;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 13,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          color: active
              ? CarPlayColors.spotifyGreen.withValues(alpha: 0.24)
              : Colors.white.withValues(alpha: 0.08),
        ),
        child: Icon(
          icon,
          size: 16,
          color: active ? CarPlayColors.spotifyGreen : Colors.white70,
        ),
      ),
    );
  }
}
