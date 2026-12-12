import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data_words.dart' show dutyNameText;
import '../../core/env.dart';
import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/avatar.dart';
import '../../widgets/common.dart';
import '../session/session_controller.dart';
import '../activity/activity_screen.dart';
import '../chat/chat_data.dart' show chatProvider;
import '../chat/chat_screen.dart';
import '../bazar/add_bazar_screen.dart';
import '../bazar/bazar_screen.dart';
import '../balance/my_balance_screen.dart';
import '../deposit/deposit_data.dart' show Ledger;
import '../duty/duty_screen.dart';
import '../deposit/deposit_screen.dart';
import '../menu/menu_screen.dart';
import '../polls/polls_screen.dart';
import '../shared/shared_screen.dart';
import '../summary/month_summary_screen.dart';
import '../meals/meal_entry_screen.dart';
import '../meals/meal_month_screen.dart';
import '../members/members_screen.dart';
import '../notices/notices_screen.dart';
import '../notifications/notifications_data.dart';
import '../notifications/notifications_screen.dart';
import '../notifications/push_service.dart';
import '../settings/settings_screen.dart';
import '../support/support_screens.dart';
import 'home_data.dart';

Color get _okGreen => AppColors.ok;
Color get _dueText => AppColors.dueInk;
Color get _amberLine => AppColors.amberLine;
Color get _lineSoft => AppColors.lineSoft;

/// App shell after joining a mess: bottom nav (হোম · মিল · বাজার · চ্যাট · আরও).
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;
  final _push = PushService.instance;

  void _go(int i) {
    setState(() => _tab = i);
    if (i == 3) {
      // opening the chat answers its mentions
      ref.read(notificationsProvider).markReadWhere((n) => n.type == 'mention');
    }
  }

  @override
  void initState() {
    super.initState();
    _push.pendingTap.addListener(_onPushTap);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = ref.read(sessionProvider);
      if (s.config?.feature('push') ?? true) _push.register(s.appVersion);
      _onPushTap();
    });
  }

  @override
  void dispose() {
    _push.pendingTap.removeListener(_onPushTap);
    super.dispose();
  }

  /// A tapped phone notification: mark it read and open what it is about.
  void _onPushTap() {
    final tap = _push.pendingTap.value;
    if (tap == null || !mounted) return;
    _push.pendingTap.value = null;
    final id = tap['notification_id'];
    if (id != null) {
      ref.read(notificationsProvider).markReadWhere((n) => n.id == id);
    }
    openNotificationTarget(context, tap['type'] ?? '', tap, _go);
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      _HomeTab(onOpenTab: _go),
      ref.watch(sessionProvider).membership!.isManager
          ? const MealEntryScreen()
          : const MealMonthScreen(),
      const BazarScreen(),
      if (ref.watch(sessionProvider).config?.feature('chat') ?? true)
        ChatTab(active: _tab == 3)
      else
        _FeatureOff(title: 'home.chatOff'.tr()),
      const _MoreTab(),
    ];
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(0);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: IndexedStack(index: _tab, children: tabs),
        ),
        bottomNavigationBar: _BottomNav(
          index: _tab,
          onTap: _go,
          chatUnread: _tab == 3 || !(ref.watch(sessionProvider).config?.feature('chat') ?? true)
              ? 0
              : ref.watch(chatProvider).unread,
        ),
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({
    required this.index,
    required this.onTap,
    this.chatUnread = 0,
  });
  final int index;
  final ValueChanged<int> onTap;
  final int chatUnread;

  static List<(IconData, IconData, String)> get _items => [
    (Icons.home_outlined, Icons.home_rounded, 'home.nav.home'.tr()),
    (Icons.restaurant_outlined, Icons.restaurant, 'home.nav.meal'.tr()),
    (Icons.shopping_bag_outlined, Icons.shopping_bag, 'home.nav.bazar'.tr()),
    (Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, 'home.nav.chat'.tr()),
    (Icons.grid_view_outlined, Icons.grid_view_rounded, 'home.nav.more'.tr()),
  ];

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border(top: BorderSide(color: AppColors.line)),
    ),
    child: SafeArea(
      top: false,
      child: SizedBox(
        height: 68,
        child: Row(
          children: [
            for (var i = 0; i < _items.length; i++)
              Expanded(
                child: InkWell(
                  onTap: () => onTap(i),
                  child: Semantics(
                    selected: i == index,
                    button: true,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Badge(
                          isLabelVisible: i == 3 && chatUnread > 0,
                          label: Text(
                            chatUnread > 99 ? '${bnDigits(99)}+' : bnDigits(chatUnread),
                          ),
                          backgroundColor: AppColors.due,
                          child: Icon(
                            i == index ? _items[i].$2 : _items[i].$1,
                            size: 24,
                            color: i == index
                                ? AppColors.primary
                                : AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _items[i].$3,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: i == index
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: i == index
                                ? AppColors.primary
                                : AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

// ------------------------------------------------------------------ home tab
class _HomeTab extends ConsumerWidget {
  const _HomeTab({required this.onOpenTab});
  final ValueChanged<int> onOpenTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final m = s.membership!;
    final data = ref.watch(homeDataProvider);
    final name = _myName(s, data.value);

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(homeDataProvider);
        await ref.read(homeDataProvider.future).then((_) {}, onError: (_) {});
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 24),
        children: [
          _Header(
            subtitle:
                '${bnMonthYear(data.value?.period ?? todayBd())} · ${m.isManager ? 'Manager' : 'Member'}',
            title: m.messName,
            initial: _initial(name),
            avatarUrl: data.value?.mine?['avatar_url'] as String?,
            avatarColor: m.isManager ? AppColors.primary : AppColors.shared,
            unread: ref.watch(notificationsProvider).unread,
            onBell: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => NotificationsScreen(onOpenTab: onOpenTab),
              ),
            ),
            onAvatar: () => onOpenTab(4),
          ),
          const SizedBox(height: 16),
          if (s.updateAvailable) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => launchUrl(Uri.parse(Env.downloadUrl), mode: LaunchMode.externalApplication),
              child: MessageBox(
                'home.updateAvailable'.tr(),
                error: false,
              ),
            ),
            const SizedBox(height: 14),
          ],
          ...data.when(
            loading: () => const [
              Padding(
                padding: EdgeInsets.only(top: 120),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
            error: (e, _) => [
              const SizedBox(height: 40),
              MessageBox(friendlyError(e)),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => ref.invalidate(homeDataProvider),
                child: Text('gate.retry'.tr()),
              ),
            ],
            data: (d) => [
              if ((s.config?.feature('duty') ?? true) && d.duties.isNotEmpty) ...[
                _TodayDutyCard(
                  d: d,
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const DutyScreen())),
                ),
                const SizedBox(height: 14),
              ],
              ...m.isManager
                  ? _managerHome(context, d, m.inviteCode)
                  : _memberHome(context, d, name, s.config),
            ],
          ),
        ],
      ),
    );
  }

  static String _myName(SessionController s, HomeData? d) {
    final fromDb = d?.mine?['full_name'] as String?;
    final fromAuth = s.user?.userMetadata?['full_name'] as String?;
    return (fromDb?.trim().isNotEmpty == true ? fromDb : fromAuth)?.trim() ??
        '';
  }

  static String _initial(String name) =>
      name.isEmpty ? '?' : name.characters.first.toUpperCase();

  // ---- manager
  List<Widget> _managerHome(
    BuildContext context,
    HomeData d,
    String inviteCode,
  ) {
    final tomorrow = d.today.add(const Duration(days: 1));
    final bazarToday = d.bazarOn(d.today), bazarTomorrow = d.bazarOn(tomorrow);
    return [
      if (d.activeMembers <= 1) ...[
        _InviteCard(code: inviteCode, prominent: true),
        const SizedBox(height: 16),
      ],
      Semantics(
        button: true,
        label: 'home.viewSummary'.tr(),
        child: GestureDetector(
          onTap: () => _openSummary(context),
          child: _RateCard(d: d),
        ),
      ),
      const SizedBox(height: 12),
      _MyAccountCard(d: d, onTap: (l) => _openBalance(context, l)),
      const SizedBox(height: 12),
      _CashCard(d: d),
      const SizedBox(height: 16),
      _Panel(
        title: 'home.todayMeals'.tr(namedArgs: {'date': bnDayMonth(d.today)}),
        action: 'home.addEntry'.tr(),
        onAction: () => onOpenTab(1),
        child: _MealCells(counts: d.messMeals, showTotal: true),
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          _QuickAction(
            icon: Icons.restaurant_outlined,
            label: 'home.nav.meal'.tr(),
            onTap: () => onOpenTab(1),
          ),
          _QuickAction(
            icon: Icons.shopping_bag_outlined,
            label: 'home.nav.bazar'.tr(),
            onTap: () async {
              final added = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) =>
                      AddBazarScreen(turnUserId: bazarToday?.userId),
                ),
              );
              if (added == true && context.mounted) {
                showSnack(context, 'home.bazarAdded'.tr());
              }
            },
          ),
          _QuickAction(
            icon: Icons.account_balance_wallet_outlined,
            label: 'Deposit',
            shared: true,
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const DepositScreen())),
          ),
          _QuickAction(
            icon: Icons.house_outlined,
            label: 'home.quickShared'.tr(),
            shared: true,
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const SharedScreen())),
          ),
        ],
      ),
      const SizedBox(height: 16),
      _AmberCard(
        onTap: () => onOpenTab(2),
        leading: bazarToday == null ? null : _initial(bazarToday.name),
        caption: 'home.bazarTurnToday'.tr(),
        title: bazarToday?.name ?? 'home.notDecided'.tr(),
        trailing: bazarTomorrow == null
            ? null
            : 'home.tomorrowName'.tr(namedArgs: {'name': bazarTomorrow.name.split(' ').first}),
      ),
      const SizedBox(height: 16),
      _SectionTitle(
        'home.recent'.tr(),
        action: 'home.seeAll'.tr(),
        onAction: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const ActivityScreen())),
      ),
      const SizedBox(height: 8),
      _WhiteBox(
        child: d.activity.isEmpty
            ? Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'home.noActivity'.tr(),
                  style: TextStyle(fontSize: 14, color: AppColors.muted),
                ),
              )
            : Column(
                children: [
                  for (var i = 0; i < d.activity.length; i++)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        border: i == d.activity.length - 1
                            ? null
                            : Border(
                                bottom: BorderSide(color: _lineSoft),
                              ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              d.activity[i].text,
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                          if (d.activity[i].amount != null)
                            Text(
                              bnMoney(d.activity[i].amount!),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    ];
  }

  // ---- member
  List<Widget> _memberHome(BuildContext context, HomeData d, String name, AppConfig? cfg) {
    final duty = d.myNextDuty, bazar = d.myNextBazar;
    return [
      _MyAccountCard(d: d, onTap: (l) => _openBalance(context, l)),
      const SizedBox(height: 14),
      _CashCard(d: d),
      const SizedBox(height: 14),
      _Panel(
        title: 'home.myMealsToday'.tr(),
        action: 'home.seeAll'.tr(),
        onAction: () => onOpenTab(1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _MealCells(counts: d.myMeals, showTotal: false),
            const SizedBox(height: 10),
            Text(
              'home.mealsNote'.tr(),
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ),
      if (d.menu != null && (cfg?.feature('weekly_menu') ?? true)) ...[
        const SizedBox(height: 14),
        _Panel(
          title: 'home.todayMenu'.tr(),
          action: 'home.fullWeek'.tr(),
          onAction: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const MenuScreen())),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (key, label) in [
                ('breakfast', 'home.meal.breakfast'.tr()),
                ('lunch', 'home.meal.lunch'.tr()),
                ('dinner', 'home.meal.dinner'.tr()),
              ])
                if ((d.menu![key] ?? const []).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$label: ',
                            style: TextStyle(color: AppColors.muted),
                          ),
                          TextSpan(text: d.menu![key]!.join(', ')),
                        ],
                      ),
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.body,
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (cfg?.feature('duty') ?? true) ...[
          Expanded(
            child: _InfoTile(
              caption: 'home.myNextDuty'.tr(),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const DutyScreen())),
              title: duty == null
                  ? 'home.notDecidedShort'.tr()
                  : '${bnRelativeDay(duty.date, d.today)} · ${dutyNameText(duty.duty)}',
            ),
          ),
          const SizedBox(width: 10),
          ],
          Expanded(
            child: _InfoTile(
              caption: 'home.myBazarTurn'.tr(),
              onTap: () => onOpenTab(2),
              title: bazar == null
                  ? 'home.notDecidedShort'.tr()
                  : bnRelativeDay(bazar.date, d.today) == bnDayMonth(bazar.date)
                  ? bnDayMonth(bazar.date)
                  : '${bnRelativeDay(bazar.date, d.today)}, ${bnDayMonth(bazar.date)}',
              amber: true,
            ),
          ),
        ],
      ),
      if (d.notice != null) ...[
        const SizedBox(height: 14),
        GestureDetector(
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const NoticesScreen())),
          child: _NoticeCard(n: d.notice!, today: d.today),
        ),
      ],
    ];
  }
}

void _openBalance(BuildContext context, Ledger ledger) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (_) => MyBalanceScreen(initial: ledger)));

void _openSummary(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const MonthSummaryScreen()));

// ------------------------------------------------------------------ pieces
class _Header extends StatelessWidget {
  const _Header({
    required this.subtitle,
    required this.title,
    required this.initial,
    this.avatarUrl,
    required this.avatarColor,
    required this.unread,
    required this.onBell,
    required this.onAvatar,
  });
  final String subtitle, title, initial;
  final String? avatarUrl;
  final Color avatarColor;
  final int unread;
  final VoidCallback onBell, onAvatar;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              subtitle,
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
      ...[
        Semantics(
          label: unread > 0
              ? 'home.notifUnread'.tr(namedArgs: {'count': bnDigits(unread)})
              : 'Notification',
          button: true,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onBell,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.line),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(
                    Icons.notifications_none_rounded,
                    size: 22,
                    color: AppColors.ink,
                  ),
                  if (unread > 0)
                    Positioned(
                      top: 4,
                      right: 2,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 19),
                        height: 19,
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.due,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.surface, width: 1.5),
                        ),
                        child: Text(
                          unread > 99 ? '${bnDigits(99)}+' : bnDigits(unread),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
      ],
      Semantics(
        label: 'Profile',
        button: true,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onAvatar,
          child: PersonAvatar(name: initial, url: avatarUrl, radius: 22, color: avatarColor),
        ),
      ),
    ],
  );
}

class _RateCard extends StatelessWidget {
  const _RateCard({required this.d});
  final HomeData d;

  @override
  Widget build(BuildContext context) {
    const dim = TextStyle(fontSize: 12, color: Color(0xD9FFFFFF));
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: AppColors.hero,
        borderRadius: BorderRadius.circular(20),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'home.rateNow'.tr(),
                    style: TextStyle(fontSize: 14, color: Color(0xE6FFFFFF)),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0x29FFFFFF),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: AppColors.mint,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text('home.live'.tr(), style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: bnMoney(d.t('meal_rate'))),
                    TextSpan(
                      text: 'home.perMeal'.tr(),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: Color(0xD9FFFFFF),
                      ),
                    ),
                  ],
                ),
                style: const TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Divider(height: 1, color: Color(0x2EFFFFFF)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('home.realCost'.tr(), style: dim),
                      Text(
                        bnMoney(d.t('meal_cost')),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('home.totalMeals'.tr(), style: dim),
                      Text(
                        bnNumber(d.t('total_meals'), maxDecimals: 1),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (d.t('stock_in') != 0 || d.t('stock_out') != 0) ...[
              const SizedBox(height: 8),
              Text(
                'home.costBreak'.tr(
                  namedArgs: {
                    'bazar': bnMoney(d.t('bazar_total')),
                    'in': bnMoney(d.t('stock_in')),
                    'out': bnMoney(d.t('stock_out')),
                  },
                ),
                style: dim,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The mess's cash this month for both khatas (settled at month end, never carried). Everyone sees it.
class _CashCard extends StatelessWidget {
  const _CashCard({required this.d});
  final HomeData d;

  @override
  Widget build(BuildContext context) {
    final byMembers = d.t('bazar_members');
    final cashIn = d.t('meal_deposits') - byMembers; // a member paying a bazar is not cash in hand
    final cash = d.t('meal_carry_out');
    final shared = d.t('shared_carry_out');
    Widget row(String label, String value, Color color, {double size = 13.5}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: size, color: AppColors.muted))),
          Text(value, style: TextStyle(fontSize: size, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.primary, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(10)),
                child: Icon(Icons.account_balance_wallet_outlined, size: 20, color: AppColors.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('home.cash.title'.tr(), style: TextStyle(fontSize: 14, color: AppColors.muted)),
                    Text(
                      bnMoney(cash),
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                        color: cash < 0 ? AppColors.due : AppColors.primaryDark,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: AppColors.surfaceAlt, borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                row('home.cash.deposits'.tr(), '+ ${bnMoney(cashIn)}', _okGreen),
                row('home.cash.fundBazar'.tr(), '− ${bnMoney(d.t('bazar_fund'))}', AppColors.due),
                if (byMembers > 0) ...[
                  Divider(height: 10, color: AppColors.line),
                  row('home.cash.memberBazar'.tr(), bnMoney(byMembers), AppColors.muted, size: 12.5),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: AppColors.sharedSoft, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    (shared < 0 ? 'home.cash.sharedShort' : 'home.cash.shared').tr(),
                    style: TextStyle(fontSize: 13.5, color: AppColors.shared),
                  ),
                ),
                Text(
                  bnMoney(shared),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: shared < 0 ? AppColors.due : AppColors.shared,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// +৳ পাবে (green) / −৳ দেবে (orange) / ৳০ সমান
({Color fg, Color bg, String word}) ledgerTone(num v, {bool member = false}) {
  if (v > 0) {
    return (
      fg: _okGreen,
      bg: AppColors.primarySoft,
      word: (member ? 'home.tone.getYou' : 'home.tone.get').tr(),
    );
  }
  if (v < 0) {
    return (
      fg: AppColors.due,
      bg: AppColors.dueSoft,
      word: (member ? 'home.tone.oweYou' : 'home.tone.owe').tr(),
    );
  }
  return (fg: AppColors.muted, bg: AppColors.ground, word: 'home.tone.even'.tr());
}

/// Today's duty roster, shown at the very top of Home. The signed-in member's own duty comes first and stands out.
class _TodayDutyCard extends StatelessWidget {
  const _TodayDutyCard({required this.d, required this.onTap});
  final HomeData d;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final list = d.todayDuties;
    final mine = list.where((x) => x.userId == d.myId && !x.done).toList();
    final hot = mine.isNotEmpty;
    return Material(
      color: hot ? AppColors.amberSoft : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: hot ? AppColors.amber : AppColors.line, width: hot ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.assignment_turned_in_outlined, size: 20, color: hot ? AppColors.amber : AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'home.duty.title'.tr(namedArgs: {'date': bnDayMonth(d.today)}),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.muted),
                ],
              ),
              if (hot) ...[
                const SizedBox(height: 6),
                Text(
                  'home.duty.yours'.tr(namedArgs: {'duty': mine.map((x) => dutyNameText(x.duty)).join(', ')}),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.creamInk),
                ),
              ],
              const SizedBox(height: 8),
              if (list.isEmpty)
                Text('home.duty.none'.tr(), style: TextStyle(fontSize: 14, color: AppColors.muted))
              else
                for (final x in list)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            dutyNameText(x.duty),
                            style: TextStyle(fontSize: 14, color: AppColors.muted),
                          ),
                        ),
                        Flexible(
                          flex: 2,
                          child: Text(
                            x.userId == d.myId ? 'home.duty.you'.tr() : x.name,
                            textAlign: TextAlign.end,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: x.userId == d.myId ? AppColors.primary : AppColors.ink,
                            ),
                          ),
                        ),
                        if (x.done) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.check_circle_rounded, size: 16, color: _okGreen),
                        ],
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The signed-in member's whole month in one card: meals × rate, what they deposited, and what is left to pay.
class _MyAccountCard extends StatelessWidget {
  const _MyAccountCard({required this.d, required this.onTap});
  final HomeData d;
  final ValueChanged<Ledger> onTap;

  @override
  Widget build(BuildContext context) {
    final meals = d.m('meals'), mealCost = d.m('meal_cost'), mealDep = d.m('meal_deposit'), mealBal = d.m('meal_balance');
    final sharedCost = d.m('shared_cost'), sharedDep = d.m('shared_deposit'), sharedBal = d.m('shared_balance');
    final total = mealBal + sharedBal;
    final showShared = sharedCost != 0 || sharedDep != 0;

    Widget line(String k, String v, {Color? color, bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(k, style: TextStyle(fontSize: 13.5, color: AppColors.muted))),
          Text(
            v,
            style: TextStyle(
              fontSize: bold ? 15 : 13.5,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
              color: color ?? AppColors.ink,
            ),
          ),
        ],
      ),
    );

    Widget result(num v) => line(
      v < 0 ? 'home.acc.toPay'.tr() : (v > 0 ? 'home.acc.toGet'.tr() : 'home.acc.even'.tr()),
      bnMoney(v.abs()),
      color: v < 0 ? AppColors.due : (v > 0 ? _okGreen : AppColors.muted),
      bold: true,
    );

    Widget block(Ledger l, Color bg, String title, List<Widget> rows) => Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onTap(l),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: ledgerColor(l))),
              const SizedBox(height: 2),
              ...rows,
            ],
          ),
        ),
      ),
    );

    return _WhiteBox(
      radius: 18,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'home.acc.title'.tr(namedArgs: {'month': 'common.month.${d.period.month}'.tr()}),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                'home.acc.rate'.tr(namedArgs: {'rate': bnMoney(d.t('meal_rate'))}),
                style: TextStyle(fontSize: 12.5, color: AppColors.muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          block(Ledger.meal, AppColors.surfaceAlt, 'Meal', [
            line(
              'home.acc.mealCost'.tr(namedArgs: {
                'meals': bnNumber(meals, maxDecimals: 1),
                'rate': bnMoney(d.t('meal_rate')),
              }),
              bnMoney(mealCost),
            ),
            line('home.acc.deposited'.tr(), bnMoney(mealDep)),
            Divider(height: 10, color: AppColors.line),
            result(mealBal),
          ]),
          if (showShared) ...[
            const SizedBox(height: 8),
            block(Ledger.shared, AppColors.sharedSoft, 'Shared', [
              line('home.acc.sharedCost'.tr(), bnMoney(sharedCost)),
              line('home.acc.deposited'.tr(), bnMoney(sharedDep)),
              Divider(height: 10, color: AppColors.line),
              result(sharedBal),
            ]),
          ],
          if (showShared) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: total < 0 ? AppColors.dueSoft : (total > 0 ? AppColors.primarySoft : AppColors.ground),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      total < 0
                          ? 'home.acc.totalPay'.tr()
                          : (total > 0 ? 'home.acc.totalGet'.tr() : 'home.acc.totalEven'.tr()),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: total < 0 ? _dueText : _okGreen),
                    ),
                  ),
                  Text(
                    bnMoney(total.abs()),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: total < 0 ? AppColors.due : (total > 0 ? _okGreen : AppColors.muted),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WhiteBox extends StatelessWidget {
  const _WhiteBox({required this.child, this.padding, this.radius = 16});
  final Widget child;
  final EdgeInsets? padding;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: AppColors.line),
    ),
    child: child,
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      if (action != null)
        InkWell(
          onTap: onAction,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Text(
              action!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
          ),
        ),
    ],
  );
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.child,
    this.action,
    this.onAction,
  });
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final Widget child;

  @override
  Widget build(BuildContext context) => _WhiteBox(
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(title, action: action, onAction: onAction),
        const SizedBox(height: 10),
        child,
      ],
    ),
  );
}

class _MealCells extends StatelessWidget {
  const _MealCells({required this.counts, required this.showTotal});
  final MealCounts counts;
  final bool showTotal;

  @override
  Widget build(BuildContext context) {
    final cells = [
      ('home.meal.breakfast'.tr(), counts.breakfast, false),
      ('home.meal.lunch'.tr(), counts.lunch, false),
      ('home.meal.dinner'.tr(), counts.dinner, false),
      if (showTotal) ('home.meal.total'.tr(), counts.total, true),
    ];
    return Row(
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: () {
              final (label, n, total) = cells[i];
              // member view: highlight meals taken; manager view: highlight the total
              final hi = showTotal ? total : n > 0;
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: hi ? AppColors.primarySoft : AppColors.ground,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text(
                      bnNumber(n, maxDecimals: 1),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: hi ? AppColors.primary : AppColors.ink,
                      ),
                    ),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        color: hi ? AppColors.primary : AppColors.muted,
                      ),
                    ),
                  ],
                ),
              );
            }(),
          ),
        ],
      ],
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.shared = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool shared;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: shared ? AppColors.sharedSoft : AppColors.primarySoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                icon,
                size: 22,
                color: shared ? AppColors.shared : AppColors.primary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    ),
  );
}

class _AmberCard extends StatelessWidget {
  const _AmberCard({
    required this.caption,
    required this.title,
    this.leading,
    this.trailing,
    this.onTap,
  });
  final String caption, title;
  final String? leading, trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.amberSoft,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: _amberLine),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: AppColors.surface,
              child: leading == null
                  ? Icon(
                      Icons.shopping_bag_outlined,
                      size: 20,
                      color: AppColors.creamInk,
                    )
                  : Text(
                      leading!,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.creamInk,
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    caption,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.amber,
                    ),
                  ),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null)
              Text(
                trailing!,
                style: TextStyle(fontSize: 12, color: AppColors.amber),
              ),
          ],
        ),
      ),
    ),
  );
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.caption,
    required this.title,
    this.amber = false,
    this.onTap,
  });
  final String caption, title;
  final bool amber;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: amber ? AppColors.amberSoft : AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: amber ? _amberLine : AppColors.line),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              caption,
              style: TextStyle(
                fontSize: 12,
                color: amber ? AppColors.amber : AppColors.muted,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ),
  );
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.n, required this.today});
  final NoticeItem n;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final h = n.at.hour % 12 == 0 ? 12 : n.at.hour % 12;
    final time =
        '${bnDigits(h)}:${bnDigits(n.at.minute.toString().padLeft(2, '0'))}';
    final meta = [
      if (n.author.isNotEmpty) n.author,
      '${bnRelativeDay(n.at, today)} $time',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.due, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            (n.urgent ? 'home.notice.urgent' : 'home.notice.new').tr(),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.due,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            n.title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            meta,
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _InviteCard extends StatelessWidget {
  const _InviteCard({required this.code, this.prominent = false});
  final String code;
  final bool prominent;

  @override
  Widget build(BuildContext context) => _WhiteBox(
    padding: const EdgeInsets.all(14),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                prominent ? 'home.invite.addMembers'.tr() : 'Invite code',
                style: TextStyle(
                  fontSize: prominent ? 15 : 13,
                  fontWeight: prominent ? FontWeight.w600 : FontWeight.w400,
                  color: prominent ? AppColors.ink : AppColors.muted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                code,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 4,
                ),
              ),
              Text(
                'home.invite.hint'.tr(),
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ],
          ),
        ),
        IconButton.filledTonal(
          tooltip: 'home.invite.copyTip'.tr(),
          icon: const Icon(Icons.copy_rounded),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: code));
            showSnack(context, 'home.invite.copied'.tr());
          },
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------------ other tabs
/// One row of the More tab.
typedef MoreItem = ({
  IconData icon,
  Color color,
  String title,
  String hint,
  VoidCallback onTap,
});

class _MoreTab extends ConsumerWidget {
  const _MoreTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final m = s.membership!;
    final name = _HomeTab._myName(s, ref.watch(homeDataProvider).value);
    void open(Widget page) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

    final money = <MoreItem>[
      (
        icon: Icons.receipt_long_outlined,
        color: AppColors.primary,
        title: 'home.more.myBalance'.tr(),
        hint: 'home.more.myBalanceHint'.tr(),
        onTap: () => _openBalance(context, Ledger.meal),
      ),
      (
        icon: Icons.summarize_outlined,
        color: AppColors.primary,
        title: 'home.more.summary'.tr(),
        hint: 'home.more.summaryHint'.tr(),
        onTap: () => _openSummary(context),
      ),
      (
        icon: Icons.account_balance_wallet_outlined,
        color: AppColors.shared,
        title: 'Deposit',
        hint: 'home.more.depositHint'.tr(),
        onTap: () => open(const DepositScreen()),
      ),
      (
        icon: Icons.house_outlined,
        color: AppColors.shared,
        title: 'home.more.shared'.tr(),
        hint: 'home.more.sharedHint'.tr(),
        onTap: () => open(const SharedScreen()),
      ),
    ];
    final life = <MoreItem>[
      (
        icon: Icons.campaign_outlined,
        color: AppColors.amber,
        title: 'Notice Board',
        hint: 'home.more.noticeHint'.tr(),
        onTap: () => open(const NoticesScreen()),
      ),
      if (s.config?.feature('duty') ?? true)
      (
        icon: Icons.checklist_rounded,
        color: AppColors.amber,
        title: 'Duty Roster',
        hint: 'home.more.dutyHint'.tr(),
        onTap: () => open(const DutyScreen()),
      ),
      if (s.config?.feature('weekly_menu') ?? true)
      (
        icon: Icons.restaurant_menu_rounded,
        color: AppColors.amber,
        title: 'home.more.menu'.tr(),
        hint: 'home.more.menuHint'.tr(),
        onTap: () => open(const MenuScreen()),
      ),
      if (s.config?.feature('poll') ?? true)
      (
        icon: Icons.how_to_vote_outlined,
        color: AppColors.amber,
        title: 'Poll',
        hint: 'home.more.pollHint'.tr(),
        onTap: () => open(const PollsScreen()),
      ),
    ];
    final mess = <MoreItem>[
      (
        icon: Icons.group_outlined,
        color: AppColors.primary,
        title: 'Member',
        hint: (m.isManager ? 'home.more.memberHintManager' : 'home.more.memberHint').tr(),
        onTap: () => open(const MembersScreen()),
      ),
      (
        icon: Icons.history_rounded,
        color: AppColors.primary,
        title: 'Activity Log',
        hint: 'home.more.activityHint'.tr(),
        onTap: () => open(const ActivityScreen()),
      ),
      (
        icon: Icons.settings_outlined,
        color: AppColors.primary,
        title: 'Settings',
        hint: 'home.more.settingsHint'.tr(),
        onTap: () => open(const SettingsScreen()),
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 24),
      children: [
        Text(
          'home.nav.more'.tr(),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 16),
        _WhiteBox(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => open(const SettingsScreen()),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    PersonAvatar(
                      name: name,
                      url: ref.watch(homeDataProvider).value?.mine?['avatar_url'] as String?,
                      radius: 26,
                      color: m.isManager ? AppColors.primary : AppColors.shared,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${m.messName} · '
                            '${m.isManager ? 'Manager' : 'Member'}',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (m.isManager) ...[
          const SizedBox(height: 12),
          _InviteCard(code: m.inviteCode),
        ],
        const SizedBox(height: 22),
        _MoreGroup(title: 'home.more.groupMoney'.tr(), items: money),
        const SizedBox(height: 22),
        _MoreGroup(title: 'home.more.groupLife'.tr(), items: life),
        const SizedBox(height: 22),
        _MoreGroup(title: 'home.more.groupMess'.tr(), items: mess),
        const SizedBox(height: 22),
        _MoreGroup(
          title: 'home.more.groupHelp'.tr(),
          items: [
            (
              icon: Icons.support_agent_rounded,
              color: AppColors.shared,
              title: 'home.more.support'.tr(),
              hint: 'home.more.supportHint'.tr(),
              onTap: () => open(const SupportScreen()),
            ),
            if (m.isManager)
              (
                icon: Icons.forum_outlined,
                color: AppColors.shared,
                title: 'home.more.adminChat'.tr(),
                hint: 'home.more.adminChatHint'.tr(),
                onTap: () => open(const AdminChatScreen()),
              ),
          ],
        ),
        const SizedBox(height: 22),
        _WhiteBox(
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    Icons.logout_rounded,
                    color: AppColors.due,
                  ),
                  title: Text(
                    'home.more.leave'.tr(),
                    style: TextStyle(color: AppColors.due),
                  ),
                  onTap: () => confirmLeaveMess(context, s),
                ),
                Divider(height: 1, color: _lineSoft),
                ListTile(
                  leading: Icon(
                    Icons.power_settings_new_rounded,
                    color: AppColors.muted,
                  ),
                  title: const Text('Logout'),
                  onTap: s.signOut,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MoreGroup extends StatelessWidget {
  const _MoreGroup({required this.title, required this.items});
  final String title;
  final List<MoreItem> items;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.muted,
          ),
        ),
      ),
      _WhiteBox(
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              for (final (i, it) in items.indexed) ...[
                if (i > 0)
                  Divider(height: 1, indent: 64, color: _lineSoft),
                ListTile(
                  leading: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: it.color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(it.icon, color: it.color, size: 20),
                  ),
                  title: Text(
                    it.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    it.hint,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.muted,
                    ),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.muted,
                  ),
                  onTap: it.onTap,
                ),
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

/// Shown in place of a feature the admin team has switched off.
class _FeatureOff extends StatelessWidget {
  const _FeatureOff({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.pause_circle_outline_rounded, size: 56, color: AppColors.muted),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            'home.featureOff'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted),
          ),
        ],
      ),
    ),
  );
}
