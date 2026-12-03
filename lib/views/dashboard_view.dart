import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/carplay_controller.dart';
import '../theme/carplay_theme.dart';
import '../widgets/album_artwork.dart';
import '../widgets/karaoke_lyrics.dart';
import '../widgets/liquid_glass.dart';

/// Right-hand (landscape) or bottom (portrait) Dashboard Telemetry & Media pane.
/// Paired with the persistent morphing Map card in [main.dart] so switching
/// Dashboard <-> Maps smoothly glides these cards away while the live 3D map
/// expands to 100% fullscreen with zero flicker.
class DashboardSidePane extends StatelessWidget {
  const DashboardSidePane({
    super.key,
    required this.controller,
    required this.isLandscape,
  });

  final CarPlayController controller;
  final bool isLandscape;

  @override
  Widget build(BuildContext context) {
    if (isLandscape) {
      return Column(
        children: [
          Expanded(
            flex: 46,
            child: Row(
              children: [
                Expanded(child: _SpeedometerCard(controller: controller)),
                const SizedBox(width: 10),
                Expanded(child: _WeatherCard(controller: controller)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            flex: 54,
            child: _DashboardMediaCard(controller: controller),
          ),
        ],
      );
    }

    return Column(
      children: [
        SizedBox(
          height: 98,
          child: Row(
            children: [
              Expanded(child: _SpeedometerCard(controller: controller)),
              const SizedBox(width: 10),
              Expanded(child: _WeatherCard(controller: controller)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _DashboardMediaCard(controller: controller),
        ),
      ],
    );
  }
}

class _SpeedometerCard extends StatelessWidget {
  const _SpeedometerCard({required this.controller});

  final CarPlayController controller;

  @override
  Widget build(BuildContext context) {
    final speed = controller.speedKmh.round();
    final isFast = speed >= 80;
    final accent =
        isFast ? CarPlayColors.systemOrange : CarPlayColors.systemCyan;

    return GlassMotionButton(
      onTap: controller.toggleSimulation,
      borderRadius: 26,
      scaleDown: 0.97,
      child: LiquidGlassSurface(
        quality: controller.glassQuality,
        avoidLiveBlur: true,
        borderRadius: 26,
        opacity: 0.56,
        accentGlow: controller.simActive ? accent : null,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'KECEPATAN',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CarPlayText.caption.copyWith(letterSpacing: 0.6),
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: (controller.simActive
                            ? CarPlayColors.systemRed
                            : CarPlayColors.systemBlue)
                        .withValues(alpha: 0.24),
                  ),
                  child: Text(
                    controller.simActive ? 'ON' : 'SIM',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: controller.simActive
                          ? CarPlayColors.systemRed
                          : CarPlayColors.systemCyan,
                    ),
                  ),
                ),
              ],
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '$speed',
                        style: CarPlayText.tabularHero.copyWith(fontSize: 40),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'km/h',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Trip ${controller.tripKm.toStringAsFixed(1)} km',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CarPlayText.caption,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  'Max ${controller.maxSpeedKmh.round()}',
                  style: CarPlayText.caption.copyWith(color: Colors.white70),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WeatherCard extends StatelessWidget {
  const _WeatherCard({required this.controller});

  final CarPlayController controller;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      quality: controller.glassQuality,
      avoidLiveBlur: true,
      borderRadius: 26,
      opacity: 0.56,
      accentGlow: CarPlayColors.systemBlue,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  controller.weatherCity,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white70,
                  ),
                ),
              ),
              Icon(
                controller.weatherIcon,
                size: 18,
                color: CarPlayColors.systemYellow,
              ),
            ],
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${controller.weatherTempC}°',
                  style: CarPlayText.tabularHero.copyWith(fontSize: 40),
                ),
              ),
            ),
          ),
          Text(
            controller.weatherCondition,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: CarPlayColors.systemCyan,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardMediaCard extends StatelessWidget {
  const _DashboardMediaCard({required this.controller});

  final CarPlayController controller;

  @override
  Widget build(BuildContext context) {
    final media = controller.nowPlaying;

    return LiquidGlassSurface(
      quality: controller.glassQuality,
      avoidLiveBlur: true,
      borderRadius: 26,
      opacity: 0.60,
      accentGlow: media.primaryColor,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showLyricsStrip = constraints.maxHeight >= 146;
          final showThreeTier = constraints.maxHeight >= 198;

          return Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                onTap: () => controller.switchTab(CarPlayTab.media),
                behavior: HitTestBehavior.opaque,
                child: Row(
                  children: [
                    AlbumArtwork(media: media, size: 46, borderRadius: 13),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: media.isPlaying
                                      ? (media.isNativeSession
                                          ? CarPlayColors.spotifyGreen
                                          : CarPlayColors.systemCyan)
                                      : Colors.white38,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  media.sourceLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white.withValues(alpha: 0.72),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            media.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          Text(
                            media.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: CarPlayText.subhead,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Frameless Apple Music-style Rolling Lyrics (no box, 2-line wrap + karaoke sweep!)
              if (showLyricsStrip)
                Expanded(
                  child: GestureDetector(
                    onTap: () => controller.switchTab(CarPlayTab.media),
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: DashboardRollingLyrics(
                        controller: controller,
                        showThreeTier: showThreeTier,
                      ),
                    ),
                  ),
                ),

              ValueListenableBuilder<int>(
                valueListenable: controller.playbackTick,
                builder: (context, _, _) {
                  final live = controller.nowPlaying;
                  final liveRatio = live.durationSec > 0
                      ? (live.elapsedSec / live.durationSec).clamp(0.0, 1.0)
                      : 0.0;
                  return Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: liveRatio,
                          minHeight: 4.0,
                          backgroundColor: Colors.white.withValues(alpha: 0.16),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white.withValues(alpha: 0.92),
                          ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            CarPlayController.formatDuration(live.elapsedSec),
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: Colors.white60,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            CarPlayController.formatDuration(live.durationSec),
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: Colors.white60,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: GlassMotionButton(
                      onTap: controller.previousTrack,
                      borderRadius: 14,
                      child: Container(
                        height: 38,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                        child:
                            const Icon(CupertinoIcons.backward_fill, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: GlassMotionButton(
                      onTap: controller.togglePlayPause,
                      borderRadius: 14,
                      child: Container(
                        height: 38,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: Colors.white,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.white.withValues(alpha: 0.25),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                        child: Icon(
                          media.isPlaying
                              ? CupertinoIcons.pause_fill
                              : CupertinoIcons.play_fill,
                          size: 20,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GlassMotionButton(
                      onTap: controller.nextTrack,
                      borderRadius: 14,
                      child: Container(
                        height: 38,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                        child:
                            const Icon(CupertinoIcons.forward_fill, size: 18),
                      ),
                    ),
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
