import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/carplay_controller.dart';
import '../theme/carplay_theme.dart';
import '../widgets/liquid_glass.dart';

class _CarPlayAppEntry {
  const _CarPlayAppEntry({
    required this.label,
    required this.icon,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onTap;
}

class AppsSettingsView extends StatelessWidget {
  const AppsSettingsView({
    super.key,
    required this.controller,
    required this.isLandscape,
  });

  final CarPlayController controller;
  final bool isLandscape;

  @override
  Widget build(BuildContext context) {
    final c = controller;

    // Add more entries here in the future:
    // - <= 8 items (2 rows): grid stays 100% sticky (non-scrollable)
    // - > 8 items (3+ rows): automatically enables smooth 1-row snap scrolling!
    final apps = <_CarPlayAppEntry>[
      _CarPlayAppEntry(
        label: 'Dashboard',
        icon: CupertinoIcons.rectangle_grid_2x2_fill,
        colors: const [Color(0xFF38BDF8), Color(0xFF0A84FF)],
        onTap: () => c.switchTab(CarPlayTab.dashboard),
      ),
      _CarPlayAppEntry(
        label: 'Peta',
        icon: CupertinoIcons.location_fill,
        colors: const [Color(0xFF34D399), Color(0xFF059669)],
        onTap: () => c.switchTab(CarPlayTab.maps),
      ),
      _CarPlayAppEntry(
        label: 'Musik',
        icon: CupertinoIcons.music_note_2,
        colors: const [Color(0xFF1ED760), Color(0xFF15803D)],
        onTap: () => c.switchTab(CarPlayTab.media),
      ),
      _CarPlayAppEntry(
        label: 'Telepon',
        icon: CupertinoIcons.phone_fill,
        colors: const [Color(0xFF30D158), Color(0xFF047857)],
        onTap: () => c.switchTab(CarPlayTab.phone),
      ),
      _CarPlayAppEntry(
        label: 'WhatsApp',
        icon: CupertinoIcons.chat_bubble_2_fill,
        colors: const [Color(0xFF25D366), Color(0xFF128C7E)],
        onTap: () => c.switchTab(CarPlayTab.whatsapp),
      ),
      _CarPlayAppEntry(
        label: 'YouTube',
        icon: CupertinoIcons.play_rectangle_fill,
        colors: const [Color(0xFFFF2D55), Color(0xFFB91C1C)],
        onTap: () => c.switchTab(CarPlayTab.youtube),
      ),
      _CarPlayAppEntry(
        label: c.simActive ? 'Stop Sim' : 'Simulasi',
        icon: CupertinoIcons.speedometer,
        colors: const [Color(0xFFFBBF24), Color(0xFFD97706)],
        onTap: c.toggleSimulation,
      ),
      _CarPlayAppEntry(
        label: c.darkMap ? 'Peta Terang' : 'Peta Gelap',
        icon: c.darkMap
            ? CupertinoIcons.sun_max_fill
            : CupertinoIcons.moon_stars_fill,
        colors: const [Color(0xFF818CF8), Color(0xFF4338CA)],
        onTap: c.toggleDarkMap,
      ),
      _CarPlayAppEntry(
        label: 'MediaSession',
        icon: CupertinoIcons.waveform,
        colors: const [Color(0xFF2DD4BF), Color(0xFF0F766E)],
        onTap: c.openAndroidMediaPermissionSettings,
      ),
      _CarPlayAppEntry(
        label: 'Reset Trip',
        icon: CupertinoIcons.refresh_thick,
        colors: const [Color(0xFF71717A), Color(0xFF3F3F46)],
        onTap: c.resetTrip,
      ),
    ];

    final appGrid = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Aplikasi CarPlay', style: CarPlayText.title),
        SizedBox(height: isLandscape ? 8 : 12),
        Expanded(
          child: _StickyRowSnapAppGrid(
            apps: apps,
            visibleRows: isLandscape ? 3 : 2,
          ),
        ),
      ],
    );

    final settingsPane = SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Liquid Glass & Performa', style: CarPlayText.title),
          const SizedBox(height: 4),
          const Text(
            'Sesuaikan efek kaca agar tetap 60fps di semua HP Android',
            style: CarPlayText.subhead,
          ),
          const SizedBox(height: 14),

          // Quality Tier Selector
          _SettingsSection(
            title: 'PRESET VISUAL KACA',
            child: Row(
              children: [
                Expanded(
                  child: _PresetOptionCard(
                    title: 'Liquid Glass',
                    subtitle: 'Blur + Kilau Penuh',
                    selected: c.glassQuality == GlassQuality.liquid,
                    onTap: () => c.setGlassQuality(GlassQuality.liquid),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PresetOptionCard(
                    title: 'Smooth 60fps',
                    subtitle: 'Ringan HP 2020-an',
                    selected: c.glassQuality == GlassQuality.smooth,
                    onTap: () => c.setGlassQuality(GlassQuality.smooth),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Ambient Wallpaper Preset Picker
          _SettingsSection(
            title: 'WALLPAPER AMBIENT CARPLAY',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _WallpaperChip(
                  label: 'Album Dinamis',
                  colors: [
                    c.nowPlaying.primaryColor,
                    c.nowPlaying.secondaryColor,
                  ],
                  selected: c.wallpaperPreset == WallpaperPreset.dynamicAlbum,
                  onTap: () =>
                      c.setWallpaperPreset(WallpaperPreset.dynamicAlbum),
                ),
                _WallpaperChip(
                  label: 'Midnight Ocean',
                  colors: const [Color(0xFF0A84FF), Color(0xFF1E3A8A)],
                  selected: c.wallpaperPreset == WallpaperPreset.midnightOcean,
                  onTap: () =>
                      c.setWallpaperPreset(WallpaperPreset.midnightOcean),
                ),
                _WallpaperChip(
                  label: 'Aurora Glass',
                  colors: const [Color(0xFF10B981), Color(0xFF6366F1)],
                  selected: c.wallpaperPreset == WallpaperPreset.auroraGlass,
                  onTap: () =>
                      c.setWallpaperPreset(WallpaperPreset.auroraGlass),
                ),
                _WallpaperChip(
                  label: 'Sunset Drive',
                  colors: const [Color(0xFFF43F5E), Color(0xFF7C3AED)],
                  selected: c.wallpaperPreset == WallpaperPreset.sunsetDrive,
                  onTap: () =>
                      c.setWallpaperPreset(WallpaperPreset.sunsetDrive),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Android MediaSession Zero-Ad Info Card
          _SettingsSection(
            title: 'KONTROL MUSIK ANDROID (BEBAS IKLAN)',
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'TanCarPlay tidak pernah menampilkan iklan. Hubungkan izin Akses Notifikasi Android untuk mengontrol Spotify, YT Music, atau pemutar MP3 lokal langsung dari dashboard.',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: Colors.white70,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                GlassMotionButton(
                  onTap: c.openAndroidMediaPermissionSettings,
                  borderRadius: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: CarPlayColors.systemBlue,
                    ),
                    child: const Text(
                      'Buka Izin',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return LiquidGlassSurface(
      quality: c.glassQuality,
      avoidLiveBlur: true,
      borderRadius: 28,
      opacity: 0.56,
      padding: const EdgeInsets.all(18),
      child: isLandscape
          ? Row(
              children: [
                Expanded(flex: 52, child: appGrid),
                const SizedBox(width: 18),
                Expanded(flex: 48, child: settingsPane),
              ],
            )
          : Column(
              children: [
                SizedBox(height: 206, child: appGrid),
                const SizedBox(height: 12),
                Expanded(child: settingsPane),
              ],
            ),
    );
  }
}

/// Sticky CarPlay App Grid (4x3 in Landscape, 4x2 in Portrait):
/// - Locked / non-scrollable when total rows <= [visibleRows] (<= 12 apps in
///   Landscape, <= 8 apps in Portrait).
/// - Automatically unlocks smooth 1-row-at-a-time snapping scroll when more
///   apps are added, never jumping a full page or stopping half-row!
class _StickyRowSnapAppGrid extends StatelessWidget {
  const _StickyRowSnapAppGrid({
    required this.apps,
    this.visibleRows = 2,
  });

  static const int _columns = 4;

  final List<_CarPlayAppEntry> apps;
  final int visibleRows;

  @override
  Widget build(BuildContext context) {
    final totalRows = (apps.length / _columns).ceil();
    final canScroll = totalRows > visibleRows;

    return LayoutBuilder(
      builder: (context, constraints) {
        final rowHeight =
            (constraints.maxHeight / visibleRows).clamp(64.0, 150.0);
        final compact = rowHeight < 86.0;

        return ListView.builder(
          itemCount: totalRows,
          itemExtent: rowHeight,
          physics: canScroll
              ? _RowSnappingScrollPhysics(rowExtent: rowHeight)
              : const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          itemBuilder: (context, rowIndex) {
            final start = rowIndex * _columns;
            return Row(
              children: List.generate(_columns, (col) {
                final idx = start + col;
                if (idx >= apps.length) {
                  return const Expanded(child: SizedBox.shrink());
                }
                final app = apps[idx];
                return Expanded(
                  child: _AppGridTile(
                    label: app.label,
                    icon: app.icon,
                    colors: app.colors,
                    compact: compact,
                    onTap: app.onTap,
                  ),
                );
              }),
            );
          },
        );
      },
    );
  }
}

/// Custom ScrollPhysics that snaps cleanly by 1 row at a time (never a full page).
class _RowSnappingScrollPhysics extends ScrollPhysics {
  const _RowSnappingScrollPhysics({
    required this.rowExtent,
    super.parent,
  });

  final double rowExtent;

  @override
  _RowSnappingScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _RowSnappingScrollPhysics(
      rowExtent: rowExtent,
      parent: buildParent(ancestor),
    );
  }

  double _targetPixels(
    ScrollMetrics position,
    Tolerance tolerance,
    double velocity,
  ) {
    double row = position.pixels / rowExtent;
    if (velocity < -tolerance.velocity) {
      row = row.ceilToDouble() - 1.0;
    } else if (velocity > tolerance.velocity) {
      row = row.floorToDouble() + 1.0;
    } else {
      row = row.roundToDouble();
    }
    return (row * rowExtent).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final target = _targetPixels(position, tolerance, velocity);
    if ((target - position.pixels).abs() < 0.5) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

class _AppGridTile extends StatelessWidget {
  const _AppGridTile({
    required this.label,
    required this.icon,
    required this.colors,
    required this.onTap,
    this.compact = false,
  });

  final String label;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 18,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CarPlaySquircleIcon(
            icon: icon,
            gradientColors: colors,
            size: compact ? 42 : 46,
            iconSize: compact ? 20 : 22,
          ),
          SizedBox(height: compact ? 3 : 5),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: compact ? 10 : 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: Colors.white.withValues(alpha: 0.06),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: CarPlayText.caption.copyWith(letterSpacing: 0.7),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _PresetOptionCard extends StatelessWidget {
  const _PresetOptionCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 14,
      scaleDown: 0.96,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: selected
              ? CarPlayColors.systemBlue.withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.06),
          border: Border.all(
            color: selected
                ? CarPlayColors.systemBlue
                : Colors.white.withValues(alpha: 0.14),
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(subtitle, style: CarPlayText.caption),
          ],
        ),
      ),
    );
  }
}

class _WallpaperChip extends StatelessWidget {
  const _WallpaperChip({
    required this.label,
    required this.colors,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final List<Color> colors;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 12,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? Colors.white.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.06),
          border: Border.all(
            color: selected
                ? Colors.white.withValues(alpha: 0.65)
                : Colors.white.withValues(alpha: 0.12),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: colors),
              ),
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}
