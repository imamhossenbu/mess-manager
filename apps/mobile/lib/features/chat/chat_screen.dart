import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart' show initialOf, firstName;
import '../session/session_controller.dart';
import 'chat_bubble.dart';
import 'chat_composer.dart';
import 'chat_data.dart';
import 'chat_sheets.dart';

/// Mess initials for the header avatar: "সবুজ ছায়া মেস" -> "সছ".
String messInitials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty && w != 'মেস' && w != 'Mess').toList();
  if (words.isEmpty) return initialOf(name);
  return words.take(2).map((w) => String.fromCharCode(w.runes.first)).join();
}

/// "তানভীর" -> "তানভীরের", "নাঈমা" -> "নাঈমার".
String bnPossessiveName(String name) {
  if (name.isEmpty) return name;
  const vowels = 'ািীুূৃেৈোৌ';
  return vowels.contains(name[name.length - 1]) ? '$nameর' : '$nameের';
}

/// The mess group chat, shown as the চ্যাট tab.
class ChatTab extends ConsumerStatefulWidget {
  const ChatTab({super.key, required this.active});
  final bool active;

  @override
  ConsumerState<ChatTab> createState() => _ChatTabState();
}

class _ChatTabState extends ConsumerState<ChatTab> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};

  ChatMsg? _replyTo;
  ChatMsg? _editing;
  ChatMsg? _selected;
  String? _highlight;
  Timer? _highlightTimer;
  OverlayEntry? _reactBar;

  bool _searching = false;
  final _search = TextEditingController();
  int _hit = 0;

  bool _showDown = false;
  int _builtMax = 0;

  ChatController get c => ref.read(chatProvider);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    if (widget.active) _activate(true);
  }

  @override
  void didUpdateWidget(ChatTab old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      _activate(widget.active);
      if (!widget.active) {
        _focus.unfocus();
        _clearSelection();
      }
    }
  }

  void _activate(bool on) {
    // not during build: marking seen notifies listeners
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) c.setActive(on);
    });
  }

  @override
  void dispose() {
    _reactBar?.remove();
    _highlightTimer?.cancel();
    _text.dispose();
    _search.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_reactBar != null) _clearSelection();
    if (_scroll.position.extentAfter < 400) c.loadOlder();
    final down = _scroll.offset > 400;
    if (down != _showDown) setState(() => _showDown = down);
  }

  void _toBottom() {
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  GlobalKey _keyFor(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  // ------------------------------------------------------------ selection
  void _select(ChatMsg m) {
    if (m.isSystem || m.pending) return;
    if (m.failed) {
      _retry(m);
      return;
    }
    HapticFeedback.selectionClick();
    _focus.unfocus();
    _reactBar?.remove();
    _reactBar = null;
    setState(() => _selected = m);
    if (!m.deleted) WidgetsBinding.instance.addPostFrameCallback((_) => _showReactBar(m));
  }

  void _clearSelection() {
    _reactBar?.remove();
    _reactBar = null;
    if (_selected != null && mounted) setState(() => _selected = null);
  }

  void _showReactBar(ChatMsg m) {
    if (!mounted || _selected?.id != m.id) return;
    final box = _keyFor(m.id).currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return;
    final overlay = Overlay.of(context);
    final top = box.localToGlobal(Offset.zero).dy;
    final screenW = MediaQuery.sizeOf(context).width;
    final mine = m.senderId == c.me;
    final myEmoji = c.reactions[m.id]?[c.me];
    final y = top < 170 ? top + box.size.height + 4 : top - 54;
    _reactBar = OverlayEntry(
      builder: (_) => Positioned(
        top: y,
        left: mine ? null : 12,
        right: mine ? 12 : null,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.6, end: 1),
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutBack,
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(28),
            color: Colors.white,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: screenW - 24),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final e in chatReactions)
                      InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _react(m, e),
                        child: Container(
                          width: 42,
                          height: 42,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: myEmoji == e ? const Color(0xFFE3E8E4) : null,
                          ),
                          child: Text(e, style: const TextStyle(fontSize: 26)),
                        ),
                      ),
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () async {
                        _reactBar?.remove();
                        _reactBar = null;
                        final e = await pickEmoji(context);
                        if (e != null) {
                          _react(m, e);
                        } else {
                          _clearSelection();
                        }
                      },
                      child: Container(
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFEEF1EE)),
                        child: const Icon(Icons.add_rounded, color: AppColors.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_reactBar!);
  }

  Future<void> _react(ChatMsg m, String e) async {
    _clearSelection();
    try {
      await c.react(m, e);
    } catch (err) {
      if (mounted) showSnack(context, friendlyError(err), kind: ToastKind.error);
    }
  }

  Future<void> _retry(ChatMsg m) async {
    final again = await showConfirmDialog(
      context,
      title: 'Message যায়নি',
      message: 'আবার পাঠাবেন? "মুছে দিন" চাপলে message-টা বাদ যাবে।',
      confirmLabel: 'আবার পাঠান',
      cancelLabel: 'মুছে দিন',
    );
    if (again) {
      c.retry(m);
    } else {
      c.discard(m);
    }
  }

  void _reply(ChatMsg m) {
    _clearSelection();
    setState(() {
      _editing = null;
      _replyTo = m;
    });
    _focus.requestFocus();
  }

  void _startEdit(ChatMsg m) {
    _clearSelection();
    setState(() {
      _replyTo = null;
      _editing = m;
    });
    _text.value = TextEditingValue(
      text: m.body ?? '',
      selection: TextSelection.collapsed(offset: (m.body ?? '').length),
    );
    _focus.requestFocus();
  }

  Future<void> _copy(ChatMsg m) async {
    _clearSelection();
    await Clipboard.setData(ClipboardData(text: m.body ?? ''));
    if (mounted) showSnack(context, 'Message copy হয়েছে');
  }

  Future<void> _delete(ChatMsg m) async {
    _clearSelection();
    final mine = m.senderId == c.me;
    final ok = await showConfirmDialog(
      context,
      title: 'Message মুছবেন?',
      message: mine
          ? 'সবার কাছ থেকে মুছে যাবে। সেখানে লেখা থাকবে "এই message মুছে ফেলা হয়েছে"।'
          : 'Manager হিসেবে মুছছেন। সবার কাছ থেকে মুছে যাবে।',
      confirmLabel: 'সবার জন্য মুছুন',
      danger: true,
    );
    if (!ok) return;
    try {
      await c.delete(m);
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  Future<void> _report(ChatMsg m) async {
    _clearSelection();
    final who = firstName(c.names[m.senderId] ?? '');
    final b = m.body;
    final preview = b == null
        ? (m.type == 'voice' ? 'voice message' : 'ছবি')
        : '"${b.length > 40 ? '${b.substring(0, 40)}…' : b}"';
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ReportSheet(target: '${bnPossessiveName(who)} message: $preview', msg: m, controller: c),
    );
    if (sent == true && mounted) showSnack(context, 'Report পাঠানো হয়েছে, admin দেখবে');
  }

  // ------------------------------------------------------------ jumping
  /// Scrolls to a message (loading older pages if needed) and flashes it.
  Future<void> _jumpTo(String id) async {
    _clearSelection();
    final step = MediaQuery.sizeOf(context).height * 0.7;
    for (var tries = 0; tries < 40 && mounted; tries++) {
      final ctx = _keys[id]?.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(ctx, alignment: 0.4, duration: const Duration(milliseconds: 300));
        _flash(id);
        return;
      }
      final idx = c.messages.indexWhere((m) => m.id == id);
      if (idx < 0) {
        if (!c.hasMore) break;
        await c.loadOlder();
        continue;
      }
      // the list is newest-first: a bigger position means further up
      final pos = c.messages.length - 1 - idx;
      final target = pos > _builtMax ? _scroll.offset + step : _scroll.offset - step;
      await _scroll.animateTo(
        target.clamp(0, _scroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 120),
        curve: Curves.linear,
      );
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    if (mounted) showSnack(context, 'Message-টা খুঁজে পাওয়া যায়নি');
  }

  void _flash(String id) {
    _highlightTimer?.cancel();
    setState(() => _highlight = id);
    _highlightTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _highlight = null);
    });
  }

  // ------------------------------------------------------------ search
  List<ChatMsg> get _hits {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return c.messages.reversed
        .where((m) => !m.deleted && !m.isSystem && (m.body?.toLowerCase().contains(q) ?? false))
        .toList();
  }

  void _goHit(int i) {
    final hits = _hits;
    if (hits.isEmpty) return;
    setState(() => _hit = i.clamp(0, hits.length - 1));
    _jumpTo(hits[_hit].id);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final ctl = ref.watch(chatProvider);
    final enabled = s.config?.feature('chat') ?? true;

    return PopScope(
      canPop: _selected == null && !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selected != null) _clearSelection();
        if (_searching) setState(() => _searching = false);
      },
      child: Container(
        color: chatBg,
        child: Column(
          children: [
            if (_selected != null) _selectionBar(_selected!, s) else if (_searching) _searchBar() else _header(s, ctl),
            Expanded(
              child: !enabled
                  ? const Center(
                      child: Text('Chat এখন বন্ধ আছে', style: TextStyle(color: AppColors.muted)),
                    )
                  : ctl.loading
                  ? const Center(child: CircularProgressIndicator())
                  : ctl.error != null && ctl.messages.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Chat load হয়নি', style: TextStyle(color: AppColors.muted)),
                          const SizedBox(height: 8),
                          OutlinedButton(onPressed: ctl.reload, child: const Text('আবার চেষ্টা করুন')),
                        ],
                      ),
                    )
                  : Stack(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: () {
                            _focus.unfocus();
                            _clearSelection();
                          },
                          child: ctl.messages.isEmpty ? _empty() : _list(ctl),
                        ),
                        if (_showDown)
                          Positioned(
                            right: 12,
                            bottom: 10,
                            child: Badge(
                              isLabelVisible: ctl.unread > 0,
                              label: Text(bnDigits(ctl.unread)),
                              backgroundColor: AppColors.primary,
                              child: Material(
                                color: Colors.white,
                                shape: const CircleBorder(),
                                elevation: 3,
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: _toBottom,
                                  child: const SizedBox(
                                    width: 42,
                                    height: 42,
                                    child: Icon(Icons.keyboard_double_arrow_down_rounded, color: AppColors.muted),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            if (enabled)
              ChatComposer(
                controller: ctl,
                text: _text,
                focus: _focus,
                replyTo: _replyTo,
                editing: _editing,
                onCancelReply: () => setState(() => _replyTo = null),
                onCancelEdit: () => setState(() => _editing = null),
                onSent: () {
                  ctl.unreadSince = null;
                  _toBottom();
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _empty() => const Center(
    child: Padding(
      padding: EdgeInsets.all(32),
      child: Text(
        'এখনো কেউ কিছু লেখেনি।\nপ্রথম message আপনিই দিন! 👋',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.muted, height: 1.5),
      ),
    ),
  );

  Widget _header(SessionController s, ChatController ctl) {
    final m = s.membership!;
    final typing = ctl.typingNames;
    final others = ctl.activeMembers.where((u) => u != ctl.me).map((u) => firstName(ctl.names[u] ?? '')).toList();
    return Container(
      color: AppColors.primary,
      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: AppColors.mint,
            child: Text(
              messInitials(m.messName),
              style: const TextStyle(color: Color(0xFF0A2E24), fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.messName,
                  style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w600),
                ),
                Text(
                  typing.isNotEmpty
                      ? '${typing.map(firstName).join(', ')} লিখছে…'
                      : (others.isEmpty ? 'শুধু আপনি' : 'আপনি, ${others.join(', ')}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: typing.isNotEmpty ? AppColors.mint : const Color(0xD9FFFFFF), fontSize: 12.5),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Message খুঁজুন',
            icon: const Icon(Icons.search_rounded, color: Colors.white),
            onPressed: () => setState(() {
              _searching = true;
              _search.clear();
              _hit = 0;
            }),
          ),
        ],
      ),
    );
  }

  Widget _selectionBar(ChatMsg m, SessionController s) {
    final mine = m.senderId == c.me;
    final canDelete = !m.deleted && (mine || s.membership!.isManager);
    return Container(
      color: AppColors.primaryDark,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: IconTheme(
        data: const IconThemeData(color: Colors.white),
        child: Row(
          children: [
            IconButton(tooltip: 'বন্ধ', icon: const Icon(Icons.close_rounded), onPressed: _clearSelection),
            const Spacer(),
            if (!m.deleted)
              IconButton(tooltip: 'Reply', icon: const Icon(Icons.reply_rounded), onPressed: () => _reply(m)),
            if (m.body != null && !m.deleted)
              IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy_rounded), onPressed: () => _copy(m)),
            if (m.canEdit(c.me, DateTime.now()))
              IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => _startEdit(m)),
            if (mine && !m.deleted)
              IconButton(
                tooltip: 'Message info',
                icon: const Icon(Icons.info_outline_rounded),
                onPressed: () {
                  _clearSelection();
                  showMessageInfo(context, c, m);
                },
              ),
            if (canDelete)
              IconButton(tooltip: 'মুছুন', icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _delete(m)),
            if (!mine && !m.deleted)
              IconButton(tooltip: 'Report', icon: const Icon(Icons.flag_outlined), onPressed: () => _report(m)),
          ],
        ),
      ),
    );
  }

  Widget _searchBar() {
    final hits = _hits;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'বন্ধ',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => setState(() => _searching = false),
          ),
          Expanded(
            child: TextField(
              controller: _search,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() => _hit = 0),
              onSubmitted: (_) => _goHit(0),
              decoration: const InputDecoration(
                hintText: 'খুঁজুন…',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
              ),
            ),
          ),
          if (_search.text.trim().isNotEmpty)
            Text(
              hits.isEmpty ? 'পাওয়া যায়নি' : '${bnDigits(_hit + 1)}/${bnDigits(hits.length)}',
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          IconButton(
            tooltip: 'আগেরটা',
            icon: const Icon(Icons.keyboard_arrow_up_rounded),
            onPressed: hits.isEmpty ? null : () => _goHit(_hit + 1),
          ),
          IconButton(
            tooltip: 'পরেরটা',
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: hits.isEmpty || _hit == 0 ? null : () => _goHit(_hit - 1),
          ),
        ],
      ),
    );
  }

  Widget _list(ChatController ctl) {
    final items = chatListItems(ctl.messages, ctl.me, ctl.unreadSince, DateTime.now());
    if (ctl.loadingOlder) items.add(const ChatLoadingItem());
    final q = _searching ? _search.text : null;
    _builtMax = 0;

    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      itemCount: items.length,
      itemBuilder: (_, i) => switch (items[i]) {
        ChatDayItem(:final label) => _DayChip(label),
        ChatUnreadItem(:final count) => _UnreadLine(count),
        ChatLoadingItem() => const Padding(
          padding: EdgeInsets.all(12),
          child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
        ),
        final ChatMsg m => _messageItem(ctl, items, i, m, q),
        _ => const SizedBox.shrink(),
      },
    );
  }

  Widget _messageItem(ChatController ctl, List<Object> items, int i, ChatMsg m, String? q) {
    final pos = ctl.messages.length - 1 - ctl.messages.indexOf(m);
    if (pos > _builtMax) _builtMax = pos;
    if (m.isSystem) return KeyedSubtree(key: _keyFor(m.id), child: _SystemLine(m.body ?? ''));
    final older = i + 1 < items.length && items[i + 1] is ChatMsg ? items[i + 1] as ChatMsg : null;
    final firstOfRun = older == null || older.senderId != m.senderId || older.isSystem;
    return KeyedSubtree(
      key: _keyFor(m.id),
      child: ChatBubble(
        msg: m,
        controller: ctl,
        firstOfRun: firstOfRun,
        selected: _selected?.id == m.id,
        highlighted: _highlight == m.id,
        query: q,
        onTap: () {
          if (_selected != null) {
            _clearSelection();
          } else if (m.failed) {
            _retry(m);
          }
        },
        onLongPress: () => _select(m),
        onReply: () => _reply(m),
        onQuoteTap: _jumpTo,
        onReactionsTap: () => showReactions(context, ctl, m),
      ),
    );
  }
}

class ChatDayItem {
  const ChatDayItem(this.label);
  final String label;
}

class ChatUnreadItem {
  const ChatUnreadItem(this.count);
  final int count;
}

class ChatLoadingItem {
  const ChatLoadingItem();
}

/// Rows for the reversed list (newest first): messages, a day label above each day's first
/// message, and a "N টি না পড়া message" line above the first message others sent since [since].
List<Object> chatListItems(List<ChatMsg> messages, String me, DateTime? since, DateTime today) {
  final unread = since == null
      ? <ChatMsg>[]
      : messages.where((m) => m.senderId != me && !m.isSystem && m.at.isAfter(since)).toList();
  final firstUnread = unread.isEmpty ? null : unread.first.id;
  final items = <Object>[];
  for (var i = messages.length - 1; i >= 0; i--) {
    final m = messages[i];
    items.add(m);
    if (m.id == firstUnread) items.add(ChatUnreadItem(unread.length));
    final prev = i > 0 ? messages[i - 1] : null;
    if (prev == null || !_sameDay(prev.at, m.at)) items.add(ChatDayItem(chatDayLabel(m.at, today)));
  }
  return items;
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

class _DayChip extends StatelessWidget {
  const _DayChip(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 1, offset: Offset(0, 1))],
      ),
      child: Text(label, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
    ),
  );
}

class _UnreadLine extends StatelessWidget {
  const _UnreadLine(this.n);
  final int n;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(vertical: 8),
    padding: const EdgeInsets.symmetric(vertical: 5),
    color: const Color(0x99FFFFFF),
    alignment: Alignment.center,
    child: Text(
      '${bnDigits(n)}টি না পড়া message',
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary),
    ),
  );
}

class _SystemLine extends StatelessWidget {
  const _SystemLine(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 32),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(color: const Color(0xFFFFF4DC), borderRadius: BorderRadius.circular(8)),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B4300)),
      ),
    ),
  );
}
