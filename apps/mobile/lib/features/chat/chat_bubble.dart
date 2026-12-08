import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/fmt.dart';
import '../../core/theme.dart';
import '../meals/meal_data.dart' show firstName;
import 'chat_data.dart';

Color get chatBg => AppColors.chatBg;
Color get mineBubble => AppColors.mineBubble;
Color get seenBlue => AppColors.isDark ? const Color(0xFF5AA9F0) : const Color(0xFF1E7FD6);
const _namesLight = [
  Color(0xFFB4400F),
  Color(0xFF7C3AED),
  Color(0xFF0F5E4A),
  Color(0xFF1E40AF),
  Color(0xFF7A5410),
  Color(0xFFBE185D),
];
// same hues, light enough to read on dark bubbles
const _namesDark = [
  Color(0xFFF08A5D),
  Color(0xFFB79BF7),
  Color(0xFF5CC9A2),
  Color(0xFF86A8F5),
  Color(0xFFE2BC6E),
  Color(0xFFF07AB0),
];

Color nameColor(String userId) {
  final p = AppColors.isDark ? _namesDark : _namesLight;
  return p[userId.codeUnits.fold(0, (a, b) => a + b) % p.length];
}

final _urlRe = RegExp(r'https?://[^\s]+', caseSensitive: false);

/// One piece of message text: plain, a mention, or a link.
typedef TextPart = ({String text, String kind}); // kind: plain | mention | link

/// Splits text into plain runs, "@name"/"@all" mentions and http(s) links.
List<TextPart> splitMessageText(String text, Iterable<String> names) {
  final tags = names.where((n) => n.trim().isNotEmpty).toList()..sort((a, b) => b.length.compareTo(a.length));
  final nameRe = tags.map((n) => RegExp.escape('@$n')).join('|');
  final mentionRe = nameRe.isEmpty ? mentionAllRe.pattern : '$nameRe|${mentionAllRe.pattern}';
  final re = RegExp('(${_urlRe.pattern})|($mentionRe)', caseSensitive: false, unicode: true);
  final out = <TextPart>[];
  var last = 0;
  for (final m in re.allMatches(text)) {
    if (m.start > last) out.add((text: text.substring(last, m.start), kind: 'plain'));
    out.add((text: m.group(0)!, kind: m.group(1) != null ? 'link' : 'mention'));
    last = m.end;
  }
  if (last < text.length) out.add((text: text.substring(last), kind: 'plain'));
  return out;
}

/// Message text with blue mentions, tappable links and room left for the time stamp.
class MessageText extends StatefulWidget {
  const MessageText({super.key, required this.text, required this.names, this.trailingSpace = 0, this.query});
  final String text;
  final Iterable<String> names;
  final double trailingSpace;
  final String? query; // search term to mark

  @override
  State<MessageText> createState() => _MessageTextState();
}

class _MessageTextState extends State<MessageText> {
  final _taps = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  List<InlineSpan> _marked(String text, TextStyle? style) {
    final q = widget.query?.trim().toLowerCase();
    if (q == null || q.isEmpty) return [TextSpan(text: text, style: style)];
    final out = <InlineSpan>[];
    final low = text.toLowerCase();
    var i = 0;
    while (true) {
      final j = low.indexOf(q, i);
      if (j < 0) break;
      if (j > i) out.add(TextSpan(text: text.substring(i, j), style: style));
      out.add(
        TextSpan(
          text: text.substring(j, j + q.length),
          style: (style ?? const TextStyle()).copyWith(backgroundColor: AppColors.isDark ? const Color(0xFF6B5313) : const Color(0xFFFFE08A)),
        ),
      );
      i = j + q.length;
    }
    if (i < text.length) out.add(TextSpan(text: text.substring(i), style: style));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
    final spans = <InlineSpan>[];
    for (final p in splitMessageText(widget.text, widget.names)) {
      switch (p.kind) {
        case 'mention':
          spans.addAll(_marked(p.text, TextStyle(color: AppColors.shared, fontWeight: FontWeight.w600)));
        case 'link':
          final tap = TapGestureRecognizer()
            ..onTap = () => launchUrl(Uri.parse(p.text), mode: LaunchMode.externalApplication);
          _taps.add(tap);
          spans.add(
            TextSpan(
              text: p.text,
              recognizer: tap,
              style: TextStyle(color: seenBlue, decoration: TextDecoration.underline),
            ),
          );
        default:
          spans.addAll(_marked(p.text, null));
      }
    }
    if (widget.trailingSpace > 0) {
      spans.add(WidgetSpan(child: SizedBox(width: widget.trailingSpace, height: 1)));
    }
    return Text.rich(
      TextSpan(children: spans),
      style: TextStyle(fontSize: 15.5, height: 1.4, color: AppColors.ink),
    );
  }
}

/// Drag a message to the right to reply, like popular chat apps.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({super.key, required this.child, required this.onReply, this.enabled = true});
  final Widget child;
  final VoidCallback onReply;
  final bool enabled;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply> with SingleTickerProviderStateMixin {
  static const _trigger = 64.0;
  late final _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 180));
  double _dx = 0;
  bool _buzzed = false;

  @override
  void initState() {
    super.initState();
    _back.addListener(() => setState(() => _dx = _dx * (1 - _back.value)));
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final p = (_dx / _trigger).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) {
        _back.stop();
        _buzzed = false;
      },
      onHorizontalDragUpdate: (d) {
        setState(() => _dx = (_dx + d.delta.dx).clamp(0.0, _trigger * 1.3));
        if (_dx >= _trigger && !_buzzed) {
          _buzzed = true;
          HapticFeedback.lightImpact();
        }
      },
      onHorizontalDragEnd: (_) {
        if (_dx >= _trigger) widget.onReply();
        _back.forward(from: 0);
      },
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned(
            left: 4,
            child: Opacity(
              opacity: p,
              child: Transform.scale(
                scale: 0.6 + 0.4 * p,
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(color: Color(0x1F000000), shape: BoxShape.circle),
                  child: const Icon(Icons.reply_rounded, size: 20, color: Colors.white),
                ),
              ),
            ),
          ),
          Transform.translate(offset: Offset(_dx, 0), child: widget.child),
        ],
      ),
    );
  }
}

/// The little corner on the first bubble of a run.
class _TailPainter extends CustomPainter {
  _TailPainter(this.color, this.mine);
  final Color color;
  final bool mine;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path();
    if (mine) {
      p
        ..moveTo(0, 0)
        ..lineTo(size.width, 0)
        ..quadraticBezierTo(size.width * 0.35, size.height * 0.25, 0, size.height)
        ..close();
    } else {
      p
        ..moveTo(size.width, 0)
        ..lineTo(0, 0)
        ..quadraticBezierTo(size.width * 0.65, size.height * 0.25, size.width, size.height)
        ..close();
    }
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TailPainter old) => old.color != color || old.mine != mine;
}

class _Meta extends StatelessWidget {
  const _Meta({required this.msg, required this.tick, this.light = false});
  final ChatMsg msg;
  final Tick? tick;
  final bool light;

  @override
  Widget build(BuildContext context) {
    final c = light ? Colors.white : AppColors.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (msg.editedAt != null && !msg.deleted)
          Text(
            'chat.edited'.tr(),
            style: TextStyle(fontSize: 11, color: c, fontStyle: FontStyle.italic),
          ),
        Text(chatClock(msg.at), style: TextStyle(fontSize: 11, color: c)),
        if (tick != null) ...[const SizedBox(width: 3), TickIcon(tick!, light: light)],
      ],
    );
  }
}

class TickIcon extends StatelessWidget {
  const TickIcon(this.tick, {super.key, this.light = false});
  final Tick tick;
  final bool light;

  @override
  Widget build(BuildContext context) {
    final grey = light ? Colors.white : AppColors.muted;
    return switch (tick) {
      Tick.pending => Icon(Icons.schedule_rounded, size: 13, color: grey),
      Tick.failed => Icon(Icons.error_outline_rounded, size: 14, color: AppColors.danger),
      Tick.sent => Icon(Icons.check_rounded, size: 16, color: grey),
      Tick.delivered => Icon(Icons.done_all_rounded, size: 16, color: grey),
      Tick.seen => Icon(
        Icons.done_all_rounded,
        size: 16,
        color: light ? const Color(0xFF8FD0FF) : seenBlue,
        semanticLabel: 'chat.seenByAll'.tr(),
      ),
    };
  }
}

/// A chat bubble with tail, reply quote, body, time/ticks inside, and reactions below.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.msg,
    required this.controller,
    required this.firstOfRun,
    required this.selected,
    required this.highlighted,
    required this.onTap,
    required this.onLongPress,
    required this.onReply,
    required this.onQuoteTap,
    required this.onReactionsTap,
    this.query,
  });

  final ChatMsg msg;
  final ChatController controller;
  final bool firstOfRun;
  final bool selected;
  final bool highlighted;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onReply;
  final ValueChanged<String> onQuoteTap;
  final VoidCallback onReactionsTap;
  final String? query;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final mine = msg.senderId == c.me;
    final myName = c.names[c.me];
    final mentioned =
        !mine && !msg.deleted && (msg.mentionAll || (myName != null && (msg.body?.contains('@$myName') ?? false)));
    final color = mine ? mineBubble : (mentioned ? AppColors.cream : AppColors.surface);
    final reacts = c.reactions[msg.id] ?? const {};
    final counts = <String, int>{};
    for (final e in reacts.values) {
      counts[e] = (counts[e] ?? 0) + 1;
    }
    final reply = c.byId(msg.replyTo);
    final tick = mine ? tickFor(msg, c.me, c.activeMembers, c.marks) : null;
    final isImage = msg.type == 'image' && !msg.deleted;
    final isVoice = msg.type == 'voice' && !msg.deleted;
    final maxW = MediaQuery.sizeOf(context).width * 0.8;
    // room on the last text line for "সম্পাদিত 10:12 ✓✓"
    final metaSpace = (msg.editedAt != null ? 52.0 : 0) + (mine ? 62.0 : 42.0);

    Widget body;
    if (msg.deleted) {
      body = Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.block_rounded, size: 16, color: AppColors.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                mine ? 'chat.deletedByYou'.tr() : 'chat.deleted'.tr(),
                style: TextStyle(fontSize: 14.5, fontStyle: FontStyle.italic, color: AppColors.muted),
              ),
            ),
            SizedBox(width: metaSpace),
          ],
        ),
      );
    } else if (isVoice) {
      body = Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: VoiceNote(msg: msg, controller: c, mine: mine),
      );
    } else if (isImage) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            children: [
              ChatImage(msg: msg, controller: c),
              if (msg.body == null)
                Positioned(
                  right: 6,
                  bottom: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(8)),
                    child: _Meta(msg: msg, tick: tick, light: true),
                  ),
                ),
            ],
          ),
          if (msg.body != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: MessageText(text: msg.body!, names: c.names.values, trailingSpace: metaSpace, query: query),
            ),
        ],
      );
    } else {
      body = MessageText(text: msg.body ?? '', names: c.names.values, trailingSpace: metaSpace, query: query);
    }

    final showMeta = !(isImage && msg.body == null);
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxW, minWidth: 90),
      padding: EdgeInsets.fromLTRB(isImage ? 3 : 9, isImage ? 3 : 5, isImage ? 3 : 9, isImage ? 3 : 5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(!mine && firstOfRun ? 0 : 10),
          topRight: Radius.circular(mine && firstOfRun ? 0 : 10),
          bottomLeft: const Radius.circular(10),
          bottomRight: const Radius.circular(10),
        ),
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 1, offset: Offset(0, 1))],
      ),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!mine && firstOfRun)
                Padding(
                  padding: EdgeInsets.fromLTRB(isImage ? 6 : 0, isImage ? 3 : 0, 0, 1),
                  child: Text(
                    c.displayName(msg.senderId ?? ''),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: nameColor(msg.senderId!)),
                  ),
                ),
              if (reply != null && !msg.deleted)
                GestureDetector(
                  onTap: () => onQuoteTap(reply.id),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    decoration: BoxDecoration(
                      color: mine ? AppColors.primary.withValues(alpha: 0.12) : AppColors.ink.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 4,
                            decoration: BoxDecoration(
                              color: reply.senderId == null ? AppColors.muted : nameColor(reply.senderId!),
                              borderRadius: const BorderRadius.horizontal(left: Radius.circular(7)),
                            ),
                          ),
                          Flexible(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 5, 10, 6),
                              child: QuotePreview(msg: reply, controller: c),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              body,
            ],
          ),
          if (showMeta)
            Positioned(
              right: isImage ? 4 : 0,
              bottom: 0,
              child: _Meta(msg: msg, tick: tick),
            ),
        ],
      ),
    );

    final withTail = Stack(
      clipBehavior: Clip.none,
      children: [
        bubble,
        if (firstOfRun)
          Positioned(
            top: 0,
            left: mine ? null : -7,
            right: mine ? -7 : null,
            child: CustomPaint(size: const Size(8, 11), painter: _TailPainter(color, mine)),
          ),
        if (counts.isNotEmpty)
          Positioned(
            bottom: -16,
            right: mine ? 10 : null,
            left: mine ? null : 10,
            child: GestureDetector(
              onTap: onReactionsTap,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: chatBg, width: 1.5),
                  boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 2, offset: Offset(0, 1))],
                ),
                child: Text(
                  [...counts.keys.take(3), if (reacts.length > 1) bnDigits(reacts.length)].join(' '),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ),
          ),
      ],
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      color: selected
          ? const Color(0x330F5E4A)
          : highlighted
          ? const Color(0x33FFC94D)
          : Colors.transparent,
      padding: EdgeInsets.fromLTRB(14, firstOfRun ? 6 : 1.5, 14, counts.isEmpty ? 1.5 : 18),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: SwipeToReply(
          enabled: !msg.deleted && !msg.pending && !msg.failed,
          onReply: onReply,
          child: GestureDetector(onTap: onTap, onLongPress: onLongPress, child: withTail),
        ),
      ),
    );
  }
}

/// Sender + one line of the replied-to message.
class QuotePreview extends StatelessWidget {
  const QuotePreview({super.key, required this.msg, required this.controller});
  final ChatMsg msg;
  final ChatController controller;

  @override
  Widget build(BuildContext context) {
    final who = msg.senderId == controller.me ? 'chat.you'.tr() : controller.displayName(msg.senderId ?? '');
    final (IconData? icon, String text) = msg.deleted
        ? (Icons.block_rounded, 'chat.deletedQuote'.tr())
        : switch (msg.type) {
            'image' => (Icons.photo_camera_rounded, msg.body ?? 'chat.photo'.tr()),
            'voice' => (Icons.mic_rounded, '${'chat.voiceMessage'.tr()} (${voiceLength(msg.duration ?? 0)})'),
            _ => (null, msg.body ?? ''),
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          who,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: msg.senderId == null ? AppColors.muted : nameColor(msg.senderId!),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 14, color: AppColors.muted), const SizedBox(width: 4)],
            Flexible(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: AppColors.body),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// "০:১৮" for a voice length in seconds.
String voiceLength(int seconds) => bnDigits('${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}');

/// Play/pause with a progress bar. Only one voice message plays at a time.
class VoiceNote extends StatefulWidget {
  const VoiceNote({super.key, required this.msg, required this.controller, required this.mine});
  final ChatMsg msg;
  final ChatController controller;
  final bool mine;

  @override
  State<VoiceNote> createState() => _VoiceNoteState();
}

class _VoiceNoteState extends State<VoiceNote> {
  static AudioPlayer? _current;
  AudioPlayer? _player;
  final _subs = <StreamSubscription<dynamic>>[];
  Duration _pos = Duration.zero;
  Duration? _len;
  bool _playing = false;
  bool _loading = false;

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    if (_current == _player) _current = null;
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player?.pause();
      return;
    }
    try {
      if (_current != null && _current != _player) await _current!.pause();
      var p = _player;
      if (p == null) {
        setState(() => _loading = true);
        p = AudioPlayer();
        _player = p;
        _subs
          ..add(p.onPositionChanged.listen((d) => mounted ? setState(() => _pos = d) : null))
          ..add(p.onDurationChanged.listen((d) => mounted ? setState(() => _len = d) : null))
          ..add(
            p.onPlayerStateChanged.listen((s) => mounted ? setState(() => _playing = s == PlayerState.playing) : null),
          )
          ..add(
            p.onPlayerComplete.listen((_) {
              if (mounted) setState(() => _pos = Duration.zero);
            }),
          );
        final local = widget.controller.localImage(widget.msg.id);
        if (local != null) {
          await p.setSource(BytesSource(local, mimeType: 'audio/mp4'));
        } else if (widget.msg.mediaPath != null) {
          await p.setSourceUrl(await widget.controller.imageUrl(widget.msg.mediaPath!));
        } else {
          return;
        }
      }
      _current = p;
      await p.resume();
    } catch (e) {
      debugPrint('voice play failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _len ?? Duration(seconds: widget.msg.duration ?? 0);
    final frac = total.inMilliseconds == 0 ? 0.0 : (_pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    // Idle: show the recorded length (the player's header estimate can be off).
    final shown = _playing || _pos > Duration.zero ? _pos.inSeconds : widget.msg.duration ?? total.inSeconds;
    return SizedBox(
      width: 230,
      child: Row(
        children: [
          SizedBox(
            width: 40,
            height: 40,
            child: _loading
                ? const Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator(strokeWidth: 2.2))
                : IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: _playing ? 'chat.pause'.tr() : 'chat.playVoice'.tr(),
                    onPressed: widget.msg.pending ? null : _toggle,
                    icon: Icon(
                      _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      size: 34,
                      color: AppColors.muted,
                    ),
                  ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 26,
                  child: LayoutBuilder(
                    builder: (_, box) => GestureDetector(
                      onTapDown: (d) {
                        if (_player == null || total == Duration.zero) return;
                        _player!.seek(total * (d.localPosition.dx / box.maxWidth).clamp(0.0, 1.0));
                      },
                      child: CustomPaint(
                        size: Size(box.maxWidth, 26),
                        painter: _WavePainter(
                          seed: widget.msg.id.hashCode,
                          progress: frac,
                          done: widget.mine ? AppColors.primary : seenBlue,
                        ),
                      ),
                    ),
                  ),
                ),
                Text(voiceLength(shown), style: TextStyle(fontSize: 11, color: AppColors.muted)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          CircleAvatar(
            radius: 16,
            backgroundColor: widget.mine ? AppColors.primary : nameColor(widget.msg.senderId ?? ''),
            child: const Icon(Icons.mic_rounded, size: 18, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({required this.seed, required this.progress, required this.done});
  final int seed;
  final double progress;
  final Color done;

  @override
  void paint(Canvas canvas, Size size) {
    const bar = 3.0, gap = 2.0;
    final n = (size.width / (bar + gap)).floor();
    var s = seed & 0x7fffffff;
    for (var i = 0; i < n; i++) {
      s = (s * 1103515245 + 12345) & 0x7fffffff;
      final h = size.height * (0.25 + (s % 70) / 100);
      final x = i * (bar + gap);
      final paint = Paint()..color = (i / n) <= progress ? done : AppColors.outline;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, (size.height - h) / 2, bar, h), const Radius.circular(1.5)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.progress != progress || old.done != done;
}

class ChatImage extends StatelessWidget {
  const ChatImage({super.key, required this.msg, required this.controller});
  final ChatMsg msg;
  final ChatController controller;

  @override
  Widget build(BuildContext context) {
    final local = controller.localImage(msg.id);
    Widget frame(Widget child) => ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(width: 250, height: 250, child: child),
    );
    final placeholder = ColoredBox(
      color: AppColors.field,
      child: Center(child: Icon(Icons.image_outlined, color: AppColors.muted, size: 32)),
    );
    if (local != null) {
      return frame(
        Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(local, fit: BoxFit.cover),
            if (msg.pending) const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5)),
          ],
        ),
      );
    }
    final path = msg.mediaPath;
    if (path == null) return frame(placeholder);
    return FutureBuilder<String>(
      future: controller.imageUrl(path),
      builder: (context, snap) {
        if (!snap.hasData) return frame(placeholder);
        final who = msg.senderId == controller.me ? 'chat.you'.tr() : firstName(controller.displayName(msg.senderId ?? ''));
        return GestureDetector(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ImageViewer(url: snap.data!, title: who, subtitle: chatClock(msg.at), tag: msg.id),
            ),
          ),
          child: Hero(
            tag: msg.id,
            child: frame(
              Image.network(
                snap.data!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
                loadingBuilder: (_, child, p) => p == null ? child : placeholder,
              ),
            ),
          ),
        );
      },
    );
  }
}

class ImageViewer extends StatelessWidget {
  const ImageViewer({super.key, required this.url, required this.title, required this.subtitle, required this.tag});
  final String url;
  final String title;
  final String subtitle;
  final String tag;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 16, color: Colors.white)),
          Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.white70)),
        ],
      ),
    ),
    body: Center(
      child: Hero(
        tag: tag,
        child: InteractiveViewer(maxScale: 5, child: Image.network(url)),
      ),
    ),
  );
}
