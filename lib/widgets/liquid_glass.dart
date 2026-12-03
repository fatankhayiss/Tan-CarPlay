import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/carplay_theme.dart';

/// Authentic Apple Liquid Glass surface with:
/// - Selective real-time BackdropFilter (automatically skipped over live map layers
///   or in Smooth 60fps mode so ~2020 mid-range Android GPUs stay cool and fluid).
/// - Multi-stop refractive top-left specular rim lighting.
/// - Subtle inner glass sheen & elevation shadow.
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = 26,
    this.padding,
    this.tintColor = const Color(0xFF161A24),
    this.opacity = 0.52,
    this.blurSigma = 22,
    this.quality = GlassQuality.liquid,
    this.avoidLiveBlur = false,
    this.accentGlow,
    this.borderIntensity = 1.0,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color tintColor;
  final double opacity;
  final double blurSigma;
  final GlassQuality quality;
  final bool avoidLiveBlur;
  final Color? accentGlow;
  final double borderIntensity;

  @override
  Widget build(BuildContext context) {
    final bool useBlur =
        quality == GlassQuality.liquid && !avoidLiveBlur && blurSigma > 0;
    final double effectiveSigma = math.min(blurSigma, 12.0);
    final double effectiveOpacity =
        useBlur ? opacity : (opacity + 0.24).clamp(0.0, 0.88);
    final radius = BorderRadius.circular(borderRadius);

    Widget surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(tintColor, Colors.white, 0.10)!
                .withValues(alpha: effectiveOpacity),
            tintColor.withValues(alpha: (effectiveOpacity + 0.08).clamp(0, 0.94)),
            if (accentGlow != null)
              Color.lerp(tintColor, accentGlow, 0.16)!
                  .withValues(alpha: (effectiveOpacity + 0.05).clamp(0, 0.92))
            else
              tintColor.withValues(alpha: (effectiveOpacity + 0.12).clamp(0, 0.95)),
          ],
        ),
      ),
      child: child,
    );

    if (useBlur) {
      surface = BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: effectiveSigma,
          sigmaY: effectiveSigma,
        ),
        child: surface,
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 16,
            offset: const Offset(0, 8),
            spreadRadius: -3,
          ),
          if (accentGlow != null)
            BoxShadow(
              color: accentGlow!.withValues(alpha: 0.14),
              blurRadius: 18,
              spreadRadius: -6,
            ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            surface,
            // Specular Liquid Glass Rim & Top Refractive Sheen
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _LiquidGlassRimPainter(
                    borderRadius: borderRadius,
                    accentGlow: accentGlow,
                    intensity: borderIntensity,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiquidGlassRimPainter extends CustomPainter {
  _LiquidGlassRimPainter({
    required this.borderRadius,
    required this.accentGlow,
    required this.intensity,
  });

  final double borderRadius;
  final Color? accentGlow;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.6),
      Radius.circular(math.max(0, borderRadius - 0.6)),
    );

    // 1. Subtle top inner glass specular highlight
    final sheenRect = Rect.fromLTWH(0, 0, size.width, size.height * 0.42);
    final sheenPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.10 * intensity),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(sheenRect);
    canvas.drawRRect(rrect, sheenPaint);

    // 2. Refractive diagonal specular border (bright top-left & subtle bottom-right)
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.32, 0.68, 1.0],
        colors: [
          Colors.white.withValues(alpha: 0.42 * intensity),
          Colors.white.withValues(alpha: 0.12 * intensity),
          (accentGlow ?? Colors.white).withValues(alpha: 0.08 * intensity),
          Colors.white.withValues(alpha: 0.24 * intensity),
        ],
      ).createShader(rect);

    canvas.drawRRect(rrect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassRimPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius ||
        oldDelegate.accentGlow != accentGlow ||
        oldDelegate.intensity != intensity;
  }
}

/// Tactile Apple Glass Motion button with spring-like squish, specular press flash,
/// and subtle haptic feedback.
class GlassMotionButton extends StatefulWidget {
  const GlassMotionButton({
    super.key,
    required this.child,
    required this.onTap,
    this.borderRadius = 18,
    this.scaleDown = 0.93,
    this.enableSpecularFlash = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double borderRadius;
  final double scaleDown;
  final bool enableSpecularFlash;

  @override
  State<GlassMotionButton> createState() => _GlassMotionButtonState();
}

class _GlassMotionButtonState extends State<GlassMotionButton> {
  bool _pressed = false;

  void _handleDown(TapDownDetails _) {
    if (widget.onTap == null) return;
    setState(() => _pressed = true);
    HapticFeedback.lightImpact();
  }

  void _handleUp([TapUpDetails? _]) {
    if (!_pressed) return;
    setState(() => _pressed = false);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _handleDown,
      onTapUp: _handleUp,
      onTapCancel: _handleUp,
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? widget.scaleDown : 1.0,
        duration: Duration(milliseconds: _pressed ? 90 : 280),
        curve: _pressed ? Curves.easeOutCubic : Curves.elasticOut,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            if (widget.enableSpecularFlash)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _pressed ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 120),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(widget.borderRadius),
                        gradient: RadialGradient(
                          center: Alignment.topCenter,
                          radius: 1.2,
                          colors: [
                            Colors.white.withValues(alpha: 0.24),
                            Colors.white.withValues(alpha: 0.04),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Iconic Apple CarPlay rounded-squircle app icon with glass glaze.
class CarPlaySquircleIcon extends StatelessWidget {
  const CarPlaySquircleIcon({
    super.key,
    required this.icon,
    required this.gradientColors,
    this.size = 48,
    this.iconSize = 23,
    this.iconColor = Colors.white,
    this.isActive = false,
  });

  final IconData icon;
  final List<Color> gradientColors;
  final double size;
  final double iconSize;
  final Color iconColor;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.26;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradientColors,
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: isActive ? 0.65 : 0.25),
          width: isActive ? 1.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: gradientColors.first.withValues(alpha: isActive ? 0.50 : 0.24),
            blurRadius: isActive ? 18 : 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Top specular glaze
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: size * 0.46,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(radius),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.30),
                    Colors.white.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          Icon(icon, size: iconSize, color: iconColor),
        ],
      ),
    );
  }
}

/// GPU-zero-idle static Liquid Mesh Wallpaper behind CarPlay cards.
/// Cached inside a RepaintBoundary and only repaints when album colors or
/// wallpaper preset change — eliminating 60fps full-screen blur invalidations
/// on mid-range Android GPUs (e.g. Mali-G71 MP2).
class AmbientCarPlayWallpaper extends StatelessWidget {
  const AmbientCarPlayWallpaper({
    super.key,
    required this.primaryAccent,
    required this.secondaryAccent,
    required this.preset,
    this.animate = false,
  });

  final Color primaryAccent;
  final Color secondaryAccent;
  final WallpaperPreset preset;
  final bool animate;

  (Color, Color, Color) _resolvePalette() {
    switch (preset) {
      case WallpaperPreset.dynamicAlbum:
        return (
          primaryAccent,
          secondaryAccent,
          const Color(0xFF0A84FF),
        );
      case WallpaperPreset.midnightOcean:
        return (
          const Color(0xFF0A84FF),
          const Color(0xFF1D4ED8),
          const Color(0xFF06B6D4),
        );
      case WallpaperPreset.auroraGlass:
        return (
          const Color(0xFF10B981),
          const Color(0xFF6366F1),
          const Color(0xFF38BDF8),
        );
      case WallpaperPreset.sunsetDrive:
        return (
          const Color(0xFFF43F5E),
          const Color(0xFF7C3AED),
          const Color(0xFFF59E0B),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final (c1, c2, c3) = _resolvePalette();
    return RepaintBoundary(
      child: CustomPaint(
        isComplex: true,
        willChange: false,
        painter: _LiquidMeshPainter(
          progress: 0.18,
          color1: c1,
          color2: c2,
          color3: c3,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _LiquidMeshPainter extends CustomPainter {
  _LiquidMeshPainter({
    required this.progress,
    required this.color1,
    required this.color2,
    required this.color3,
  });

  final double progress;
  final Color color1;
  final Color color2;
  final Color color3;

  @override
  void paint(Canvas canvas, Size size) {
    // Deep OLED obsidian base
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF05070C),
    );

    final angle = progress * math.pi * 2;

    void drawOrb(Offset center, double radius, Color color, double alpha) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.35),
            Colors.transparent,
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    final maxDim = math.max(size.width, size.height);
    drawOrb(
      Offset(
        size.width * (0.20 + 0.08 * math.sin(angle)),
        size.height * (0.22 + 0.09 * math.cos(angle)),
      ),
      maxDim * 0.52,
      color1,
      0.34,
    );
    drawOrb(
      Offset(
        size.width * (0.82 + 0.07 * math.cos(angle * 0.9)),
        size.height * (0.76 + 0.08 * math.sin(angle * 0.9)),
      ),
      maxDim * 0.56,
      color2,
      0.30,
    );
    drawOrb(
      Offset(
        size.width * (0.62 + 0.10 * math.sin(angle + 1.8)),
        size.height * (0.24 + 0.07 * math.cos(angle + 1.8)),
      ),
      maxDim * 0.42,
      color3,
      0.20,
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidMeshPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color1 != color1 ||
        oldDelegate.color2 != color2 ||
        oldDelegate.color3 != color3;
  }
}
