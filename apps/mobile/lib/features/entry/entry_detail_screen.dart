import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/report_sheet.dart';
import '../activity/activity_data.dart';
import '../bazar/add_bazar_screen.dart' show AddBazarScreen, ReceiptImage, bnFullDate;
import '../deposit/deposit_screen.dart' show DepositForm, depositMeta, ledgerColor, ledgerName;
import '../shared/shared_data.dart' show sharedTitleText;
import '../meals/meal_data.dart';
import '../meals/meal_entry_screen.dart';
import '../mess/home_data.dart';
import '../notices/notices_data.dart' show noticeWhen;
import '../session/session_controller.dart';
import '../shared/add_shared_screen.dart';
import '../shared/shared_screen.dart' show splitSummary;
import 'entry_data.dart';

/// Opens an entry's detail screen. Returns true if the entry was edited or deleted there.
Future<bool> openEntryDetail(BuildContext context, EntryType type, String id) async =>
    await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => EntryDetailScreen(type: type, id: id))) ==
    true;

/// One meal / bazar / deposit / shared entry with its comments and objections.
/// Anyone can comment; members can send a comment as an objection (managers get
/// notified); managers mark objections solved. ⋯ → Report goes to the app admins.
class EntryDetailScreen extends ConsumerStatefulWidget {
  const EntryDetailScreen({super.key, required this.type, required this.id});
  final EntryType type;
  final String id;

  @override
  ConsumerState<EntryDetailScreen> createState() => _EntryDetailScreenState();
}

class _EntryDetailScreenState extends ConsumerState<EntryDetailScreen> {
  EntryRecord? _entry;
  bool _gone = false;
  ActivityLine? _lastEdit;
  List<EntryComment>? _comments;
  String? _error;
  bool _changed = false;
  bool _sending = false;
  bool _objection = false;
  final _input = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Map<String, String> get _names => {
    for (final m in ref.read(messMembersProvider).value ?? const <MemberLite>[]) m.userId: m.name,
  };

  Future<void> _load() async {
    setState(() => _error = null);
    final db = ref.read(sessionProvider).client;
    try {
      final results = await Future.wait<Object?>([
        loadEntry(db, widget.type, widget.id),
        loadEntryComments(db, widget.type, widget.id),
        loadLastEdit(db, widget.type, widget.id, _names, todayBd()),
      ]);
      if (!mounted) return;
      setState(() {
        _entry = results[0] as EntryRecord?;
        _gone = _entry == null;
        _comments = results[1] as List<EntryComment>;
        _lastEdit = results[2] as ActivityLine?;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  Future<void> _reloadComments() async {
    final c = await loadEntryComments(ref.read(sessionProvider).client, widget.type, widget.id);
    if (mounted) setState(() => _comments = c);
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final s = ref.read(sessionProvider);
    final objection = _objection;
    try {
      await addEntryComment(
        s.client,
        mess: s.membership!.messId,
        me: s.user!.id,
        type: widget.type,
        id: widget.id,
        body: text,
        objection: objection,
      );
      _input.clear();
      setState(() => _objection = false);
      await _reloadComments();
      if (mounted && objection) showSnack(context, 'entry.objectionSent'.tr());
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(EntryComment c) async {
    final ok = await showConfirmDialog(
      context,
      title: c.isObjection ? 'entry.delete.objection'.tr() : 'entry.delete.comment'.tr(),
      message: '"${c.body.length > 60 ? '${c.body.substring(0, 60)}…' : c.body}"',
      confirmLabel: 'entry.delete.confirm'.tr(),
      danger: true,
    );
    if (!ok) return;
    try {
      await deleteEntryComment(ref.read(sessionProvider).client, c.id);
      await _reloadComments();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  Future<void> _setResolved(EntryComment c, bool resolved) async {
    try {
      await setObjectionResolved(ref.read(sessionProvider).client, c.id, resolved);
      await _reloadComments();
      if (mounted) showSnack(context, resolved ? 'entry.markedResolved'.tr() : 'entry.reopened'.tr());
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  /// Manager: the same edit form the list uses. Reloads after; leaves if the entry was deleted.
  Future<void> _edit() async {
    final e = _entry;
    if (e == null) return;
    final nav = Navigator.of(context);
    bool? changed;
    if (e.bazar != null) {
      changed = await nav.push<bool>(MaterialPageRoute(builder: (_) => AddBazarScreen(existing: e.bazar)));
    } else if (e.shared != null) {
      changed = await nav.push<bool>(MaterialPageRoute(builder: (_) => AddSharedScreen(existing: e.shared)));
    } else if (e.deposit != null) {
      if (e.deposit!.fromBazar) {
        showSnack(context, 'entry.fromBazar'.tr(), kind: ToastKind.info);
        return;
      }
      final msg = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: AppColors.surface,
        builder: (_) => DepositForm(ledger: e.deposit!.ledger, existing: e.deposit),
      );
      if (msg != null && mounted) showSnack(context, msg);
      changed = msg != null;
    } else if (e.meal != null) {
      // the meal screen is a home tab body; give it a page of its own here
      await nav.push(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text('entry.writeMeal'.tr())),
            body: MealEntryScreen(day: e.meal!.date),
          ),
        ),
      );
      changed = true; // the meal screen saves in place; just look again
    }
    if (changed != true || !mounted) return;
    _changed = true;
    ref.invalidate(homeDataProvider);
    await _load();
    if (mounted && _gone) nav.pop(true);
  }

  String _reportLabel(EntryRecord e) {
    final n = _names;
    String of(String? id) => bnPossessiveName(firstName(n[id] ?? ''));
    if (e.bazar != null) {
      final b = e.bazar!;
      return 'entry.report.bazar'.tr(namedArgs: {'who': of(b.shopperId), 'date': bnFullDate(b.date), 'amount': bnMoney(b.amount)});
    }
    if (e.deposit != null) {
      final d = e.deposit!;
      return 'entry.report.deposit'.tr(namedArgs: {'who': of(d.userId), 'ledger': ledgerName(d.ledger), 'date': bnFullDate(d.date), 'amount': bnMoney(d.amount)});
    }
    if (e.shared != null) {
      final s = e.shared!;
      return 'entry.report.shared'.tr(namedArgs: {'title': sharedTitleText(s), 'date': bnFullDate(s.date), 'amount': bnMoney(s.amount)});
    }
    final m = e.meal!;
    return 'entry.report.meal'.tr(namedArgs: {'who': of(m.userId), 'date': bnDayMonth(m.date), 'n': bnNumber(rowTotal(m.row), maxDecimals: 1)});
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final me = s.user!.id;
    final manager = s.membership!.isManager;
    final names = {
      for (final m in ref.watch(messMembersProvider).value ?? const <MemberLite>[]) m.userId: m.name,
    };
    final entry = _entry;
    final comments = _comments;
    final today = todayBd();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.type.title),
          actions: [
            if (manager && entry != null)
              IconButton(tooltip: 'Edit', onPressed: _edit, icon: const Icon(Icons.edit_outlined)),
            if (entry != null)
              EntryMoreButton(type: widget.type.reportTarget, id: widget.id, label: _reportLabel(entry)),
          ],
        ),
        body: _error != null
            ? ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  MessageBox(_error!),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: Text('gate.retry'.tr())),
                ],
              )
            : _gone
            ? Padding(
                padding: const EdgeInsets.all(18),
                child: MessageBox('entry.gone'.tr(), error: false),
              )
            : entry == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                        children: [
                          _EntryCard(entry: entry, names: names, me: me, lastEdit: _lastEdit, today: today),
                          const SizedBox(height: 18),
                          Text(
                            comments == null || comments.isEmpty
                                ? 'entry.comments'.tr()
                                : 'entry.commentsCount'.tr(namedArgs: {'n': bnDigits(comments.length)}),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                          if (comments == null)
                            const SizedBox.shrink()
                          else if (comments.isEmpty)
                            Text(
                              manager
                                  ? 'entry.noCommentsManager'.tr()
                                  : 'entry.noCommentsMember'.tr(),
                              style: TextStyle(fontSize: 14, color: AppColors.muted, height: 1.45),
                            )
                          else
                            for (final c in comments)
                              CommentCard(
                                comment: c,
                                today: today,
                                mine: c.authorId == me,
                                authorIsManager: _isManager(c.authorId),
                                resolvedByName: names[c.resolvedBy],
                                onDelete: c.authorId == me || manager ? () => _delete(c) : null,
                                onResolve: manager && c.isObjection ? (v) => _setResolved(c, v) : null,
                              ),
                        ],
                      ),
                    ),
                  ),
                  _Composer(
                    controller: _input,
                    sending: _sending,
                    objection: _objection,
                    // a manager fixes things directly; objecting is for members
                    onObjection: manager ? null : (v) => setState(() => _objection = v),
                    onSend: _send,
                  ),
                ],
              ),
      ),
    );
  }

  bool _isManager(String? user) =>
      (ref.read(messMembersProvider).value ?? const <MemberLite>[]).any((m) => m.userId == user && m.isManager);
}

/// The entry itself, drawn per type, with its latest edit underneath.
class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.names,
    required this.me,
    required this.lastEdit,
    required this.today,
  });
  final EntryRecord entry;
  final Map<String, String> names;
  final String me;
  final ActivityLine? lastEdit;
  final DateTime today;

  String _name(String? id) =>
      id == me ? 'entry.you'.tr(namedArgs: {'name': names[id] ?? ''}) : names[id] ?? 'entry.formerMember'.tr();

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final (String who, String sub, String amount) = switch (e) {
      EntryRecord(bazar: final b?) => (_name(b.shopperId), bnFullDate(b.date), bnMoney(b.amount)),
      EntryRecord(deposit: final d?) => (
        _name(d.userId),
        '${ledgerName(d.ledger)} deposit · ${bnFullDate(d.date)}',
        bnMoney(d.amount),
      ),
      EntryRecord(shared: final s?) => (sharedTitleText(s), bnFullDate(s.date), bnMoney(s.amount)),
      EntryRecord(meal: final m?) => (
        _name(m.userId),
        bnFullDate(m.date),
        countLabel('common.meals', rowTotal(m.row)),
      ),
      _ => ('', '', ''),
    };
    final edit = lastEdit;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(who, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    Text(sub, style: TextStyle(fontSize: 13, color: AppColors.muted)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(amount, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            ],
          ),
          ..._details(),
          if (edit != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: AppColors.ground, borderRadius: BorderRadius.circular(10)),
              child: Text(
                [
                  edit.hasDiff
                      ? 'entry.editedDiff'.tr(namedArgs: {'old': edit.old ?? '—', 'now': edit.now ?? '—'})
                      : 'entry.edited'.tr(),
                  '${edit.who}, ${activityTime(edit.at, today)}',
                ].join(' · '),
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _details() {
    final e = entry;
    if (e.bazar != null) {
      final b = e.bazar!;
      return [
        if (b.paidBySelf) ...[
          const SizedBox(height: 8),
          Text(
            'entry.paidBySelf'.tr(namedArgs: {'name': firstName(names[b.shopperId] ?? '')}),
            style: TextStyle(fontSize: 13, color: AppColors.primary),
          ),
        ],
        if ((b.items ?? '').isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(b.items!, style: const TextStyle(fontSize: 14, height: 1.5)),
        ],
        if (b.receiptPath != null) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: 220,
              child: ReceiptImage(path: b.receiptPath!, fit: BoxFit.contain),
            ),
          ),
        ],
      ];
    }
    if (e.deposit != null) {
      final d = e.deposit!;
      final meta = depositMeta(d);
      return [
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(Icons.account_balance_wallet_outlined, size: 18, color: ledgerColor(d.ledger)),
            const SizedBox(width: 6),
            Expanded(child: Text(meta, style: const TextStyle(fontSize: 14))),
          ],
        ),
      ];
    }
    if (e.shared != null) {
      final s = e.shared!;
      return [
        const SizedBox(height: 10),
        Text(splitSummary(s), style: TextStyle(fontSize: 13, color: AppColors.muted)),
        for (final share in s.shares.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _name(share.key),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: share.key == me ? FontWeight.w700 : FontWeight.w500,
                      color: share.key == me ? AppColors.shared : AppColors.ink,
                    ),
                  ),
                ),
                Text(bnMoney(share.value), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        if ((s.note ?? '').isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(s.note!, style: const TextStyle(fontSize: 14, height: 1.5)),
        ],
      ];
    }
    final row = e.meal!.row;
    return [
      const SizedBox(height: 12),
      Row(
        children: [
          for (var i = 0; i < 4; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: row[i] > 0 ? AppColors.primarySoft : AppColors.ground,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text(
                      bnNumber(row[i], maxDecimals: 1),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      'entry.mealTime.$i'.tr(),
                      style: TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    ];
  }
}

/// One comment; objections get an orange frame and a "আপত্তি" or "সমাধান হয়েছে" tag.
class CommentCard extends StatelessWidget {
  const CommentCard({
    super.key,
    required this.comment,
    required this.today,
    required this.mine,
    this.authorIsManager = false,
    this.resolvedByName,
    this.onDelete,
    this.onResolve,
  });
  final EntryComment comment;
  final DateTime today;
  final bool mine;
  final bool authorIsManager;
  final String? resolvedByName;
  final VoidCallback? onDelete;
  final ValueChanged<bool>? onResolve; // managers, on objections

  @override
  Widget build(BuildContext context) {
    final c = comment;
    final name = c.authorName ?? 'entry.formerMember'.tr();
    final open = c.isOpenObjection;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onLongPress: onDelete,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: open ? AppColors.dueLine : AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: mine ? 'entry.you'.tr(namedArgs: {'name': name}) : name,
                        children: [
                          if (authorIsManager)
                            TextSpan(
                              text: ' · Manager',
                              style: TextStyle(fontSize: 12, color: AppColors.primary),
                            ),
                        ],
                      ),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (c.isObjection)
                    _Tag(
                      open ? 'entry.objection'.tr() : 'entry.resolved'.tr(),
                      fg: open ? AppColors.due : AppColors.ok,
                      bg: open ? AppColors.dueSoft : AppColors.primarySoft,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(c.body, style: const TextStyle(fontSize: 14, height: 1.5)),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        noticeWhen(c.createdAt, today),
                        if (c.isObjection && !open && resolvedByName != null)
                          'entry.resolvedBy'.tr(namedArgs: {'name': firstName(resolvedByName!)}),
                      ].join(' · '),
                      style: TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ),
                  if (onResolve != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: open ? AppColors.primary : AppColors.muted,
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => onResolve!(open),
                      child: Text(open ? 'entry.markResolved'.tr() : 'entry.reopen'.tr()),
                    ),
                  if (onDelete != null)
                    IconButton(
                      tooltip: 'entry.delete.confirm'.tr(),
                      visualDensity: VisualDensity.compact,
                      onPressed: onDelete,
                      icon: Icon(Icons.delete_outline, size: 20, color: AppColors.muted),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {required this.fg, required this.bg});
  final String text;
  final Color fg, bg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
    child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
  );
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.objection,
    required this.onObjection,
    required this.onSend,
  });
  final TextEditingController controller;
  final bool sending;
  final bool objection;
  final ValueChanged<bool>? onObjection; // null hides the checkbox
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border(top: BorderSide(color: AppColors.line)),
    ),
    padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onObjection != null)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onObjection!(!objection),
              child: SizedBox(
                height: 40,
                child: Row(
                  children: [
                    Checkbox(
                      value: objection,
                      activeColor: AppColors.due,
                      visualDensity: VisualDensity.compact,
                      onChanged: (v) => onObjection!(v ?? false),
                    ),
                    Expanded(
                      child: Text(
                        'entry.sendAsObjection'.tr(),
                        style: TextStyle(fontSize: 14, color: AppColors.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: objection ? 'entry.objectionHint'.tr() : 'entry.commentHint'.tr(),
                    counterText: '',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                tooltip: 'entry.send'.tr(),
                style: IconButton.styleFrom(backgroundColor: objection ? AppColors.due : AppColors.primary),
                onPressed: sending ? null : onSend,
                icon: sending
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
