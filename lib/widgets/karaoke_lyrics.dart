import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../state/carplay_controller.dart';
import '../theme/carplay_theme.dart';

/// Apple Music Sing-style progressive per-character / per-word glowing lyric text.
/// Smoothly illuminates characters from dim translucent white to radiant white
/// as [progress] moves from 0.0 to 1.0, while wrapping cleanly across multiple lines
/// (never cutting off long Indonesian/Javanese verses with "...").
class KaraokeLyricText extends StatelessWidget {
  const KaraokeLyricText({
    super.key,
    required this.text,
    required this.progress,
    required this.fontSize,
    this.textAlign = TextAlign.center,
    this.maxLines,
    this.accentGlow = Colors.white,
    this.fontWeight = FontWeight.w800,
    this.dimOpacity = 0.34,
  });

  final String text;
  final double progress;
  final double fontSize;
  final TextAlign textAlign;
  final int? maxLines;
  final Color accentGlow;
  final FontWeight fontWeight;
  final double dimOpacity;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();

    final chars = text.characters.toList();
    final total = chars.length;
    final p = progress.clamp(0.0, 1.0);
    // Soft leading feather of ~2.5 characters so illumination glides liquid-smooth
    final cursor = p * (total + 2.5);

    final baseStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: 1.28,
      letterSpacing: -0.25,
    );

    final List<TextSpan> spans = [];
    final fullLitCount = (cursor - 2.5).floor().clamp(0, total);
    final trailingStart = cursor.ceil().clamp(0, total);

    // 1. Fully illuminated prefix (single TextSpan for fast layout)
    if (fullLitCount > 0) {
      spans.add(
        TextSpan(
          text: chars.sublist(0, fullLitCount).join(),
          style: baseStyle.copyWith(
            color: Colors.white,
            shadows: [
              Shadow(
                color: accentGlow.withValues(alpha: 0.45),
                blurRadius: 10,
              ),
            ],
          ),
        ),
      );
    }

    // 2. Smooth feather edge (2-3 characters smoothly transitioning brightness)
    for (int i = fullLitCount; i < trailingStart; i++) {
      final charPos = i.toDouble();
      final t = ((cursor - charPos) / 2.5).clamp(0.0, 1.0);
      final alpha = dimOpacity + (1.0 - dimOpacity) * t;
      spans.add(
        TextSpan(
          text: chars[i],
          style: baseStyle.copyWith(
            color: Colors.white.withValues(alpha: alpha),
            shadows: t > 0.55
                ? [
                    Shadow(
                      color: accentGlow.withValues(alpha: 0.35 * t),
                      blurRadius: 8,
                    ),
                  ]
                : null,
          ),
        ),
      );
    }

    // 3. Remaining un-sung suffix (single TextSpan)
    if (trailingStart < total) {
      spans.add(
        TextSpan(
          text: chars.sublist(trailingStart).join(),
          style: baseStyle.copyWith(
            color: Colors.white.withValues(alpha: dimOpacity),
          ),
        ),
      );
    }

    return Text.rich(
      TextSpan(children: spans),
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: maxLines != null ? TextOverflow.fade : TextOverflow.visible,
      softWrap: true,
    );
  }
}

/// Frameless Dashboard Rolling Lyrics widget (NO dark box!).
/// - Portrait / tall card: 3-tier rolling stack (dimmed top previous line,
///   radiant karaoke-sweeping center active line wrapped up to 2 lines,
///   dimmed bottom next line) rolling upward smoothly as each verse finishes.
/// - Landscape / compact card: clean frameless active line wrapped cleanly up to
///   2 lines with karaoke word/letter sweep and upward rolling animation.
class DashboardRollingLyrics extends StatelessWidget {
  const DashboardRollingLyrics({
    super.key,
    required this.controller,
    required this.showThreeTier,
  });

  final CarPlayController controller;
  final bool showThreeTier;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: controller.playbackTick,
      builder: (context, _, _) => _buildRollingLyrics(context),
    );
  }

  Widget _buildRollingLyrics(BuildContext context) {
    final prevLine = controller.previousLyricLine;
    final currLine = controller.currentLyricLine;
    final nextLine = controller.nextLyricLine;
    final idx = controller.activeLyricIndex;
    final progress = controller.activeLyricProgress;
    final accent = controller.nowPlaying.primaryColor;

    if (controller.isLoadingLyrics) {
      return const Center(
        child: Text(
          'Mencari lirik sinkron...',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Colors.white54,
          ),
        ),
      );
    }

    if (currLine == null) {
      return Center(
        child: Text(
          'Lirik otomatis muncul saat lagu diputar',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: Colors.white.withValues(alpha: 0.36),
          ),
        ),
      );
    }

    // Smooth upward rolling transition (incoming slides UP from bottom,
    // finished verse rolls UP & fades out!)
    final Widget rollingContent = AnimatedSwitcher(
      duration: const Duration(milliseconds: 420),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.center,
          children: [
            ...previousChildren,
            ?currentChild,
          ],
        );
      },
      transitionBuilder: (child, animation) {
        final isIncoming = child.key == ValueKey('dash-lyric-$idx-$currLine');
        final offsetTween = isIncoming
            ? Tween<Offset>(
                begin: const Offset(0, 0.42),
                end: Offset.zero,
              )
            : Tween<Offset>(
                begin: const Offset(0, -0.42),
                end: Offset.zero,
              );
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: offsetTween.animate(animation),
            child: child,
          ),
        );
      },
      child: showThreeTier
          ? Column(
              key: ValueKey('dash-lyric-$idx-$currLine'),
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Top dimmed previous line
                if (prevLine != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      prevLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.30),
                      ),
                    ),
                  ),

                // Center active line: wraps cleanly up to 2 lines with per-character sweep!
                KaraokeLyricText(
                  text: currLine,
                  progress: progress,
                  fontSize: 14,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  accentGlow: accent,
                ),

                // Bottom dimmed next line
                if (nextLine != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      nextLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.34),
                      ),
                    ),
                  ),
              ],
            )
          // Landscape / compact: clean 2-line wrapping active verse with karaoke sweep
          : Center(
              key: ValueKey('dash-lyric-$idx-$currLine'),
              child: KaraokeLyricText(
                text: currLine,
                progress: progress,
                fontSize: 13,
                maxLines: 2,
                textAlign: TextAlign.center,
                accentGlow: accent,
              ),
            ),
    );

    // Soft top & bottom gradient feather so rolling lines emerge & dissolve like Apple Music
    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.16, 0.84, 1.0],
        colors: [
          Colors.transparent,
          Colors.white,
          Colors.white,
          Colors.transparent,
        ],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: ClipRect(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: rollingContent,
        ),
      ),
    );
  }
}

/// Apple Music-style Fullscreen Auto-Centering Synced Lyrics panel!
/// - Frameless (no hard box), soft top/bottom fade mask.
/// - Uses [Scrollable.ensureVisible] with `alignment: 0.5` + generous top/bottom
///   padding so EVERY verse (including first & last, and multi-line wrapped verses)
///   smoothly rolls dead-center into view — never jumping back to the top!
/// - Active line glows with live per-character karaoke sweep; tap any line to seek.
class FullscreenCenteredLyrics extends StatefulWidget {
  const FullscreenCenteredLyrics({super.key, required this.controller});

  final CarPlayController controller;

  @override
  State<FullscreenCenteredLyrics> createState() =>
      _FullscreenCenteredLyricsState();
}

class _FullscreenCenteredLyricsState extends State<FullscreenCenteredLyrics> {
  final ScrollController _scrollController = ScrollController();
  List<GlobalKey> _lineKeys = [];
  String _boundTrackKey = '';
  int _lastCenteredIdx = -99;
  DateTime _userScrollUntil = DateTime.fromMillisecondsSinceEpoch(0);

  void _ensureKeysMatch() {
    final c = widget.controller;
    final res = c.currentLyrics;
    final candId = c.activeLyricsCandidate?.id ?? 0;
    final trackKey = '${c.nowPlaying.title}|$candId|${res?.lines.length ?? 0}';
    if (_boundTrackKey != trackKey) {
      _boundTrackKey = trackKey;
      _lineKeys = List.generate(res?.lines.length ?? 0, (_) => GlobalKey());
      _lastCenteredIdx = -99;
    }
  }

  @override
  void initState() {
    super.initState();
    _ensureKeysMatch();
    widget.controller.playbackTick.addListener(_onPlaybackTick);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollActiveLineToCenter(force: true, immediate: true);
    });
  }

  void _onPlaybackTick() {
    if (!mounted) return;
    _ensureKeysMatch();
    _scrollActiveLineToCenter();
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant FullscreenCenteredLyrics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.playbackTick.removeListener(_onPlaybackTick);
      widget.controller.playbackTick.addListener(_onPlaybackTick);
    }
    _ensureKeysMatch();
    _scrollActiveLineToCenter();
  }

  void _scrollActiveLineToCenter({
    bool force = false,
    bool immediate = false,
  }) {
    final res = widget.controller.currentLyrics;
    if (res == null || !res.isSynced || _lineKeys.isEmpty) return;

    final idx = widget.controller.activeLyricIndex;
    if (idx < 0 || idx >= _lineKeys.length) return;
    if (!force && idx == _lastCenteredIdx) return;

    // Respect manual user scrolling briefly before resuming auto-centering
    if (!force && DateTime.now().isBefore(_userScrollUntil)) return;

    _lastCenteredIdx = idx;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _lineKeys[idx].currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.5,
        duration: immediate
            ? const Duration(milliseconds: 220)
            : const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    widget.controller.playbackTick.removeListener(_onPlaybackTick);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ensureKeysMatch();
    final c = widget.controller;
    final res = c.currentLyrics;

    if (c.isLoadingLyrics) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(height: 10),
            Text(
              'Mencari lirik "${c.nowPlaying.title}"...',
              textAlign: TextAlign.center,
              style: CarPlayText.subhead,
            ),
          ],
        ),
      );
    }

    if (res == null || res.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              CupertinoIcons.music_note,
              size: 28,
              color: Colors.white38,
            ),
            const SizedBox(height: 8),
            Text(
              'Lirik "${c.nowPlaying.title}" belum tersedia',
              textAlign: TextAlign.center,
              style: CarPlayText.subhead,
            ),
            const SizedBox(height: 4),
            const Text(
              'Putar lagu dari Spotify / YT Music / MP3 agar lirik sinkron otomatis muncul.',
              textAlign: TextAlign.center,
              style: CarPlayText.caption,
            ),
          ],
        ),
      );
    }

    final activeIdx = c.activeLyricIndex;
    final progress = c.activeLyricProgress;
    final accent = c.nowPlaying.primaryColor;

    return LayoutBuilder(
      builder: (context, constraints) {
        final padY = (constraints.maxHeight * 0.38).clamp(40.0, 160.0);

        return NotificationListener<UserScrollNotification>(
          onNotification: (notification) {
            if (notification.direction != ScrollDirection.idle) {
              _userScrollUntil =
                  DateTime.now().add(const Duration(seconds: 4));
            }
            return false;
          },
          child: ShaderMask(
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.0, 0.16, 0.84, 1.0],
              colors: [
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent,
              ],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: SingleChildScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: padY),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: List.generate(res.lines.length, (index) {
                  final line = res.lines[index];
                  final isActive = res.isSynced && index == activeIdx;
                  final isNear = res.isSynced &&
                      activeIdx >= 0 &&
                      (index - activeIdx).abs() == 1;

                  return GestureDetector(
                    key: _lineKeys[index],
                    onTap: res.isSynced
                        ? () {
                            _userScrollUntil =
                                DateTime.fromMillisecondsSinceEpoch(0);
                            c.seekToMs(line.timestampMs);
                            _scrollActiveLineToCenter(force: true);
                          }
                        : null,
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedPadding(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      padding: EdgeInsets.symmetric(
                        vertical: isActive ? 10 : 7,
                        horizontal: 6,
                      ),
                      child: AnimatedScale(
                        scale: isActive ? 1.0 : 0.94,
                        alignment: Alignment.centerLeft,
                        duration: const Duration(milliseconds: 320),
                        curve: Curves.easeOutCubic,
                        child: isActive
                            ? KaraokeLyricText(
                                text: line.text,
                                progress: progress,
                                fontSize: 18.5,
                                textAlign: TextAlign.left,
                                accentGlow: accent,
                              )
                            : Text(
                                line.text,
                                textAlign: TextAlign.left,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  height: 1.32,
                                  letterSpacing: -0.15,
                                  color: Colors.white.withValues(
                                    alpha: isNear ? 0.44 : 0.24,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        );
      },
    );
  }
}
