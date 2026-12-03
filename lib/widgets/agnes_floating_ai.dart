import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/agnes_ai_service.dart';
import '../state/carplay_controller.dart';
import '../theme/carplay_theme.dart';
import 'liquid_glass.dart';

enum _SnapEdge { right, left, top, bottom }

enum _VoicePhase { idle, listening, thinking, speaking }

/// Floating Liquid Glass Agnes Voice Co-Pilot:
/// - Starts cleanly at the bottom-right corner above the bottom dock.
/// - Drags freely anywhere on screen and magnetically snaps with spring physics
///   to the nearest edge (right, left, top, or bottom).
/// - Tapping opens a pure Voice-Only Siri-style Liquid Glass orb that listens
///   in Indonesian (`id-ID`), executes real CarPlay commands (change song,
///   pause/play, navigate, check live time or weather in ANY city), and speaks
///   Agnes's reply aloud via native Android Indonesian TTS!
class AgnesFloatingOverlay extends StatefulWidget {
  const AgnesFloatingOverlay({
    super.key,
    required this.controller,
  });

  final CarPlayController controller;

  @override
  State<AgnesFloatingOverlay> createState() => _AgnesFloatingOverlayState();
}

class _AgnesFloatingOverlayState extends State<AgnesFloatingOverlay> {
  static const MethodChannel _voiceChannel =
      MethodChannel('com.tancarplay/voice');
  static const double _orbSize = 54.0;
  static const double _edgeMargin = 10.0;

  // Snapped edge & normalized ratio (0.0..1.0 along perpendicular axis)
  _SnapEdge _edge = _SnapEdge.right;
  double _alongRatio = 0.88;

  bool _isDragging = false;
  Offset _dragPos = Offset.zero;
  bool _voiceOpen = false;

  // Voice conversation state
  final List<AgnesChatMessage> _history = [];
  String _selectedModel = AgnesAiService.availableModels.first;
  bool _hasApiKey = false;

  _VoicePhase _phase = _VoicePhase.idle;
  double _rmsLevel = 0.0;
  String _userTranscript = '';
  String _agnesReply = 'Ketuk bola Tan! AI dan mulai bicara...';
  String? _executedActionBadge;
  bool _isErrorReply = false;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    _loadAgnesConfig();
    if (_isAndroid) {
      _voiceChannel.setMethodCallHandler(_handleNativeVoiceEvent);
    }
  }

  @override
  void dispose() {
    if (_isAndroid) {
      _voiceChannel.setMethodCallHandler(null);
      _voiceChannel.invokeMethod('stopListening');
      _voiceChannel.invokeMethod('stopSpeaking');
    }
    super.dispose();
  }

  Future<void> _loadAgnesConfig() async {
    final model = await AgnesAiService.loadPreferredModel();
    final key = await AgnesAiService.resolveApiKey();
    if (!mounted) return;
    setState(() {
      _selectedModel = model;
      _hasApiKey = key.isNotEmpty;
    });
  }

  Future<dynamic> _handleNativeVoiceEvent(MethodCall call) async {
    if (!mounted) return;
    switch (call.method) {
      case 'onSpeechReady':
        setState(() {
          _phase = _VoicePhase.listening;
          _isErrorReply = false;
          _executedActionBadge = null;
          _userTranscript = '';
          _agnesReply = 'Tan! AI mendengarkan...';
        });
        break;
      case 'onRmsChanged':
        final rms = (call.arguments as num?)?.toDouble() ?? 0.0;
        final normalized = ((rms + 2.0) / 12.0).clamp(0.0, 1.0);
        setState(() => _rmsLevel = normalized);
        break;
      case 'onSpeechPartial':
        final partial = call.arguments?.toString().trim() ?? '';
        if (partial.isNotEmpty) {
          setState(() => _userTranscript = partial);
        }
        break;
      case 'onSpeechEnd':
        setState(() => _rmsLevel = 0.0);
        break;
      case 'onSpeechFinal':
        final spoken = call.arguments?.toString().trim() ?? '';
        if (spoken.isEmpty) {
          setState(() {
            _phase = _VoicePhase.idle;
            _agnesReply = 'Tidak ada suara terdeteksi. Ketuk bola untuk bicara.';
          });
        } else {
          _processVoiceUtterance(spoken);
        }
        break;
      case 'onSpeechError':
        final err = call.arguments?.toString() ?? 'Gagal mengenali suara.';
        setState(() {
          _phase = _VoicePhase.idle;
          _rmsLevel = 0.0;
          _isErrorReply = true;
          _agnesReply = err;
        });
        break;
      case 'onTtsStart':
        setState(() => _phase = _VoicePhase.speaking);
        break;
      case 'onTtsDone':
        if (_phase == _VoicePhase.speaking) {
          setState(() => _phase = _VoicePhase.idle);
        }
        break;
    }
  }

  Future<void> _openVoiceSession() async {
    HapticFeedback.lightImpact();
    setState(() {
      _voiceOpen = true;
      _isErrorReply = false;
    });
    _loadAgnesConfig();
    await _startListening();
  }

  Future<void> _closeVoiceSession() async {
    if (_isAndroid) {
      try {
        await _voiceChannel.invokeMethod('stopListening');
        await _voiceChannel.invokeMethod('stopSpeaking');
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _voiceOpen = false;
      _phase = _VoicePhase.idle;
      _rmsLevel = 0.0;
    });
  }

  Future<void> _startListening() async {
    if (!_isAndroid) {
      setState(() {
        _phase = _VoicePhase.idle;
        _agnesReply =
            'Mode suara Google aktif otomatis di HP Android. Coba tombol cepat di bawah!';
      });
      return;
    }

    // Use Google's system voice recognizer as primary input, with automatic
    // seamless fallback to direct in-app GoogleRecognitionService if Android 11
    // drops the forwarded Activity result.
    await _startSystemVoiceDialog();
  }

  Future<void> _startDirectGoogleMic() async {
    if (!_isAndroid) return;
    try {
      bool granted =
          await _voiceChannel.invokeMethod<bool>('hasMicPermission') ?? false;
      if (!granted) {
        granted =
            await _voiceChannel.invokeMethod<bool>('requestMicPermission') ??
                false;
      }
      if (!granted) {
        if (!mounted) return;
        setState(() {
          _phase = _VoicePhase.idle;
          _isErrorReply = true;
          _agnesReply =
              'Izin mikrofon dibutuhkan agar Tan! AI bisa mendengar suara Anda.';
        });
        return;
      }

      if (!mounted) return;
      setState(() {
        _phase = _VoicePhase.listening;
        _isErrorReply = false;
        _executedActionBadge = null;
        _userTranscript = '';
        _agnesReply = 'Tan! AI mendengarkan langsung...';
      });
      final started = await _voiceChannel.invokeMethod<bool>(
            'startListening',
            {'locale': 'id-ID'},
          ) ??
          false;
      if (!started && mounted) {
        setState(() {
          _phase = _VoicePhase.idle;
          _isErrorReply = true;
          _agnesReply = 'Gagal memulai mikrofon Google. Ketuk bola untuk coba lagi.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _VoicePhase.idle;
        _isErrorReply = true;
        _agnesReply = 'Gagal membuka mikrofon Google.';
      });
    }
  }

  Future<void> _startSystemVoiceDialog() async {
    if (!_isAndroid) return;
    try {
      setState(() {
        _phase = _VoicePhase.listening;
        _isErrorReply = false;
        _executedActionBadge = null;
        _userTranscript = '';
        _agnesReply = 'Mendengarkan via Google Voice...';
      });

      final raw = await _voiceChannel.invokeMethod<dynamic>(
        'startSystemVoiceDialog',
        {'locale': 'id-ID'},
      );
      if (!mounted) return;

      if (raw is Map) {
        final ok = raw['ok'] == true;
        final text = raw['text']?.toString().trim() ?? '';
        final dropped = raw['dropped'] == true;
        final cancelled = raw['cancelled'] == true;

        if (ok && text.isNotEmpty) {
          await _processVoiceUtterance(text);
          return;
        }
        if (cancelled) return;
        if (dropped) {
          // Google App v16 on Android 11 dropped FORWARD_RESULT -> auto fallback
          // to direct in-app GoogleRecognitionService!
          await _startDirectGoogleMic();
          return;
        }
        final errMsg = raw['error']?.toString() ??
            'Tidak ada suara yang tertangkap. Ketuk bola Tan! AI untuk coba lagi.';
        setState(() {
          _phase = _VoicePhase.idle;
          _isErrorReply = true;
          _agnesReply = errMsg;
        });
        return;
      }

      if (raw == false) {
        await _startDirectGoogleMic();
      }
    } catch (_) {
      if (!mounted) return;
      await _startDirectGoogleMic();
    }
  }

  Future<void> _handleCenterOrbTap() async {
    HapticFeedback.lightImpact();
    if (_phase == _VoicePhase.listening) {
      if (_isAndroid) {
        await _voiceChannel.invokeMethod('stopListening');
      }
      setState(() {
        _phase = _VoicePhase.idle;
        _rmsLevel = 0.0;
      });
      return;
    }
    if (_phase == _VoicePhase.speaking) {
      if (_isAndroid) {
        await _voiceChannel.invokeMethod('stopSpeaking');
      }
      await _startListening();
      return;
    }
    if (_phase == _VoicePhase.idle) {
      await _startListening();
    }
  }

  Future<void> _processVoiceUtterance(String spokenText) async {
    final trimmed = spokenText.trim();
    if (trimmed.isEmpty) return;

    setState(() {
      _userTranscript = trimmed;
      _phase = _VoicePhase.thinking;
      _isErrorReply = false;
      _executedActionBadge = null;
      _agnesReply = 'Tan! AI sedang berpikir...';
      _history.add(
        AgnesChatMessage(
          role: 'user',
          content: trimmed,
          timestamp: DateTime.now(),
        ),
      );
    });

    try {
      final result = await AgnesAiService.askAndExecute(
        history: _history,
        model: _selectedModel,
        carPlay: widget.controller,
      );
      if (!mounted) return;
      setState(() {
        _hasApiKey = true;
        _agnesReply = result.spokenText;
        _executedActionBadge = result.executedLabel;
        _history.add(
          AgnesChatMessage(
            role: 'assistant',
            content: result.spokenText,
            timestamp: DateTime.now(),
          ),
        );
        _phase = _isAndroid ? _VoicePhase.speaking : _VoicePhase.idle;
      });

      if (_isAndroid) {
        await _voiceChannel.invokeMethod('speak', {'text': result.spokenText});
      }
    } catch (e) {
      if (!mounted) return;
      final errMsg = e.toString();
      setState(() {
        _phase = _VoicePhase.idle;
        _isErrorReply = true;
        _agnesReply = errMsg;
      });
      if (_isAndroid) {
        await _voiceChannel.invokeMethod('speak', {'text': errMsg});
      }
    }
  }

  Rect _computeSafeBounds(Size size, EdgeInsets viewPadding, bool isLandscape) {
    final left = isLandscape
        ? math.max(96.0, viewPadding.left + 94.0)
        : math.max(_edgeMargin, viewPadding.left + 6.0);
    final right = size.width -
        math.max(_edgeMargin, viewPadding.right + 6.0) -
        _orbSize;
    final top = isLandscape
        ? math.max(_edgeMargin, viewPadding.top + 6.0)
        : math.max(66.0, viewPadding.top + 62.0);
    final bottom = size.height -
        (isLandscape
            ? math.max(_edgeMargin, viewPadding.bottom + 8.0)
            : math.max(88.0, viewPadding.bottom + 84.0)) -
        _orbSize;

    return Rect.fromLTRB(
      left,
      top,
      math.max(left + 1, right),
      math.max(top + 1, bottom),
    );
  }

  Offset _snappedOffset(Rect bounds) {
    final r = _alongRatio.clamp(0.0, 1.0);
    switch (_edge) {
      case _SnapEdge.right:
        return Offset(bounds.right, bounds.top + bounds.height * r);
      case _SnapEdge.left:
        return Offset(bounds.left, bounds.top + bounds.height * r);
      case _SnapEdge.top:
        return Offset(bounds.left + bounds.width * r, bounds.top);
      case _SnapEdge.bottom:
        return Offset(bounds.left + bounds.width * r, bounds.bottom);
    }
  }

  void _snapToNearestEdge(Offset rawPos, Offset velocity, Rect bounds) {
    final projected = Offset(
      (rawPos.dx + velocity.dx * 0.08).clamp(bounds.left, bounds.right),
      (rawPos.dy + velocity.dy * 0.08).clamp(bounds.top, bounds.bottom),
    );

    final dLeft = (projected.dx - bounds.left).abs();
    final dRight = (bounds.right - projected.dx).abs();
    final dTop = (projected.dy - bounds.top).abs();
    final dBottom = (bounds.bottom - projected.dy).abs();

    final minD = math.min(math.min(dLeft, dRight), math.min(dTop, dBottom));

    _SnapEdge nextEdge;
    double nextRatio;

    if (minD == dRight) {
      nextEdge = _SnapEdge.right;
      nextRatio = bounds.height > 0
          ? (projected.dy - bounds.top) / bounds.height
          : 0.88;
    } else if (minD == dLeft) {
      nextEdge = _SnapEdge.left;
      nextRatio = bounds.height > 0
          ? (projected.dy - bounds.top) / bounds.height
          : 0.88;
    } else if (minD == dTop) {
      nextEdge = _SnapEdge.top;
      nextRatio = bounds.width > 0
          ? (projected.dx - bounds.left) / bounds.width
          : 0.9;
    } else {
      nextEdge = _SnapEdge.bottom;
      nextRatio = bounds.width > 0
          ? (projected.dx - bounds.left) / bounds.width
          : 0.9;
    }

    HapticFeedback.selectionClick();
    setState(() {
      _isDragging = false;
      _edge = nextEdge;
      _alongRatio = nextRatio.clamp(0.0, 1.0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;
    final bounds = _computeSafeBounds(size, viewPadding, isLandscape);
    final pos = _isDragging ? _dragPos : _snappedOffset(bounds);

    return Stack(
      children: [
        // 1. Magnetic Edge-Snapping Floating Agnes Voice Orb
        AnimatedPositioned(
          duration: _isDragging
              ? Duration.zero
              : const Duration(milliseconds: 380),
          curve: Curves.easeOutBack,
          left: pos.dx,
          top: pos.dy,
          child: IgnorePointer(
            ignoring: _voiceOpen,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 220),
              opacity: _voiceOpen ? 0.0 : 1.0,
              child: GestureDetector(
                onTap: _openVoiceSession,
                onPanStart: (_) {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _isDragging = true;
                    _dragPos = _snappedOffset(bounds);
                  });
                },
                onPanUpdate: (details) {
                  setState(() {
                    _dragPos = Offset(
                      (_dragPos.dx + details.delta.dx)
                          .clamp(bounds.left - 8, bounds.right + 8),
                      (_dragPos.dy + details.delta.dy)
                          .clamp(bounds.top - 8, bounds.bottom + 8),
                    );
                  });
                },
                onPanEnd: (details) {
                  _snapToNearestEdge(
                    _dragPos,
                    details.velocity.pixelsPerSecond,
                    bounds,
                  );
                },
                child: AnimatedScale(
                  scale: _isDragging ? 1.10 : 1.0,
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  child: _AgnesFloatingOrb(
                    size: _orbSize,
                    isDragging: _isDragging,
                    isActive: _hasApiKey,
                  ),
                ),
              ),
            ),
          ),
        ),

        // 2. Pure Voice-Only Apple Siri Liquid Glass Co-Pilot Overlay
        if (_voiceOpen)
          Positioned.fill(
            child: _AgnesVoiceOverlay(
              controller: widget.controller,
              phase: _phase,
              rmsLevel: _rmsLevel,
              userTranscript: _userTranscript,
              agnesReply: _agnesReply,
              executedActionBadge: _executedActionBadge,
              isError: _isErrorReply,
              selectedModel: _selectedModel,
              hasApiKey: _hasApiKey,
              onClose: _closeVoiceSession,
              onOrbTap: _handleCenterOrbTap,
              onSystemMicTap: _startSystemVoiceDialog,
              onQuickVoiceTest: _processVoiceUtterance,
              onModelChanged: (m) {
                AgnesAiService.savePreferredModel(m);
                setState(() => _selectedModel = m);
                final label = m == 'agnes-3.0-flash'
                    ? 'Tan! AI Pro (3.0)'
                    : 'Tan! AI Fast (2.5)';
                widget.controller.showToast('Mode $label');
              },
              onApiKeySaved: (key) async {
                await AgnesAiService.saveRuntimeApiKey(key);
                await _loadAgnesConfig();
                widget.controller.showToast(
                  key.trim().isNotEmpty
                      ? 'API Key Tan! AI tersimpan di perangkat'
                      : 'API Key runtime dihapus (pakai konfigurasi lokal)',
                );
              },
            ),
          ),
      ],
    );
  }
}

class _AgnesFloatingOrb extends StatelessWidget {
  const _AgnesFloatingOrb({
    required this.size,
    required this.isDragging,
    required this.isActive,
  });

  final double size;
  final bool isDragging;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF38BDF8),
            Color(0xFF0A84FF),
            Color(0xFF7C3AED),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDragging ? 0.85 : 0.55),
          width: isDragging ? 2.0 : 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0A84FF).withValues(alpha: 0.52),
            blurRadius: isDragging ? 24 : 16,
            spreadRadius: isDragging ? 2 : 0,
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 3,
            left: 8,
            right: 8,
            height: size * 0.42,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.46),
                    Colors.white.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          const Icon(
            CupertinoIcons.mic_fill,
            size: 23,
            color: Colors.white,
          ),
          Positioned(
            right: 8,
            bottom: 8,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isActive
                    ? CarPlayColors.systemGreen
                    : CarPlayColors.systemYellow,
                border: Border.all(color: Colors.white, width: 1.2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AgnesVoiceOverlay extends StatefulWidget {
  const _AgnesVoiceOverlay({
    required this.controller,
    required this.phase,
    required this.rmsLevel,
    required this.userTranscript,
    required this.agnesReply,
    required this.executedActionBadge,
    required this.isError,
    required this.selectedModel,
    required this.hasApiKey,
    required this.onClose,
    required this.onOrbTap,
    required this.onSystemMicTap,
    required this.onQuickVoiceTest,
    required this.onModelChanged,
    required this.onApiKeySaved,
  });

  final CarPlayController controller;
  final _VoicePhase phase;
  final double rmsLevel;
  final String userTranscript;
  final String agnesReply;
  final String? executedActionBadge;
  final bool isError;
  final String selectedModel;
  final bool hasApiKey;
  final VoidCallback onClose;
  final VoidCallback onOrbTap;
  final VoidCallback onSystemMicTap;
  final ValueChanged<String> onQuickVoiceTest;
  final ValueChanged<String> onModelChanged;
  final Future<void> Function(String key) onApiKeySaved;

  @override
  State<_AgnesVoiceOverlay> createState() => _AgnesVoiceOverlayState();
}

class _AgnesVoiceOverlayState extends State<_AgnesVoiceOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  final TextEditingController _keyCtrl = TextEditingController();
  bool _showKeyConfig = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  (String, List<Color>, IconData) _phaseVisuals() {
    switch (widget.phase) {
      case _VoicePhase.listening:
        return (
          'Mendengarkan...',
          const [Color(0xFF38BDF8), Color(0xFF0A84FF), Color(0xFF34D399)],
          CupertinoIcons.waveform,
        );
      case _VoicePhase.thinking:
        return (
          'Tan! AI berpikir...',
          const [Color(0xFFA78BFA), Color(0xFF6366F1), Color(0xFF38BDF8)],
          CupertinoIcons.sparkles,
        );
      case _VoicePhase.speaking:
        return (
          'Tan! AI berbicara...',
          const [Color(0xFF34D399), Color(0xFF0A84FF), Color(0xFF38BDF8)],
          CupertinoIcons.speaker_2_fill,
        );
      case _VoicePhase.idle:
        return (
          'Your Assistant on the Road',
          const [Color(0xFF38BDF8), Color(0xFF0A84FF), Color(0xFF7C3AED)],
          CupertinoIcons.mic_fill,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;
    final (statusText, orbColors, orbIcon) = _phaseVisuals();

    return GestureDetector(
      onTap: widget.onClose,
      child: Container(
        color: Colors.black.withValues(alpha: 0.66),
        padding: EdgeInsets.fromLTRB(
          math.max(16.0, viewPadding.left + 8),
          math.max(16.0, viewPadding.top + 10),
          math.max(16.0, viewPadding.right + 8),
          math.max(16.0, viewPadding.bottom + 10),
        ),
        child: Center(
          child: GestureDetector(
            onTap: () {},
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isLandscape ? 540 : 400,
              ),
              child: LiquidGlassSurface(
                quality: widget.controller.glassQuality,
                avoidLiveBlur: true,
                borderRadius: 30,
                opacity: 0.80,
                accentGlow: orbColors.first,
                padding: const EdgeInsets.all(16),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Top Header (overflow-proof on narrow 360dp Samsung portrait screens!)
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Tan! AI',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: CarPlayText.headline
                                      .copyWith(fontSize: 16),
                                ),
                                const SizedBox(height: 3),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    color:
                                        orbColors.first.withValues(alpha: 0.22),
                                  ),
                                  child: Text(
                                    statusText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: orbColors.first,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          GlassMotionButton(
                            onTap: () {
                              final next =
                                  widget.selectedModel == 'agnes-3.0-flash'
                                      ? 'agnes-2.5-flash'
                                      : 'agnes-3.0-flash';
                              widget.onModelChanged(next);
                            },
                            borderRadius: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                color: Colors.white.withValues(alpha: 0.12),
                              ),
                              child: Text(
                                widget.selectedModel == 'agnes-3.0-flash'
                                    ? '3.0'
                                    : '2.5',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          _HeaderIconBtn(
                            icon: CupertinoIcons.lock_shield_fill,
                            active: _showKeyConfig || !widget.hasApiKey,
                            onTap: () => setState(
                              () => _showKeyConfig = !_showKeyConfig,
                            ),
                          ),
                          const SizedBox(width: 6),
                          _HeaderIconBtn(
                            icon: CupertinoIcons.xmark,
                            onTap: widget.onClose,
                          ),
                        ],
                      ),

                      // Optional Runtime API Key Input
                      if (_showKeyConfig) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: Colors.black.withValues(alpha: 0.34),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _keyCtrl,
                                  obscureText: true,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'API Key Tan! AI...',
                                    hintStyle:
                                        const TextStyle(color: Colors.white38),
                                    isDense: true,
                                    filled: true,
                                    fillColor:
                                        Colors.white.withValues(alpha: 0.08),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              GlassMotionButton(
                                onTap: () async {
                                  await widget.onApiKeySaved(_keyCtrl.text);
                                  _keyCtrl.clear();
                                  if (mounted) {
                                    setState(() => _showKeyConfig = false);
                                  }
                                },
                                borderRadius: 10,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    color: CarPlayColors.systemBlue,
                                  ),
                                  child: const Text(
                                    'Simpan',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 16),

                      // Center Interactive Siri-Style Voice Sphere
                      GestureDetector(
                        onTap: widget.onOrbTap,
                        child: AnimatedBuilder(
                          animation: _pulseCtrl,
                          builder: (context, _) {
                            final activeWave = widget.phase != _VoicePhase.idle;
                            final pulse = activeWave
                                ? math.sin(_pulseCtrl.value * math.pi * 2) * 0.5 +
                                    0.5
                                : 0.0;
                            final boost = widget.phase == _VoicePhase.listening
                                ? (widget.rmsLevel * 18.0)
                                : (pulse * 12.0);
                            final outerSize = 114.0 + boost;

                            return SizedBox(
                              width: 148,
                              height: 148,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  if (activeWave)
                                    Container(
                                      width: outerSize,
                                      height: outerSize,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: orbColors.first
                                            .withValues(alpha: 0.16),
                                        border: Border.all(
                                          color: orbColors.first
                                              .withValues(alpha: 0.40),
                                          width: 1.5,
                                        ),
                                      ),
                                    ),
                                  AnimatedContainer(
                                    duration:
                                        const Duration(milliseconds: 220),
                                    width: 92 + (widget.rmsLevel * 8),
                                    height: 92 + (widget.rmsLevel * 8),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: orbColors,
                                      ),
                                      border: Border.all(
                                        color:
                                            Colors.white.withValues(alpha: 0.65),
                                        width: 1.8,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: orbColors.first
                                              .withValues(alpha: 0.58),
                                          blurRadius: 28,
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      orbIcon,
                                      size: 36,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),

                      const SizedBox(height: 12),

                      // Executed Action Pill Badge (e.g. "✓ Ganti ke lagu selanjutnya")
                      if (widget.executedActionBadge != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: CarPlayColors.systemGreen
                                .withValues(alpha: 0.22),
                            border: Border.all(
                              color: CarPlayColors.systemGreen
                                  .withValues(alpha: 0.55),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                CupertinoIcons.checkmark_alt_circle_fill,
                                size: 14,
                                color: CarPlayColors.systemGreen,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                widget.executedActionBadge!,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: CarPlayColors.systemMint,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],

                      // User Live Voice Transcript
                      if (widget.userTranscript.isNotEmpty) ...[
                        Text(
                          '"${widget.userTranscript}"',
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            fontStyle: FontStyle.italic,
                            color: Colors.white70,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],

                      // Agnes Spoken Response Subtitle
                      Text(
                        widget.agnesReply,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                          color: widget.isError
                              ? CarPlayColors.systemRed
                              : Colors.white,
                        ),
                      ),

                      const SizedBox(height: 14),

                      // Quick Driving-Safe Voice Command Shortcuts
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        alignment: WrapAlignment.center,
                        children: [
                          _QuickVoiceChip(
                            label: 'Bicara lagi',
                            highlight: widget.isError,
                            onTap: widget.onSystemMicTap,
                          ),
                          _QuickVoiceChip(
                            label: 'Ganti lagu',
                            onTap: () => widget.onQuickVoiceTest(
                              'Tolong ganti ke lagu selanjutnya dong',
                            ),
                          ),
                          _QuickVoiceChip(
                            label: 'Jam berapa?',
                            onTap: () => widget.onQuickVoiceTest(
                              'Sekarang jam berapa ya?',
                            ),
                          ),
                          _QuickVoiceChip(
                            label: 'Cuaca sini',
                            onTap: () => widget.onQuickVoiceTest(
                              'Suhu dan cuaca di lokasi aku sekarang berapa?',
                            ),
                          ),
                          _QuickVoiceChip(
                            label: 'Suhu Bandung',
                            onTap: () => widget.onQuickVoiceTest(
                              'Suhu di kota Bandung sekarang berapa?',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderIconBtn extends StatelessWidget {
  const _HeaderIconBtn({
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 10,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: active
              ? CarPlayColors.systemYellow.withValues(alpha: 0.25)
              : Colors.white.withValues(alpha: 0.11),
        ),
        child: Icon(
          icon,
          size: 15,
          color: active ? CarPlayColors.systemYellow : Colors.white,
        ),
      ),
    );
  }
}

class _QuickVoiceChip extends StatelessWidget {
  const _QuickVoiceChip({
    required this.label,
    required this.onTap,
    this.highlight = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 12,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: highlight
              ? CarPlayColors.systemBlue.withValues(alpha: 0.30)
              : Colors.white.withValues(alpha: 0.09),
          border: Border.all(
            color: highlight
                ? CarPlayColors.systemBlue
                : Colors.white.withValues(alpha: 0.15),
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
