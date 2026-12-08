import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../chat/chat_data.dart' show chatClock, chatDayLabel;
import '../session/session_controller.dart';
import 'support_data.dart';

/// My questions to the app's support team.
class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key});

  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  List<SupportTicket>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    try {
      final list = await loadMyTickets(s.client, s.user!.id);
      if (mounted) setState(() => _list = list);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final today = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Help ও Support')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(const NewTicketScreen()),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('নতুন প্রশ্ন'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 96),
          children: [
            if (_error != null) ...[
              MessageBox(_error!),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('আবার চেষ্টা করুন')),
            ] else if (list == null)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 40, 8, 20),
                child: Column(
                  children: [
                    Icon(Icons.support_agent_rounded, size: 48, color: AppColors.muted),
                    SizedBox(height: 10),
                    Text('কোনো প্রশ্ন করা হয়নি', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    SizedBox(height: 4),
                    Text(
                      'হিসাব মিলছে না, app-এ সমস্যা বা কোনো পরামর্শ? লিখুন, app-এর টিম উত্তর দেবে। '
                      'উত্তর এলে notification পাবেন।',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.muted),
                    ),
                  ],
                ),
              )
            else
              for (final t in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _TicketCard(ticket: t, today: today, onTap: () => _open(TicketScreen(ticketId: t.id))),
                ),
          ],
        ),
      ),
    );
  }
}

class _TicketCard extends StatelessWidget {
  const _TicketCard({required this.ticket, required this.today, required this.onTap});
  final SupportTicket ticket;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (label, waiting) = ticketStatusLook(ticket.status);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: waiting ? AppColors.primary : AppColors.line, width: waiting ? 1.5 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('#${bnDigits(ticket.number)}', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                  const SizedBox(width: 8),
                  _StatusChip(label: label, status: ticket.status),
                  const Spacer(),
                  Text(
                    chatDayLabel(ticket.updatedAt, today),
                    style: const TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(ticket.subject, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              if (ticket.lastBody != null) ...[
                const SizedBox(height: 2),
                Text(
                  ticket.lastBody!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, color: AppColors.muted, height: 1.4),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.status});
  final String label, status;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (status) {
      'answered' => (AppColors.primarySoft, AppColors.primary),
      'closed' => (AppColors.line, AppColors.muted),
      _ => (AppColors.amberSoft, AppColors.amber),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
    );
  }
}

/// Write a new question.
class NewTicketScreen extends ConsumerStatefulWidget {
  const NewTicketScreen({super.key});

  @override
  ConsumerState<NewTicketScreen> createState() => _NewTicketScreenState();
}

class _NewTicketScreenState extends ConsumerState<NewTicketScreen> {
  String _category = ticketCategories.first.$1;
  final _subject = TextEditingController();
  final _body = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_subject.text.trim().isEmpty || _body.text.trim().isEmpty) {
      setState(() => _error = 'বিষয় আর বিস্তারিত দুটোই লিখুন।');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final s = ref.read(sessionProvider);
    try {
      final id = await openTicket(
        s.client,
        category: _category,
        subject: _subject.text,
        body: _body.text,
        appVersion: s.appVersion,
      );
      if (!mounted) return;
      showSnack(context, 'পাঠানো হয়েছে। উত্তর এলে notification পাবেন।');
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => TicketScreen(ticketId: id)));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('নতুন প্রশ্ন')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
      children: [
        const FieldLabel('কী নিয়ে'),
        for (final c in ticketCategories)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _category = c.$1),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: _category == c.$1 ? AppColors.primarySoft : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _category == c.$1 ? AppColors.primary : AppColors.field, width: 1.5),
                ),
                child: Row(
                  children: [
                    Icon(
                      _category == c.$1 ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      size: 20,
                      color: _category == c.$1 ? AppColors.primary : AppColors.field,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.$2, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                          Text(c.$3, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 8),
        const FieldLabel('বিষয়'),
        TextField(
          controller: _subject,
          maxLength: 120,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(hintText: 'যেমন: নভেম্বরের জমা কম দেখাচ্ছে', counterText: ''),
        ),
        const SizedBox(height: 14),
        const FieldLabel('বিস্তারিত'),
        TextField(
          controller: _body,
          minLines: 5,
          maxLines: 10,
          maxLength: 4000,
          decoration: const InputDecoration(
            hintText: 'কী হয়েছে, কবে থেকে, কোন screen-এ: যত পরিষ্কার লিখবেন তত তাড়াতাড়ি সমাধান হবে।',
            counterText: '',
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'আপনার নাম, email, mess, app version আর phone-এর ধরন টিমের কাছে যাবে, যাতে সমস্যা খুঁজে পেতে সুবিধা হয়।',
          style: TextStyle(fontSize: 13, color: AppColors.muted, height: 1.5),
        ),
        if (_error != null) ...[const SizedBox(height: 12), MessageBox(_error!)],
        const SizedBox(height: 18),
        PrimaryButton(label: 'পাঠান', loading: _busy, onPressed: _send),
      ],
    ),
  );
}

/// One ticket: the conversation with the support team.
class TicketScreen extends ConsumerStatefulWidget {
  const TicketScreen({super.key, required this.ticketId});
  final String ticketId;

  @override
  ConsumerState<TicketScreen> createState() => _TicketScreenState();
}

class _TicketScreenState extends ConsumerState<TicketScreen> {
  late final SupportThread _thread;
  Map<String, dynamic>? _ticket;

  @override
  void initState() {
    super.initState();
    final s = ref.read(sessionProvider);
    _thread = SupportThread.ticket(s.client, s.user!.id, widget.ticketId)..addListener(_onThread);
    _loadTicket();
  }

  @override
  void dispose() {
    _thread
      ..removeListener(_onThread)
      ..dispose();
    super.dispose();
  }

  // a reply or my new message changes the ticket's status
  void _onThread() => _loadTicket();

  Future<void> _loadTicket() async {
    try {
      final row = await ref
          .read(sessionProvider)
          .client
          .from('support_tickets')
          .select('id, number, subject, category, status')
          .eq('id', widget.ticketId)
          .single();
      if (mounted) setState(() => _ticket = row);
    } catch (_) {}
  }

  Future<void> _close() async {
    final ok = await showConfirmDialog(
      context,
      title: 'Ticket বন্ধ করবেন?',
      message: 'সমস্যার সমাধান হয়ে গেলে বন্ধ করুন। পরে কিছু লাগলে নতুন প্রশ্ন করতে পারবেন।',
      confirmLabel: 'বন্ধ করুন',
    );
    if (!ok || !mounted) return;
    try {
      await closeTicket(ref.read(sessionProvider).client, widget.ticketId);
      await _loadTicket();
      if (mounted) showSnack(context, 'Ticket বন্ধ হয়েছে');
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _ticket;
    final closed = t?['status'] == 'closed';
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t?['subject'] as String? ?? 'Ticket', maxLines: 1, overflow: TextOverflow.ellipsis),
            if (t != null)
              Text(
                '#${bnDigits(t['number'])} · ${ticketCategoryLabel(t['category'] as String)} · '
                '${ticketStatusLook(t['status'] as String).$1}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w400),
              ),
          ],
        ),
        actions: [
          if (t != null && !closed)
            PopupMenuButton<String>(
              onSelected: (_) => _close(),
              itemBuilder: (_) => const [PopupMenuItem(value: 'close', child: Text('সমাধান হয়েছে, বন্ধ করুন'))],
            ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _thread,
        builder: (context, _) => Column(
          children: [
            Expanded(child: SupportThreadList(thread: _thread, teamName: 'Support টিম')),
            closed
                ? const _ClosedBar()
                : SupportComposer(onSend: _thread.send, hint: 'উত্তর লিখুন'),
          ],
        ),
      ),
    );
  }
}

class _ClosedBar extends StatelessWidget {
  const _ClosedBar();

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      color: AppColors.ground,
      child: const Text(
        'Ticket বন্ধ। আরও কিছু জানতে চাইলে নতুন প্রশ্ন করুন।',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.muted),
      ),
    ),
  );
}

/// Manager only: direct messages with the app's admin team.
class AdminChatScreen extends ConsumerStatefulWidget {
  const AdminChatScreen({super.key});

  @override
  ConsumerState<AdminChatScreen> createState() => _AdminChatScreenState();
}

class _AdminChatScreenState extends ConsumerState<AdminChatScreen> {
  SupportThread? _thread;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    try {
      final id = await myAdminConversation(s.client);
      if (mounted) setState(() => _thread = SupportThread.adminChat(s.client, s.user!.id, id));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  @override
  void dispose() {
    _thread?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final thread = _thread;
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Admin টিম'),
            Text(
              'মেস ম্যানেজার app-এর টিম',
              style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w400),
            ),
          ],
        ),
      ),
      body: _error != null
          ? Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  MessageBox(_error!),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _start, child: const Text('আবার চেষ্টা করুন')),
                ],
              ),
            )
          : thread == null
          ? const Center(child: CircularProgressIndicator())
          : ListenableBuilder(
              listenable: thread,
              builder: (context, _) => Column(
                children: [
                  Expanded(
                    child: SupportThreadList(
                      thread: thread,
                      teamName: 'Admin টিম',
                      empty: 'Mess চালাতে কোনো সমস্যা, প্রশ্ন বা পরামর্শ থাকলে সরাসরি app-এর টিমকে লিখুন। '
                          'উত্তর এলে notification পাবেন।',
                    ),
                  ),
                  SupportComposer(onSend: thread.send, hint: 'Message লিখুন'),
                ],
              ),
            ),
    );
  }
}

/// Messages, newest at the bottom, with day separators.
class SupportThreadList extends StatelessWidget {
  const SupportThreadList({super.key, required this.thread, required this.teamName, this.empty});
  final SupportThread thread;
  final String teamName;
  final String? empty;

  @override
  Widget build(BuildContext context) {
    if (thread.loading) return const Center(child: CircularProgressIndicator());
    if (thread.error != null && thread.items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            const MessageBox('Message আনা যায়নি। Internet দেখে আবার চেষ্টা করুন।'),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: thread.reload, child: const Text('আবার চেষ্টা করুন')),
          ],
        ),
      );
    }
    if (thread.items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.support_agent_rounded, size: 48, color: AppColors.muted),
              const SizedBox(height: 10),
              Text(
                empty ?? 'এখনো কোনো message নেই',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.muted),
              ),
            ],
          ),
        ),
      );
    }
    final today = DateTime.now();
    final items = thread.items.reversed.toList(); // the list is reversed so it starts at the bottom
    final lastMine = thread.items.lastWhere((m) => !m.fromTeam, orElse: () => thread.items.first);
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final m = items[i];
        final older = i + 1 < items.length ? items[i + 1] : null;
        final newDay = older == null || chatDayLabel(older.at, today) != chatDayLabel(m.at, today);
        return Column(
          children: [
            if (newDay)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(chatDayLabel(m.at, today), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ),
            _Bubble(
              msg: m,
              teamName: teamName,
              seen: !thread.isTicket && !m.fromTeam && identical(m, lastMine) ? m.seenAt != null : null,
            ),
          ],
        );
      },
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.msg, required this.teamName, this.seen});
  final SupportMsg msg;
  final String teamName;
  final bool? seen; // shown under my latest message in the admin chat

  @override
  Widget build(BuildContext context) {
    final mine = !msg.fromTeam;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        decoration: BoxDecoration(
          color: mine ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(mine ? 16 : 4),
            bottomRight: Radius.circular(mine ? 4 : 16),
          ),
          border: mine ? null : Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!mine)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  teamName,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary),
                ),
              ),
            if (msg.body != null)
              Text(msg.body!, style: TextStyle(fontSize: 15, height: 1.45, color: mine ? Colors.white : AppColors.ink)),
            if (msg.imageUrl != null)
              Text('ছবি', style: TextStyle(fontStyle: FontStyle.italic, color: mine ? Colors.white70 : AppColors.muted)),
            const SizedBox(height: 2),
            Align(
              alignment: Alignment.bottomRight,
              child: Text(
                '${chatClock(msg.at)}${seen == null ? '' : seen! ? ' · দেখেছেন' : ''}',
                style: TextStyle(fontSize: 11, color: mine ? Colors.white70 : AppColors.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Text box + send button.
class SupportComposer extends StatefulWidget {
  const SupportComposer({super.key, required this.onSend, required this.hint});
  final Future<void> Function(String body) onSend;
  final String hint;

  @override
  State<SupportComposer> createState() => _SupportComposerState();
}

class _SupportComposerState extends State<SupportComposer> {
  final _c = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _c.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.onSend(text);
      _c.clear();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _c,
              minLines: 1,
              maxLines: 5,
              maxLength: 4000,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: widget.hint, counterText: ''),
            ),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            onPressed: _busy ? null : _send,
            icon: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2))
                : const Icon(Icons.send_rounded),
            tooltip: 'পাঠান',
          ),
        ],
      ),
    ),
  );
}
