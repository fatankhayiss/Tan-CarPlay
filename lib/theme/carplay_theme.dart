import 'package:flutter/material.dart';

enum GlassQuality {
  /// Full Liquid Glass: frosted blur + specular rim + refractive sheen.
  liquid,

  /// Smooth 60fps preset tuned for mid-range ~2020 Android GPUs:
  /// keeps translucent glass + crisp specular rims while skipping heavy blur passes.
  smooth,
}

enum WallpaperPreset {
  dynamicAlbum,
  midnightOcean,
  auroraGlass,
  sunsetDrive,
}

class CarPlayColors {
  static const Color bgBase = Color(0xFF06070B);
  static const Color systemBlue = Color(0xFF0A84FF);
  static const Color systemGreen = Color(0xFF30D158);
  static const Color systemMint = Color(0xFF34D399);
  static const Color systemRed = Color(0xFFFF453A);
  static const Color systemOrange = Color(0xFFFF9F0A);
  static const Color systemYellow = Color(0xFFFFD60A);
  static const Color systemCyan = Color(0xFF64D2FF);
  static const Color systemPurple = Color(0xFFBF5AF2);
  static const Color spotifyGreen = Color(0xFF1ED760);

  static const Color labelPrimary = Color(0xFFFFFFFF);
  static const Color labelSecondary = Color(0xB8FFFFFF);
  static const Color labelTertiary = Color(0x75FFFFFF);
}

class CarPlayText {
  static const TextStyle tabularHero = TextStyle(
    fontSize: 38,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.2,
    height: 1.0,
    color: CarPlayColors.labelPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle title = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    color: CarPlayColors.labelPrimary,
  );

  static const TextStyle headline = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.25,
    color: CarPlayColors.labelPrimary,
  );

  static const TextStyle subhead = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.1,
    color: CarPlayColors.labelSecondary,
  );

  static const TextStyle caption = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.2,
    color: CarPlayColors.labelTertiary,
  );
}

ThemeData buildCarPlayTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: CarPlayColors.bgBase,
    useMaterial3: true,
    colorScheme: const ColorScheme.dark(
      primary: CarPlayColors.systemBlue,
      secondary: CarPlayColors.systemCyan,
      surface: Color(0xFF14161D),
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    sliderTheme: SliderThemeData(
      trackHeight: 5,
      activeTrackColor: Colors.white,
      inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
      thumbColor: Colors.white,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
    ),
  );
}
