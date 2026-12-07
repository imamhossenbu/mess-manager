import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart' show initialOf;
import 'chat_bubble.dart';
import 'chat_data.dart';

/// Common emoji for the picker (reactions "+" and the composer's emoji panel).
const emojiGrid = [
  '😀', '😃', '😄', '😁', '😆', '😅', '😂', '🤣', '😊', '😇', '🙂', '😉', '😍', '🥰', '😘', '😋', //
  '😛', '😜', '🤪', '😎', '🤩', '🥳', '😏', '😒', '😞', '😔', '😟', '😕', '🙁', '😣', '😖', '😫', //
  '😩', '🥺', '😢', '😭', '😤', '😠', '😡', '🤯', '😳', '🥵', '🥶', '😱', '😨', '😰', '😥', '😓', //
  '🤗', '🤔', '🤭', '🤫', '😶', '😐', '😑', '😬', '🙄', '😯', '😮', '😲', '🥱', '😴', '🤤', '😪', //
  '🤐', '🤢', '🤮', '🤧', '😷', '🤒', '🤕', '🤑', '🤠', '👍', '👎', '👌', '✌️', '🤞', '🤝', '🙏', //
  '👏', '🙌', '💪', '👋', '🤙', '👉', '👈', '☝️', '👇', '✋', '❤️', '🧡', '💛', '💚', '💙', '💜', //
  '🖤', '💔', '💯', '🔥', '✨', '🎉', '🎊', '💥', '⭐', '✅', '❌', '⚠️', '❓', '❗', '💰', '💸', //
  '🍚', '🍛', '🍗', '🍖', '🐟', '🥚', '🥔', '🍅', '🧅', '🥬', '🍆', '🥘', '🍲', '🍜', '🍞', '☕', //
  '🍵', '🥤', '🍌', '🍎', '🥭', '🍉', '🛒', '🏠', '🛏️', '🚿', '💡', '🔌', '📱', '⏰', '📅', '🕌', //
];

/// Grid of emoji; tapping one calls [onPick].
class EmojiGrid extends StatelessWidget {
  const EmojiGrid({super.key, required this.onPick, this.height = 280});
  final ValueChanged<String> onPick;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: GridView.builder(
      padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 46),
      itemCount: emojiGrid.length,
      itemBuilder: (_, i) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => onPick(emojiGrid[i]),
        child: Center(child: Text(emojiGrid[i], style: const TextStyle(fontSize: 26))),
      ),
    ),
  );
}

Future<String?> pickEmoji(BuildContext context) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  builder: (ctx) => SafeArea(child: EmojiGrid(height: 320, onPick: (e) => Navigator.pop(ctx, e))),
);

/// Who reacted with what. Tapping your own row removes your reaction.
Future<void> showReactions(BuildContext context, ChatController c, ChatMsg m) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => ListenableBuilder(
      listenable: c,
      builder: (ctx, _) {
        final r = c.reactions[m.id] ?? const {};
        final counts = <String, int>{};
        for (final e in r.values) {
          counts[e] = (counts[e] ?? 0) + 1;
        }
        final rows = r.entries.toList()..sort((a, b) => a.key == c.me ? -1 : (b.key == c.me ? 1 : 0));
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Text(
                  'সব ${bnDigits(r.length)}   ${counts.entries.map((e) => '${e.key} ${bnDigits(e.value)}').join('   ')}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              const Divider(height: 1, color: Color(0xFFEEF1EE)),
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('কোনো reaction নেই', style: TextStyle(color: AppColors.muted)),
                ),
              for (final e in rows)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: nameColor(e.key).withValues(alpha: 0.15),
                    child: Text(
                      initialOf(c.names[e.key] ?? '?'),
                      style: TextStyle(color: nameColor(e.key), fontWeight: FontWeight.w700),
                    ),
                  ),
                  title: Text(e.key == c.me ? 'আপনি' : (c.names[e.key] ?? 'সাবেক সদস্য')),
                  subtitle: e.key == c.me ? const Text('সরাতে চাপুন') : null,
                  trailing: Text(e.value, style: const TextStyle(fontSize: 24)),
                  onTap: e.key == c.me
                      ? () {
                          c.react(m, e.value).catchError((_) {});
                          Navigator.pop(ctx);
                        }
                      : null,
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    ),
  );
}

/// "Message info": who has seen and who has only received my message.
Future<void> showMessageInfo(BuildContext context, ChatController c, ChatMsg m) {
  String when(DateTime t) {
    final today = DateTime.now();
    final day = chatDayLabel(t, today);
    return '$day, ${chatClock(t)}';
  }

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => ListenableBuilder(
      listenable: c,
      builder: (ctx, _) {
        final r = c.readersOf(m);
        final waiting = c.activeMembers.length - 1 - r.seen.length - r.delivered.length;
        Widget person(String u, DateTime t) => ListTile(
          dense: true,
          leading: CircleAvatar(
            radius: 18,
            backgroundColor: nameColor(u).withValues(alpha: 0.15),
            child: Text(
              initialOf(c.names[u] ?? '?'),
              style: TextStyle(color: nameColor(u), fontWeight: FontWeight.w700),
            ),
          ),
          title: Text(c.names[u] ?? '', style: const TextStyle(fontSize: 15)),
          trailing: Text(when(t), style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
        );
        Widget head(String text, Tick tick) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 2),
          child: Row(
            children: [
              TickIcon(tick),
              const SizedBox(width: 6),
              Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
        );
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
          child: SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(18, 0, 18, 6),
                  child: Text('Message info', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: mineBubble, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      m.body ?? (m.type == 'image' ? '📷 ছবি' : '🎤 Voice message'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                head('দেখেছে', Tick.seen),
                if (r.seen.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(18, 4, 18, 4),
                    child: Text('এখনো কেউ দেখেনি', style: TextStyle(color: AppColors.muted)),
                  ),
                for (final (u, t) in r.seen) person(u, t),
                head('পৌঁছেছে', Tick.delivered),
                if (r.delivered.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(18, 4, 18, 4),
                    child: Text('—', style: TextStyle(color: AppColors.muted)),
                  ),
                for (final (u, t) in r.delivered) person(u, t),
                if (waiting > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                    child: Text(
                      '${bnDigits(waiting)} জনের কাছে এখনো পৌঁছায়নি',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Report a message to the app admins (anonymous to the mess).
class ReportSheet extends ConsumerStatefulWidget {
  const ReportSheet({super.key, required this.target, required this.msg, required this.controller});
  final String target;
  final ChatMsg msg;
  final ChatController controller;

  @override
  ConsumerState<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<ReportSheet> {
  int _reason = 0;
  final _details = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final d = _details.text.trim();
      await widget.controller.report(widget.msg, reportReasons[_reason].$1, d.isEmpty ? null : d);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, friendlyError(e), kind: ToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(18, 0, 18, 20 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Report করুন', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        Text(widget.target, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
        const SizedBox(height: 12),
        for (var i = 0; i < reportReasons.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _reason = i),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: _reason == i ? AppColors.dueSoft : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _reason == i ? AppColors.due : AppColors.field, width: 1.5),
                ),
                child: Row(
                  children: [
                    Icon(
                      _reason == i ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      size: 20,
                      color: _reason == i ? AppColors.due : AppColors.field,
                    ),
                    const SizedBox(width: 10),
                    Text(reportReasons[i].$2, style: const TextStyle(fontSize: 15)),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        TextField(
          controller: _details,
          minLines: 2,
          maxLines: 3,
          maxLength: 500,
          decoration: const InputDecoration(hintText: 'আর কিছু বলতে চাইলে লিখুন (ঐচ্ছিক)', counterText: ''),
        ),
        const SizedBox(height: 10),
        const Text(
          'Report যাবে app-এর admin-এর কাছে। কে report করেছে, তা mess-এর কেউ জানবে না।',
          style: TextStyle(fontSize: 13, color: AppColors.muted),
        ),
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.due),
          onPressed: _busy ? null : _send,
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                )
              : const Text('Report পাঠান'),
        ),
      ],
    ),
  );
}
