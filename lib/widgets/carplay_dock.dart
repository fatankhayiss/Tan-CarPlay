import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/carplay_controller.dart';
import '../theme/carplay_theme.dart';
import 'liquid_glass.dart';

class CarPlayLandscapeDock extends StatelessWidget {
  const CarPlayLandscapeDock({super.key, required this.controller});

  final CarPlayController controller;

  @override
  Widget build(BuildContext context) {
    final tab = controller.currentTab;
    return SizedBox(
      width: 82,
      child: LiquidGlassSurface(
        quality: controller.glassQuality,
        avoidLiveBlur: true,
        borderRadius: 28,
        opacity: 0.56,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Top CarPlay Time & Signal Cluster
            Column(
              children: [
                Text(
                  controller.clockText,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  controller.dateText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.65),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: controller.hasRealGps || controller.simActive
                            ? CarPlayColors.systemGreen
                            : CarPlayColors.systemOrange,
                        boxShadow: [
                          BoxShadow(
                            color: (controller.hasRealGps || controller.simActive
                                    ? CarPlayColors.systemGreen
                                    : CarPlayColors.systemOrange)
                                .withValues(alpha: 0.8),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      controller.simActive ? 'SIM' : '5G',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ],
            ),

            // Center 3 Core Recent Apps (authentic Apple CarPlay layout)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _DockAppButton(
                  icon: CupertinoIcons.location_fill,
                  colors: const [Color(0xFF34D399), Color(0xFF059669)],
                  isActive: tab == CarPlayTab.maps,
                  onTap: () => controller.switchTab(CarPlayTab.maps),
                ),
                const SizedBox(height: 12),
                _DockAppButton(
                  icon: CupertinoIcons.music_note_2,
                  colors: const [Color(0xFF1ED760), Color(0xFF15803D)],
                  isActive: tab == CarPlayTab.media,
                  onTap: () => controller.switchTab(CarPlayTab.media),
                ),
                const SizedBox(height: 12),
                _DockAppButton(
                  icon: CupertinoIcons.phone_fill,
                  colors: const [Color(0xFF30D158), Color(0xFF047857)],
                  isActive: tab == CarPlayTab.phone,
                  onTap: () => controller.switchTab(CarPlayTab.phone),
                ),
              ],
            ),

            // Bottom Iconic Apple CarPlay Home / Split-Screen Toggle
            GlassMotionButton(
              onTap: controller.toggleDashboardOrApps,
              borderRadius: 16,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                width: 48,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  color: (tab == CarPlayTab.dashboard || tab == CarPlayTab.apps)
                      ? Colors.white.withValues(alpha: 0.20)
                      : Colors.white.withValues(alpha: 0.08),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.24),
                  ),
                ),
                child: Center(
                  child: tab == CarPlayTab.dashboard
                      ? const _AppGridGlyph()
                      : const _SplitDashboardGlyph(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CarPlayPortraitTopBar extends StatelessWidget {
  const CarPlayPortraitTopBar({super.key, required this.controller});

  final CarPlayController controller;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      quality: controller.glassQuality,
      avoidLiveBlur: true,
      borderRadius: 20,
      opacity: 0.56,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Text(
                  controller.clockText,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    controller.dateText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CarPlayText.subhead,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: (controller.hasRealGps || controller.simActive
                          ? CarPlayColors.systemGreen
                          : CarPlayColors.systemBlue)
                      .withValues(alpha: 0.18),
                  border: Border.all(
                    color: (controller.hasRealGps || controller.simActive
                            ? CarPlayColors.systemGreen
                            : CarPlayColors.systemBlue)
                        .withValues(alpha: 0.42),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: controller.hasRealGps || controller.simActive
                            ? CarPlayColors.systemGreen
                            : CarPlayColors.systemCyan,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      controller.simActive
                          ? 'Simulasi'
                          : controller.hasRealGps
                              ? 'GPS Aktif'
                              : 'GPS Siap',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GlassMotionButton(
                onTap: () => controller.switchTab(CarPlayTab.apps),
                borderRadius: 12,
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(11),
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                  child: const Icon(
                    CupertinoIcons.slider_horizontal_3,
                    size: 16,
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

class CarPlayPortraitBottomDock extends StatelessWidget {
  const CarPlayPortraitBottomDock({super.key, required this.controller});

  final CarPlayController controller;

  @override
  Widget build(BuildContext context) {
    final tab = controller.currentTab;
    return LiquidGlassSurface(
      quality: controller.glassQuality,
      avoidLiveBlur: true,
      borderRadius: 28,
      opacity: 0.58,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _PortraitDockItem(
            label: 'Dashboard',
            icon: CupertinoIcons.rectangle_grid_2x2_fill,
            colors: const [Color(0xFF38BDF8), Color(0xFF0A84FF)],
            isActive: tab == CarPlayTab.dashboard,
            onTap: () => controller.switchTab(CarPlayTab.dashboard),
          ),
          _PortraitDockItem(
            label: 'Peta',
            icon: CupertinoIcons.location_fill,
            colors: const [Color(0xFF34D399), Color(0xFF059669)],
            isActive: tab == CarPlayTab.maps,
            onTap: () => controller.switchTab(CarPlayTab.maps),
          ),
          _PortraitDockItem(
            label: 'Musik',
            icon: CupertinoIcons.music_note_2,
            colors: const [Color(0xFF1ED760), Color(0xFF15803D)],
            isActive: tab == CarPlayTab.media,
            onTap: () => controller.switchTab(CarPlayTab.media),
          ),
          _PortraitDockItem(
            label: 'Telepon',
            icon: CupertinoIcons.phone_fill,
            colors: const [Color(0xFF30D158), Color(0xFF047857)],
            isActive: tab == CarPlayTab.phone,
            onTap: () => controller.switchTab(CarPlayTab.phone),
          ),
          _PortraitDockItem(
            label: 'Menu',
            icon: CupertinoIcons.square_grid_2x2_fill,
            colors: const [Color(0xFF6366F1), Color(0xFF4338CA)],
            isActive: tab == CarPlayTab.apps,
            onTap: () => controller.switchTab(CarPlayTab.apps),
          ),
        ],
      ),
    );
  }
}

class _DockAppButton extends StatelessWidget {
  const _DockAppButton({
    required this.icon,
    required this.colors,
    required this.isActive,
    required this.onTap,
  });

  final IconData icon;
  final List<Color> colors;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 15,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 3.5,
            height: isActive ? 22 : 0,
            margin: const EdgeInsets.only(right: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              color: Colors.white,
              boxShadow: isActive
                  ? [
                      BoxShadow(
                        color: Colors.white.withValues(alpha: 0.7),
                        blurRadius: 6,
                      ),
                    ]
                  : null,
            ),
          ),
          CarPlaySquircleIcon(
            icon: icon,
            gradientColors: colors,
            size: 48,
            iconSize: 22,
            isActive: isActive,
          ),
        ],
      ),
    );
  }
}

class _PortraitDockItem extends StatelessWidget {
  const _PortraitDockItem({
    required this.label,
    required this.icon,
    required this.colors,
    required this.isActive,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final List<Color> colors;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 14,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CarPlaySquircleIcon(
            icon: icon,
            gradientColors: colors,
            size: 42,
            iconSize: 20,
            isActive: isActive,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
              color: isActive ? Colors.white : Colors.white70,
            ),
          ),
        ],
      ),
    );
  }
}

class _AppGridGlyph extends StatelessWidget {
  const _AppGridGlyph();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 22,
      height: 16,
      child: GridView.count(
        crossAxisCount: 4,
        mainAxisSpacing: 3,
        crossAxisSpacing: 3,
        physics: const NeverScrollableScrollPhysics(),
        children: List.generate(
          8,
          (_) => DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
        ),
      ),
    );
  }
}

class _SplitDashboardGlyph extends StatelessWidget {
  const _SplitDashboardGlyph();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 11,
          height: 16,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 3),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 9,
              height: 7,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(2.5),
              ),
            ),
            const SizedBox(height: 2),
            Container(
              width: 9,
              height: 7,
              decoration: BoxDecoration(
                color: CarPlayColors.systemBlue,
                borderRadius: BorderRadius.circular(2.5),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
