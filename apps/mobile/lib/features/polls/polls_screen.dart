import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart' show MemberLite, firstName, messMembersProvider;
import '../session/session_controller.dart';
import 'poll_create_sheet.dart';
import 'polls_data.dart';

class PollsScreen extends ConsumerStatefulWidget {
  const PollsScreen({super.key});

  @override
  ConsumerState<PollsScreen> createState() => _PollsScreenState();
}

class _PollsScreenState extends ConsumerState<PollsScreen> {
  List<Poll>? _list;
  String? _error;
  final _open = <String>{}; // closed polls shown in full

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    try {
      final list = await loadPolls(s.client, s.membership!.messId);
      if (mounted) setState(() => _list = list);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  /// Runs a change, then reloads. Errors become a toast.
  Future<void> _run(Future<void> Function() f, [String? done]) async {
    try {
      await f();
      if (mounted && done != null) showSnack(context, done);
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
    await _load();
  }

  Future<void> _create() async {
    final made = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (_) => const PollCreateSheet(),
    );
    if (made == true) await _load();
  }

  Future<void> _menu(Poll p, String action) async {
    final db = ref.read(sessionProvider).client;
    if (action == 'close') {
      final ok = await showConfirmDialog(
        context,
        title: 'polls.closeTitle'.tr(),
        message: 'polls.closeMessage'.tr(),
        confirmLabel: 'polls.closeConfirm'.tr(),
      );
      if (ok) await _run(() => closePoll(db, p.id), 'polls.closed'.tr());
    } else {
      final ok = await showConfirmDialog(
        context,
        title: 'polls.deleteTitle'.tr(),
        message: 'polls.deleteMessage'.tr(namedArgs: {'question': p.question}),
        confirmLabel: 'polls.deleteConfirm'.tr(),
        danger: true,
      );
      if (ok) await _run(() => deletePoll(db, p.id), 'polls.deleted'.tr());
    }
  }

  void _showVoters(Poll p, Map<String, MemberLite> people) {
    final voted = p.voters;
    final missing = people.values.where((m) => m.active && !voted.contains(m.userId)).toList();
    String nameOf(String id) => people[id]?.name ?? 'entry.formerMember'.tr();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .75),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            children: [
              Text('polls.voters.title'.tr(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(p.question, style: TextStyle(fontSize: 14, color: AppColors.muted)),
              for (final o in p.options) ...[
                const SizedBox(height: 14),
                Text(
                  '${o.label} · ${countLabel('polls.votes', o.voters.length)}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  o.voters.isEmpty ? 'polls.voters.none'.tr() : o.voters.map(nameOf).join(', '),
                  style: TextStyle(fontSize: 14, color: o.voters.isEmpty ? AppColors.muted : AppColors.ink),
                ),
              ],
              if (missing.isNotEmpty) ...[
                const SizedBox(height: 16),
                Divider(height: 1, color: AppColors.line),
                const SizedBox(height: 12),
                Text(
                  'polls.voters.missing'.tr(namedArgs: {'count': countLabel('polls.people', missing.length)}),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.muted),
                ),
                const SizedBox(height: 4),
                Text(missing.map((m) => m.name).join(', '), style: const TextStyle(fontSize: 14)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final me = s.user!.id;
    final manager = s.membership!.isManager;
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final people = {for (final m in members) m.userId: m};
    final now = DateTime.now();
    final list = _list;
    final running = list?.where((p) => !p.closedAt(now)).toList() ?? const <Poll>[];
    final ended = list?.where((p) => p.closedAt(now)).toList() ?? const <Poll>[];
    final db = s.client;

    Widget full(Poll p) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PollCard(
        poll: p,
        me: me,
        now: now,
        people: people,
        canManage: p.canManage(me, manager),
        onVote: (o) => _run(() => togglePollVote(db, p, o, me)),
        onAddOption: (label) => _run(() => addPollOption(db, p.id, label, me), 'polls.optionAdded'.tr()),
        onMenu: (a) => _menu(p, a),
        onVoters: () => _showVoters(p, people),
        onCollapse: p.closedAt(now) ? () => setState(() => _open.remove(p.id)) : null,
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Poll')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 32),
          children: [
            if (_error != null) ...[
              MessageBox(_error!),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: Text('gate.retry'.tr())),
            ] else if (list == null)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (running.isEmpty)
                Padding(
                  padding: EdgeInsets.fromLTRB(8, 28, 8, 20),
                  child: Column(
                    children: [
                      Icon(Icons.how_to_vote_outlined, size: 44, color: AppColors.muted),
                      SizedBox(height: 10),
                      Text('polls.noneRunning'.tr(), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      SizedBox(height: 4),
                      Text(
                        'polls.noneHint'.tr(),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
              for (final p in running) full(p),
              _DashedButton(label: 'polls.newPoll'.tr(), onTap: _create),
              if (ended.isNotEmpty) ...[
                const SizedBox(height: 22),
                Text(
                  'polls.endedHeader'.tr(),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.muted),
                ),
                const SizedBox(height: 10),
                for (final p in ended)
                  _open.contains(p.id)
                      ? full(p)
                      : Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _EndedCard(poll: p, now: now, onTap: () => setState(() => _open.add(p.id))),
                        ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// A poll with its options as vote bars. Read-only once closed.
class PollCard extends StatefulWidget {
  const PollCard({
    super.key,
    required this.poll,
    required this.me,
    required this.now,
    required this.people,
    required this.canManage,
    required this.onVote,
    required this.onAddOption,
    required this.onMenu,
    required this.onVoters,
    this.onCollapse,
  });
  final Poll poll;
  final String me;
  final DateTime now;
  final Map<String, MemberLite> people;
  final bool canManage;
  final Future<void> Function(String option) onVote;
  final Future<void> Function(String label) onAddOption;
  final void Function(String action) onMenu;
  final VoidCallback onVoters;
  final VoidCallback? onCollapse;

  @override
  State<PollCard> createState() => _PollCardState();
}

class _PollCardState extends State<PollCard> {
  bool _adding = false;
  String? _busy; // option being voted on
  final _new = TextEditingController();

  @override
  void dispose() {
    _new.dispose();
    super.dispose();
  }

  Future<void> _vote(String option) async {
    if (_busy != null) return;
    setState(() => _busy = option);
    await widget.onVote(option);
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _add() async {
    final label = _new.text.trim();
    if (label.isEmpty) return;
    FocusScope.of(context).unfocus();
    await widget.onAddOption(label);
    if (mounted) {
      _new.clear();
      setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.poll;
    final closed = p.closedAt(widget.now);
    final mine = p.myChoices(widget.me);
    final total = p.voters.length;
    final most = p.topVotes;
    final canAdd = !closed && p.options.length < 10 && (p.memberOptions || widget.canManage);
    String who(String? id) =>
        id == widget.me ? 'members.you'.tr() : firstName(widget.people[id]?.name ?? 'entry.formerMember'.tr());

    final footer = closed
        ? (total == 0 ? 'polls.result.none'.tr() : countLabel('polls.votedCount', total))
        : mine.isEmpty
        ? (p.multiple ? 'polls.hintMulti'.tr() : 'polls.hintSingle'.tr())
        : 'polls.mineVoted'.tr(namedArgs: {'voted': countLabel('polls.votedCount', total)});

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    decoration: BoxDecoration(
                      color: closed ? AppColors.lineSoft : AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      pollStatus(p, widget.now),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: closed ? AppColors.muted : AppColors.primary,
                      ),
                    ),
                  ),
                ),
              ),
              if (p.multiple) ...[
                const SizedBox(width: 6),
                Text('polls.multipleTag'.tr(), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
              Text(who(p.createdBy), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              if (widget.canManage)
                SizedBox(
                  width: 36,
                  height: 32,
                  child: PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    icon: Icon(Icons.more_vert_rounded, size: 20, color: AppColors.muted),
                    onSelected: widget.onMenu,
                    itemBuilder: (_) => [
                      if (!closed) PopupMenuItem(value: 'close', child: Text('polls.endNow'.tr())),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('polls.deleteConfirm'.tr(), style: TextStyle(color: AppColors.danger)),
                      ),
                    ],
                  ),
                )
              else
                const SizedBox(width: 8),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(p.question, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.35)),
          ),
          const SizedBox(height: 10),
          for (final o in p.options)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, right: 8),
              child: _OptionBar(
                label: o.label,
                by: o.createdBy != p.createdBy ? 'polls.addedBy'.tr(namedArgs: {'name': who(o.createdBy)}) : null,
                votes: o.voters.length,
                share: total == 0 ? 0 : o.voters.length / total,
                mine: mine.contains(o.id),
                winner: closed && most > 0 && o.voters.length == most,
                busy: _busy == o.id,
                onTap: closed ? null : () => _vote(o.id),
              ),
            ),
          if (_adding)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _new,
                      autofocus: true,
                      maxLength: 100,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _add(),
                      decoration: InputDecoration(hintText: 'polls.newOptionHint'.tr(), counterText: ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _add,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                    child: Text('menu.edit.add'.tr()),
                  ),
                ],
              ),
            )
          else if (canAdd)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, right: 8),
              child: _DashedButton(
                label: 'polls.addOption'.tr(),
                onTap: () => setState(() => _adding = true),
                compact: true,
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Text(footer, style: TextStyle(fontSize: 13, color: AppColors.muted)),
              ),
              if (total > 0)
                TextButton(
                  onPressed: widget.onVoters,
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  child: Text('polls.whoWhat'.tr()),
                ),
              if (widget.onCollapse != null)
                IconButton(
                  onPressed: widget.onCollapse,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'polls.collapse'.tr(),
                  icon: Icon(Icons.expand_less_rounded, color: AppColors.muted),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OptionBar extends StatelessWidget {
  const _OptionBar({
    required this.label,
    required this.votes,
    required this.share,
    required this.mine,
    required this.winner,
    required this.busy,
    this.by,
    this.onTap,
  });
  final String label;
  final String? by;
  final int votes;
  final double share;
  final bool mine, winner, busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final strong = mine || winner;
    return Semantics(
      button: onTap != null,
      selected: mine,
      label: 'polls.semantic'.tr(namedArgs: {'label': label, 'votes': countLabel('polls.votes', votes)}),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: strong ? AppColors.primary : AppColors.field, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: AnimatedFractionallySizedBox(
                    duration: const Duration(milliseconds: 250),
                    widthFactor: share.clamp(0, 1),
                    heightFactor: 1,
                    child: ColoredBox(color: strong ? AppColors.barStrong : AppColors.lineSoft),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    children: [
                      if (mine) ...[
                        Icon(Icons.check_circle_rounded, size: 18, color: AppColors.primary),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                            if (by != null) Text(by!, style: TextStyle(fontSize: 11, color: AppColors.muted)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      busy
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(
                              countLabel('polls.votes', votes),
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                            ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A closed poll in one glance: when it ended, the question, who won. Tap for the full result.
class _EndedCard extends StatelessWidget {
  const _EndedCard({required this.poll, required this.now, required this.onTap});
  final Poll poll;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: AppColors.line),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(pollStatus(poll, now), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(height: 2),
                  Text(poll.question, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    pollResult(poll),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: poll.leaders.isEmpty ? AppColors.muted : AppColors.ok,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.expand_more_rounded, color: AppColors.muted),
          ],
        ),
      ),
    ),
  );
}

class _DashedButton extends StatelessWidget {
  const _DashedButton({required this.label, required this.onTap, this.compact = false});
  final String label;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      minimumSize: Size.fromHeight(compact ? 46 : 50),
      foregroundColor: AppColors.primary,
      side: BorderSide(color: compact ? AppColors.outline : AppColors.primary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(compact ? 12 : 14)),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, fontFamily: kFontFamily),
    ),
    child: Text(label),
  );
}
