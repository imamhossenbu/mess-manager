import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart' show initialOf;
import 'chat_bubble.dart';
import 'chat_data.dart';
import 'chat_sheets.dart';

const maxVoiceSeconds = 300;

enum _Rec { idle, holding, locked }

/// Message box: text with @mentions and emoji, photos, hold-to-record voice, reply and edit.
class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.text,
    required this.focus,
    required this.replyTo,
    required this.editing,
    required this.onCancelReply,
    required this.onCancelEdit,
    required this.onSent,
  });

  final ChatController controller;
  final TextEditingController text;
  final FocusNode focus;
  final ChatMsg? replyTo;
  final ChatMsg? editing;
  final VoidCallback onCancelReply;
  final VoidCallback onCancelEdit;
  final VoidCallback onSent;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  String? _query;
  bool _emoji = false;

  final _rec = AudioRecorder();
  _Rec _state = _Rec.idle;
  DateTime? _recStart;
  Timer? _ticker;
  int _seconds = 0;
  double _dragX = 0;
  double _dragY = 0;

  ChatController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    widget.text.addListener(_onText);
    widget.focus.addListener(() {
      if (widget.focus.hasFocus && _emoji) setState(() => _emoji = false);
    });
  }

  @override
  void dispose() {
    widget.text.removeListener(_onText);
    _ticker?.cancel();
    _rec.dispose();
    super.dispose();
  }

  void _onText() {
    final q = mentionQuery(widget.text.text, widget.text.selection.baseOffset);
    if (widget.text.text.trim().isNotEmpty && widget.editing == null) c.typing();
    setState(() => _query = q);
  }

  void _pickMention(String name) {
    final t = widget.text.text;
    final cur = widget.text.selection.baseOffset;
    final at = t.substring(0, cur).lastIndexOf('@');
    widget.text.value = TextEditingValue(
      text: '${t.substring(0, at)}@$name ${t.substring(cur)}',
      selection: TextSelection.collapsed(offset: at + name.length + 2),
    );
  }

  void _insert(String s) {
    final t = widget.text.text;
    final sel = widget.text.selection;
    final start = sel.isValid ? sel.start : t.length;
    final end = sel.isValid ? sel.end : t.length;
    widget.text.value = TextEditingValue(
      text: t.replaceRange(start, end, s),
      selection: TextSelection.collapsed(offset: start + s.length),
    );
  }

  void _toggleEmoji() {
    if (_emoji) {
      setState(() => _emoji = false);
      widget.focus.requestFocus();
    } else {
      widget.focus.unfocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      setState(() => _emoji = true);
    }
  }

  Future<void> _send() async {
    final text = widget.text.text;
    if (text.trim().isEmpty) return;
    final editing = widget.editing;
    if (editing != null) {
      try {
        await c.edit(editing, text);
        widget.text.clear();
        widget.onCancelEdit();
      } catch (e) {
        if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
      }
      return;
    }
    final reply = widget.replyTo?.id;
    widget.text.clear();
    widget.onCancelReply();
    widget.onSent();
    await c.send(text: text, replyTo: reply);
  }

  Future<void> _attach({ImageSource? direct}) async {
    var source = direct;
    if (source == null) {
      widget.focus.unfocus();
      source = await showModalBottomSheet<ImageSource>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _AttachOption(
                  icon: Icons.photo_camera_rounded,
                  label: 'Camera',
                  color: const Color(0xFFD6336C),
                  onTap: () => Navigator.pop(ctx, ImageSource.camera),
                ),
                _AttachOption(
                  icon: Icons.photo_library_rounded,
                  label: 'Gallery',
                  color: const Color(0xFF7C3AED),
                  onTap: () => Navigator.pop(ctx, ImageSource.gallery),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (source == null) return;
    try {
      final f = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 75);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      final caption = widget.text.text;
      final reply = widget.replyTo?.id;
      widget.text.clear();
      widget.onCancelReply();
      widget.onSent();
      await c.send(text: caption, replyTo: reply, image: bytes, png: f.name.toLowerCase().endsWith('.png'));
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  // ---------------------------------------------------------------- voice
  Future<void> _startRec() async {
    try {
      if (!await _rec.hasPermission()) {
        if (mounted) showSnack(context, 'chat.composer.micPermission'.tr(), kind: ToastKind.error);
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/voice_${DateTime.now().microsecondsSinceEpoch}.m4a';
      await _rec.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 48000, sampleRate: 44100, numChannels: 1),
        path: path,
      );
      HapticFeedback.mediumImpact();
      setState(() {
        _state = _Rec.holding;
        _recStart = DateTime.now();
        _seconds = 0;
        _dragX = 0;
        _dragY = 0;
      });
      _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        final s = DateTime.now().difference(_recStart!).inSeconds;
        if (s != _seconds) setState(() => _seconds = s);
        if (s >= maxVoiceSeconds) _stopRec(send: true);
      });
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  Future<void> _stopRec({required bool send}) async {
    if (_state == _Rec.idle) return;
    _ticker?.cancel();
    final secs = _recStart == null ? 0 : DateTime.now().difference(_recStart!).inMilliseconds / 1000;
    setState(() => _state = _Rec.idle);
    try {
      if (!send) {
        await _rec.cancel();
        HapticFeedback.lightImpact();
        return;
      }
      final path = await _rec.stop();
      if (path == null) return;
      final file = File(path);
      if (secs < 1) {
        await file.delete().catchError((_) => file);
        if (mounted) showSnack(context, 'chat.composer.holdToRecord'.tr());
        return;
      }
      final bytes = await file.readAsBytes();
      await file.delete().catchError((_) => file);
      final reply = widget.replyTo?.id;
      widget.onCancelReply();
      widget.onSent();
      await c.send(voice: bytes, seconds: secs.round(), replyTo: reply);
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _query;
    final options = q == null || widget.editing != null
        ? const <(String, String)>[]
        : [
            for (final e in c.activeNames.entries)
              if (e.value.toLowerCase().contains(q.toLowerCase())) (e.key, e.value),
            if (mentionAllWord.toLowerCase().contains(q.toLowerCase())) ('', mentionAllWord),
          ];
    final hasText = widget.text.text.trim().isNotEmpty;
    final reply = widget.replyTo;
    final editing = widget.editing;
    final recording = _state != _Rec.idle;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (options.isNotEmpty) _mentionList(options),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 1, offset: Offset(0, 1))],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if ((reply != null || editing != null) && !recording) _contextBar(reply, editing),
                      if (recording) _recordingBar() else _inputRow(hasText, editing != null),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _actionButton(hasText, editing != null),
            ],
          ),
        ),
        if (_emoji && !recording) EmojiGrid(onPick: _insert, height: 260),
      ],
    );
  }

  Widget _mentionList(List<(String, String)> options) => Container(
    margin: const EdgeInsets.fromLTRB(8, 0, 60, 4),
    constraints: const BoxConstraints(maxHeight: 220),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      boxShadow: const [BoxShadow(color: Color(0x24000000), blurRadius: 14, offset: Offset(0, 4))],
    ),
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 4),
      children: [
        for (final (id, name) in options)
          InkWell(
            onTap: () => _pickMention(name),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: id.isEmpty ? AppColors.lineSoft : nameColor(id).withValues(alpha: 0.15),
                    child: Text(
                      id.isEmpty ? 'chat.composer.allShort'.tr() : initialOf(name),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: id.isEmpty ? AppColors.ink : nameColor(id),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(id.isEmpty ? 'chat.composer.notifyAll'.tr(namedArgs: {'word': mentionAllWord}) : name, style: const TextStyle(fontSize: 15)),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _contextBar(ChatMsg? reply, ChatMsg? editing) => Container(
    margin: const EdgeInsets.fromLTRB(5, 5, 5, 0),
    decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(10)),
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 4,
            decoration: BoxDecoration(
              color: editing != null
                  ? AppColors.primary
                  : (reply!.senderId == null ? AppColors.muted : nameColor(reply.senderId!)),
              borderRadius: const BorderRadius.horizontal(left: Radius.circular(10)),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 0, 6),
              child: editing != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'chat.composer.editing'.tr(),
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.primary),
                        ),
                        Text(
                          editing.body ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, color: AppColors.body),
                        ),
                      ],
                    )
                  : QuotePreview(msg: reply!, controller: c),
            ),
          ),
          IconButton(
            tooltip: editing != null ? 'chat.composer.cancelEdit'.tr() : 'chat.composer.cancelReply'.tr(),
            icon: Icon(Icons.close_rounded, size: 20, color: AppColors.muted),
            onPressed: () {
              if (editing != null) {
                widget.text.clear();
                widget.onCancelEdit();
              } else {
                widget.onCancelReply();
              }
            },
          ),
        ],
      ),
    ),
  );

  Widget _inputRow(bool hasText, bool editing) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      IconButton(
        tooltip: _emoji ? 'Keyboard' : 'Emoji',
        icon: Icon(_emoji ? Icons.keyboard_alt_outlined : Icons.emoji_emotions_outlined, color: AppColors.muted),
        onPressed: _toggleEmoji,
      ),
      Expanded(
        child: TextField(
          controller: widget.text,
          focusNode: widget.focus,
          minLines: 1,
          maxLines: 6,
          maxLength: 4000,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          style: const TextStyle(fontSize: 16.5),
          decoration: const InputDecoration(
            hintText: 'Message',
            counterText: '',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 13),
          ),
        ),
      ),
      if (!editing) ...[
        IconButton(
          tooltip: 'chat.composer.sendPhoto'.tr(),
          icon: Transform.rotate(angle: -0.6, child: Icon(Icons.attach_file_rounded, color: AppColors.muted)),
          onPressed: _attach,
        ),
        if (!hasText)
          IconButton(
            tooltip: 'Camera',
            icon: Icon(Icons.photo_camera_outlined, color: AppColors.muted),
            onPressed: () => _attach(direct: ImageSource.camera),
          ),
      ],
    ],
  );

  Widget _recordingBar() {
    final locked = _state == _Rec.locked;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          const SizedBox(width: 14),
          _BlinkDot(),
          const SizedBox(width: 8),
          Text(voiceLength(_seconds), style: const TextStyle(fontSize: 16, fontFeatures: [])),
          const Spacer(),
          if (locked)
            TextButton(
              onPressed: () => _stopRec(send: false),
              child: Text(
                'common.cancel'.tr(),
                style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600),
              ),
            )
          else
            Opacity(
              opacity: (1 + _dragX / 140).clamp(0.2, 1.0),
              child: Transform.translate(
                offset: Offset(_dragX.clamp(-120, 0), 0),
                child: Row(
                  children: [
                    Icon(Icons.chevron_left_rounded, color: AppColors.muted),
                    Text('chat.composer.slideToCancel'.tr(), style: TextStyle(color: AppColors.muted)),
                  ],
                ),
              ),
            ),
          const SizedBox(width: 10),
        ],
      ),
    );
  }

  Widget _actionButton(bool hasText, bool editing) {
    if (hasText || editing) {
      return _RoundButton(
        icon: editing ? Icons.check_rounded : Icons.send_rounded,
        tooltip: editing ? 'chat.composer.save'.tr() : 'chat.composer.send'.tr(),
        onTap: _send,
      );
    }
    if (_state == _Rec.locked) {
      return _RoundButton(icon: Icons.send_rounded, tooltip: 'chat.composer.sendVoice'.tr(), onTap: () => _stopRec(send: true));
    }
    final holding = _state == _Rec.holding;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.bottomCenter,
      children: [
        if (holding)
          Positioned(
            bottom: 64 - _dragY.clamp(-60, 0) * 0.3,
            child: Container(
              width: 40,
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [BoxShadow(color: Color(0x24000000), blurRadius: 8)],
              ),
              child: Column(
                children: [
                  Icon(Icons.lock_outline_rounded, size: 18, color: AppColors.muted),
                  Icon(Icons.keyboard_arrow_up_rounded, size: 18, color: AppColors.muted),
                ],
              ),
            ),
          ),
        GestureDetector(
          onTap: () => showSnack(context, 'chat.composer.holdToRecordRelease'.tr()),
          onLongPressStart: (_) => _startRec(),
          onLongPressMoveUpdate: (d) {
            if (_state != _Rec.holding) return;
            setState(() {
              _dragX = d.offsetFromOrigin.dx;
              _dragY = d.offsetFromOrigin.dy;
            });
            if (_dragX < -120) {
              _stopRec(send: false);
            } else if (_dragY < -70) {
              HapticFeedback.mediumImpact();
              setState(() => _state = _Rec.locked);
            }
          },
          onLongPressEnd: (_) {
            if (_state == _Rec.holding) _stopRec(send: true);
          },
          child: AnimatedScale(
            scale: holding ? 1.35 : 1,
            duration: const Duration(milliseconds: 150),
            child: _RoundButton(icon: Icons.mic_rounded, tooltip: 'chat.composer.micTooltip'.tr()),
          ),
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    child: Material(
      color: AppColors.primary,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: 48, height: 48, child: Icon(icon, color: Colors.white, size: 22)),
      ),
    ),
  );
}

class _AttachOption extends StatelessWidget {
  const _AttachOption({required this.icon, required this.label, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(16),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: color,
            child: Icon(icon, color: Colors.white, size: 26),
          ),
          const SizedBox(height: 6),
          Text(label, style: const TextStyle(fontSize: 13)),
        ],
      ),
    ),
  );
}

class _BlinkDot extends StatefulWidget {
  @override
  State<_BlinkDot> createState() => _BlinkDotState();
}

class _BlinkDotState extends State<_BlinkDot> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..repeat(reverse: true);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _a,
    child: Icon(Icons.mic_rounded, color: AppColors.danger, size: 22),
  );
}
