import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/list_filter.dart';
import '../entry/entry_data.dart' show EntryType;
import '../entry/entry_detail_screen.dart' show openEntryDetail;
import '../meals/meal_data.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'add_bazar_screen.dart';
import 'bazar_data.dart';
import 'bazar_rotation_screen.dart';

/// বাজার tab: list of the month's bazar + bazar turns.
/// Managers can add/edit bazar and set the rotation; members only view.
class BazarScreen extends ConsumerStatefulWidget {
  const BazarScreen({super.key});
  @override
  ConsumerState<BazarScreen> createState() => _BazarScreenState();
}

class _BazarScreenState extends ConsumerState<BazarScreen> {
  int _tab = 0;
  DateTime _month = DateTime(todayBd().year, todayBd().month);
  List<BazarEntry>? _entries;
  BazarDuty? _duty;
  List<BazarTurn>? _turns;
  String? _error;
  String? _person; // filter: shopper or payer
  DateTime? _day; // filter: one day of the month

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    final db = s.client, mess = s.membership!.messId;
    try {
      final r = await Future.wait<dynamic>([loadBazarMonth(db, mess, _month), loadBazarDuty(db, mess)]);
      final duty = r[1] as BazarDuty?;
      final turns = duty == null ? <BazarTurn>[] : await loadBazarTurns(db, duty.id, todayBd());
      if (!mounted) return;
      setState(() {
        _entries = r[0] as List<BazarEntry>;
        _duty = duty;
        _turns = turns;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  void _shiftMonth(int by) {
    setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _entries = null;
      _day = null;
    });
    _load();
  }

  String? get _todayTurnUser {
    final today = todayBd();
    return _turns?.where((t) => t.date == today).firstOrNull?.userId;
  }

  Future<void> _openAdd([BazarEntry? existing]) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddBazarScreen(existing: existing, turnUserId: existing == null ? _todayTurnUser : null),
      ),
    );
    if (changed == true) {
      if (mounted) showSnack(context, existing == null ? 'bazar.added'.tr() : 'bazar.updated'.tr());
      await _load();
    }
  }

  Future<void> _openDetail(BazarEntry e) async {
    if (await openEntryDetail(context, EntryType.bazar, e.id)) await _load();
  }

  Future<void> _openRotation() async {
    final changed = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => BazarRotationScreen(existing: _duty)));
    if (changed == true) {
      if (mounted) showSnack(context, 'bazar.rotationSaved'.tr());
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    // bazar/deposit saved elsewhere (home quick action etc.) refreshes home data; follow it
    ref.listen(homeDataProvider, (prev, next) {
      if (prev?.isLoading == false && next.isLoading) _load();
    });
    final s = ref.watch(sessionProvider);
    final isManager = s.membership!.isManager;
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final names = {for (final m in members) m.userId: m.name};

    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('bazar.title'.tr(), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  PillTabs(
                    index: _tab,
                    labels: ['bazar.tabList'.tr(), 'bazar.tabTurns'.tr()],
                    onChanged: (i) => setState(() => _tab = i),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(messMembersProvider);
                  await _load();
                },
                child: _error != null
                    ? ListView(
                        padding: const EdgeInsets.all(18),
                        children: [
                          MessageBox(_error!),
                          const SizedBox(height: 12),
                          OutlinedButton(onPressed: _load, child: Text('gate.retry'.tr())),
                        ],
                      )
                    : _tab == 0
                    ? _list(isManager, names, members)
                    : _turnList(isManager, names),
              ),
            ),
          ],
        ),
        if (isManager && _tab == 0)
          Positioned(
            right: 18,
            bottom: 18,
            child: FloatingActionButton.extended(
              onPressed: () => _openAdd(),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: Text('bazar.addButton'.tr(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
      ],
    );
  }

  Widget _list(bool isManager, Map<String, String> names, List<MemberLite> members) {
    final all = _entries;
    final filtered = _person != null || _day != null;
    final list = all
        ?.where((e) =>
            (_person == null || e.shopperId == _person || e.paidBy == _person) && (_day == null || e.date == _day))
        .toList();
    final today = todayBd();
    final isCurrent = _month == DateTime(today.year, today.month);
    return ListView(
      padding: EdgeInsets.fromLTRB(18, 0, 18, isManager ? 100 : 24),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: 'common.prevMonth'.tr(),
                onPressed: () => _shiftMonth(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'bazar.monthTotal'.tr(namedArgs: {'month': 'common.month.${_month.month}'.tr()}),
                      style: TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                    Text(
                      all == null ? '…' : bnMoney(bazarTotal(all)),
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('bazar.doneLabel'.tr(), style: TextStyle(fontSize: 13, color: AppColors.muted)),
                  Text(
                    all == null ? '…' : countLabel('common.days', bazarDays(all)),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              if (!isCurrent)
                IconButton(
                  tooltip: 'common.nextMonth'.tr(),
                  onPressed: () => _shiftMonth(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        ListFilterBar(
          members: members,
          month: _month,
          personId: _person,
          date: _day,
          onPerson: (v) => setState(() => _person = v),
          onDate: (v) => setState(() => _day = v),
        ),
        if (filtered && list != null) FilterSummary(count: list.length, total: bazarTotal(list)),
        const SizedBox(height: 12),
        if (list == null)
          const Padding(
            padding: EdgeInsets.only(top: 60),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Column(
              children: [
                Icon(Icons.shopping_bag_outlined, size: 40, color: AppColors.muted),
                const SizedBox(height: 10),
                Text(
                  filtered
                      ? 'filter.empty'.tr()
                      : isManager
                      ? 'bazar.emptyManager'.tr()
                      : 'bazar.empty'.tr(),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, color: AppColors.muted),
                ),
              ],
            ),
          )
        else
          for (final e in list) ...[
            _EntryCard(
              entry: e,
              name: names[e.shopperId] ?? 'bazar.someone'.tr(),
              payerName: e.paidBy == null ? null : (names[e.paidBy] ?? 'bazar.someone'.tr()),
              today: today,
              onTap: () => _openDetail(e),
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _turnList(bool isManager, Map<String, String> names) {
    final turns = _turns;
    final me = ref.read(sessionProvider).user!.id;
    final today = todayBd();
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      children: [
        Text(
          isManager ? 'bazar.turnsManager'.tr() : 'bazar.turnsMember'.tr(),
          style: TextStyle(fontSize: 13, color: AppColors.muted),
        ),
        const SizedBox(height: 10),
        if (turns == null)
          const Padding(
            padding: EdgeInsets.only(top: 60),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (turns.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Text(
              _duty == null ? 'bazar.noRotation'.tr() : 'bazar.noTurns'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: AppColors.muted),
            ),
          )
        else
          for (final t in turns) ...[
            _TurnRow(turn: t, name: names[t.userId] ?? 'bazar.someone'.tr(), today: today, mine: t.userId == me),
            const SizedBox(height: 10),
          ],
        if (isManager)
          OutlinedButton.icon(
            onPressed: _openRotation,
            icon: const Icon(Icons.swap_vert_rounded),
            label: Text(_duty == null ? 'bazar.setRotation'.tr() : 'bazar.changeRotation'.tr()),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: BorderSide(color: AppColors.primary),
            ),
          ),
      ],
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.name,
    this.payerName,
    required this.today,
    required this.onTap,
  });
  final BazarEntry entry;
  final String name;
  final String? payerName; // null = paid from the mess fund
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rel = bnRelativeDay(entry.date, today);
    final dateLabel = rel == bnDayMonth(entry.date) ? rel : '$rel, ${bnDayMonth(entry.date)}';
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: AppColors.primarySoft,
                    child: Text(
                      initialOf(name),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        Text(dateLabel, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ],
                    ),
                  ),
                  Text(bnMoney(entry.amount), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ],
              ),
              if ((entry.items ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  entry.items!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: AppColors.muted, height: 1.4),
                ),
              ],
              if (entry.receiptPath != null || payerName != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (entry.receiptPath != null) ...[
                      Icon(Icons.receipt_long_outlined, size: 16, color: AppColors.muted),
                      SizedBox(width: 4),
                      Text('bazar.hasReceipt'.tr(), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      SizedBox(width: 12),
                    ],
                    if (payerName != null) ...[
                      Icon(Icons.account_balance_wallet_outlined, size: 16, color: AppColors.primary),
                      SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'bazar.paidByTag'.tr(namedArgs: {'name': firstName(payerName!)}),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: AppColors.primary),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TurnRow extends StatelessWidget {
  const _TurnRow({required this.turn, required this.name, required this.today, required this.mine});
  final BazarTurn turn;
  final String name;
  final DateTime today;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final isToday = turn.date == today;
    final daysAway = turn.date.difference(today).inDays;
    final tag = turn.done
        ? 'bazar.turnDone'.tr()
        : (daysAway == 0 || daysAway == 1)
        ? bnRelativeDay(turn.date, today)
        : '';
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isToday ? AppColors.primarySoft : AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isToday ? AppColors.primary : AppColors.line),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Column(
              children: [
                Text(
                  isToday ? 'common.today'.tr() : weekdayShort(menuDay(turn.date)),
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                Text(bnDigits(turn.date.day), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: name),
                  if (mine)
                    TextSpan(
                      text: 'bazar.you'.tr(),
                      style: TextStyle(color: AppColors.primary),
                    ),
                ],
              ),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          if (tag.isNotEmpty)
            Text(
              tag,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isToday || turn.done ? AppColors.primary : AppColors.amber,
              ),
            ),
        ],
      ),
    );
  }
}
