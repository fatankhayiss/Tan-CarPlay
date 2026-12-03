import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/carplay_controller.dart';
import '../theme/carplay_theme.dart';
import '../widgets/liquid_glass.dart';

class WhatsAppView extends StatefulWidget {
  const WhatsAppView({
    super.key,
    required this.controller,
    required this.isLandscape,
  });

  final CarPlayController controller;
  final bool isLandscape;

  @override
  State<WhatsAppView> createState() => _WhatsAppViewState();
}

class _WhatsAppViewState extends State<WhatsAppView> {
  static const _quickReplies = [
    'Lagi nyetir, bentar ya',
    'Otw!',
    'Oke siap',
    'Nanti aku telepon balik',
  ];

  final TextEditingController _replyCtrl = TextEditingController();
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    widget.controller.refreshWhatsAppMessages();
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  WhatsAppMessageItem? _resolveSelected(List<WhatsAppMessageItem> list) {
    if (list.isEmpty) return null;
    if (_selectedId != null) {
      for (final item in list) {
        if (item.id == _selectedId) return item;
      }
    }
    return list.first;
  }

  Future<void> _sendTypedReply(WhatsAppMessageItem item) async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty) return;
    _replyCtrl.clear();
    FocusScope.of(context).unfocus();
    await widget.controller.replyWhatsAppMessage(item.id, text);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final messages = c.whatsAppMessages;
    final selected = _resolveSelected(messages);

    final header = Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            gradient: const LinearGradient(
              colors: [Color(0xFF25D366), Color(0xFF128C7E)],
            ),
          ),
          child: const Icon(
            CupertinoIcons.chat_bubble_2_fill,
            size: 18,
            color: Colors.white,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('WhatsApp CarPlay', style: CarPlayText.headline),
              Text(
                c.androidMediaPermissionGranted
                    ? 'Aktif • Baca & balas langsung via RemoteInput'
                    : 'Aktifkan Akses Notifikasi agar pesan masuk tampil di sini',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: CarPlayText.caption.copyWith(
                  color: c.androidMediaPermissionGranted
                      ? CarPlayColors.systemMint
                      : CarPlayColors.systemYellow,
                ),
              ),
            ],
          ),
        ),
        if (!c.androidMediaPermissionGranted)
          GlassMotionButton(
            onTap: c.openAndroidMediaPermissionSettings,
            borderRadius: 11,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                color: CarPlayColors.systemBlue,
              ),
              child: const Text(
                'Buka Izin',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
          )
        else if (messages.isNotEmpty)
          GlassMotionButton(
            onTap: c.clearWhatsAppMessages,
            borderRadius: 11,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                color: Colors.white.withValues(alpha: 0.10),
              ),
              child: const Icon(CupertinoIcons.trash, size: 15),
            ),
          ),
      ],
    );

    if (messages.isEmpty) {
      return LiquidGlassSurface(
        quality: c.glassQuality,
        borderRadius: 28,
        opacity: 0.44,
        accentGlow: const Color(0xFF25D366),
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            header,
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.chat_bubble_text_fill,
                      size: 46,
                      color: const Color(0xFF25D366).withValues(alpha: 0.65),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Belum ada pesan WhatsApp masuk',
                      style: CarPlayText.title,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Begitu ada pesan WhatsApp masuk di HP kamu, pesan langsung muncul di sini dan bisa dibacakan atau dibalas pakai suara Google.',
                      textAlign: TextAlign.center,
                      style: CarPlayText.subhead,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final listPane = ListView.separated(
      itemCount: messages.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = messages[index];
        final isSelected = selected?.id == item.id;
        final initial =
            item.sender.isNotEmpty ? item.sender[0].toUpperCase() : 'W';
        return GlassMotionButton(
          onTap: () => setState(() => _selectedId = item.id),
          borderRadius: 16,
          scaleDown: 0.98,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: isSelected
                  ? const Color(0xFF25D366).withValues(alpha: 0.22)
                  : Colors.white.withValues(alpha: 0.06),
              border: Border.all(
                color: isSelected
                    ? const Color(0xFF25D366).withValues(alpha: 0.65)
                    : Colors.white.withValues(alpha: 0.10),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: const LinearGradient(
                      colors: [Color(0xFF25D366), Color(0xFF0F766E)],
                    ),
                  ),
                  child: Center(
                    child: Text(
                      initial,
                      style: const TextStyle(
                        fontSize: 15,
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
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.sender,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Text(
                            item.timeLabel,
                            style: CarPlayText.caption.copyWith(fontSize: 10),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: CarPlayText.subhead.copyWith(fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    final detailPane = selected == null
        ? const SizedBox.shrink()
        : Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: Colors.black.withValues(alpha: 0.28),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          selected.sender,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: CarPlayText.title.copyWith(fontSize: 16),
                        ),
                      ),
                      Text(selected.timeLabel, style: CarPlayText.caption),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                    child: Text(
                      selected.message,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.38,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  if (selected.repliedText != null) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: const Color(0xFF128C7E).withValues(alpha: 0.55),
                        ),
                        child: Text(
                          'Terkirim: ${selected.repliedText}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),

                  // Big Driving-Safe Action Buttons: Read Aloud + Voice Reply
                  Row(
                    children: [
                      Expanded(
                        child: GlassMotionButton(
                          onTap: () => c.speakWhatsAppMessage(selected),
                          borderRadius: 14,
                          child: Container(
                            height: 44,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(CupertinoIcons.volume_up, size: 17),
                                SizedBox(width: 6),
                                Text(
                                  'Bacakan',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GlassMotionButton(
                          onTap: selected.canReply
                              ? () => c.startWhatsAppVoiceReply(selected)
                              : null,
                          borderRadius: 14,
                          child: Container(
                            height: 44,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              color: selected.canReply
                                  ? const Color(0xFF25D366)
                                  : Colors.white12,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  CupertinoIcons.mic_fill,
                                  size: 17,
                                  color: selected.canReply
                                      ? Colors.black
                                      : Colors.white38,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Balas Suara',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                    color: selected.canReply
                                        ? Colors.black
                                        : Colors.white38,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // 1-Tap Quick Replies
                  if (selected.canReply) ...[
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final qr in _quickReplies)
                          GlassMotionButton(
                            onTap: () =>
                                c.replyWhatsAppMessage(selected.id, qr),
                            borderRadius: 11,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(11),
                                color: Colors.white.withValues(alpha: 0.09),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.14),
                                ),
                              ),
                              child: Text(
                                qr,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        color: Colors.white.withValues(alpha: 0.07),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _replyCtrl,
                              onSubmitted: (_) => _sendTypedReply(selected),
                              style: const TextStyle(fontSize: 12.5),
                              decoration: const InputDecoration(
                                hintText: 'Atau ketik balasan saat parkir...',
                                hintStyle: TextStyle(color: Colors.white38),
                                border: InputBorder.none,
                                isDense: true,
                              ),
                            ),
                          ),
                          GlassMotionButton(
                            onTap: () => _sendTypedReply(selected),
                            borderRadius: 10,
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                color: const Color(0xFF25D366),
                              ),
                              child: const Icon(
                                CupertinoIcons.paperplane_fill,
                                size: 15,
                                color: Colors.black,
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
          );

    return LiquidGlassSurface(
      quality: c.glassQuality,
      avoidLiveBlur: true,
      borderRadius: 28,
      opacity: 0.56,
      accentGlow: const Color(0xFF25D366),
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          header,
          const SizedBox(height: 12),
          Expanded(
            child: widget.isLandscape
                ? Row(
                    children: [
                      Expanded(flex: 45, child: listPane),
                      const SizedBox(width: 12),
                      Expanded(flex: 55, child: detailPane),
                    ],
                  )
                : Column(
                    children: [
                      Expanded(flex: 42, child: listPane),
                      const SizedBox(height: 10),
                      Expanded(flex: 58, child: detailPane),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
