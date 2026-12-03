import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/carplay_controller.dart';
import '../theme/carplay_theme.dart';
import '../widgets/liquid_glass.dart';

class PhoneView extends StatefulWidget {
  const PhoneView({
    super.key,
    required this.controller,
    required this.isLandscape,
  });

  final CarPlayController controller;
  final bool isLandscape;

  @override
  State<PhoneView> createState() => _PhoneViewState();
}

class _PhoneViewState extends State<PhoneView> {
  String _dialed = '';

  static const _favorites = [
    ('Rumah', '022-4201234', 'R', Color(0xFF0A84FF)),
    ('Darurat 112', '112', '!', Color(0xFFFF453A)),
    ('Bengkel / Derek', '0811-2233-4455', 'B', Color(0xFFFF9F0A)),
    ('Kantor', '022-4239988', 'K', Color(0xFF30D158)),
  ];

  void _append(String digit) {
    if (_dialed.length >= 16) return;
    setState(() => _dialed += digit);
  }

  void _backspace() {
    if (_dialed.isEmpty) return;
    setState(() => _dialed = _dialed.substring(0, _dialed.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    final favoritesPane = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Kontak Cepat', style: CarPlayText.title),
        const SizedBox(height: 2),
        const Text(
          'Ketuk kartu untuk panggilan langsung via HP',
          style: CarPlayText.subhead,
        ),
        const SizedBox(height: 14),
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.1,
            ),
            itemCount: _favorites.length,
            itemBuilder: (context, index) {
              final (name, num, initial, color) = _favorites[index];
              return GlassMotionButton(
                onTap: () => c.dialPhoneNumber(num),
                borderRadius: 18,
                scaleDown: 0.96,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: Colors.white.withValues(alpha: 0.08),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(13),
                          color: color,
                        ),
                        child: Center(
                          child: Text(
                            initial,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              num,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: CarPlayText.caption,
                            ),
                          ],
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

    final keypadPane = Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: Colors.black.withValues(alpha: 0.34),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _dialed.isEmpty ? 'Masukkan nomor...' : _dialed,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: _dialed.isEmpty ? Colors.white38 : Colors.white,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              GlassMotionButton(
                onTap: _backspace,
                borderRadius: 10,
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(
                    CupertinoIcons.delete_left_fill,
                    size: 20,
                    color: Colors.white70,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: widget.isLandscape ? 2.1 : 1.9,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final key in [
                '1', '2', '3',
                '4', '5', '6',
                '7', '8', '9',
                '*', '0', '#',
              ])
                GlassMotionButton(
                  onTap: () => _append(key),
                  borderRadius: 14,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: Colors.white.withValues(alpha: 0.10),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: Center(
                      child: Text(
                        key,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        GlassMotionButton(
          onTap: () => c.dialPhoneNumber(_dialed),
          borderRadius: 16,
          child: Container(
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: CarPlayColors.systemGreen,
              boxShadow: [
                BoxShadow(
                  color: CarPlayColors.systemGreen.withValues(alpha: 0.40),
                  blurRadius: 16,
                ),
              ],
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.phone_fill, size: 18, color: Colors.black),
                SizedBox(width: 8),
                Text(
                  'Panggil Sekarang',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: Colors.black,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );

    return LiquidGlassSurface(
      quality: c.glassQuality,
      avoidLiveBlur: true,
      borderRadius: 28,
      opacity: 0.56,
      accentGlow: CarPlayColors.systemGreen,
      padding: const EdgeInsets.all(18),
      child: widget.isLandscape
          ? Row(
              children: [
                Expanded(flex: 50, child: favoritesPane),
                const SizedBox(width: 18),
                Expanded(flex: 50, child: keypadPane),
              ],
            )
          : Column(
              children: [
                SizedBox(height: 196, child: favoritesPane),
                const SizedBox(height: 12),
                Expanded(child: keypadPane),
              ],
            ),
    );
  }
}
