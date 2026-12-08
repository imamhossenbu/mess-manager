import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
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

const _okGreen = Color(0xFF0F6B45);
const _dueText = Color(0xFF8A2F08);
const _amberLine = Color(0xFFF3DFB5);
const _lineSoft = Color(0xFFEEF1EE);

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
        const _FeatureOff(title: 'চ্যাট এখন বন্ধ'),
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

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'হোম'),
    (Icons.restaurant_outlined, Icons.restaurant, 'মিল'),
    (Icons.shopping_bag_outlined, Icons.shopping_bag, 'বাজার'),
    (Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, 'চ্যাট'),
    (Icons.grid_view_outlined, Icons.grid_view_rounded, 'আরও'),
  ];

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: Colors.white,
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
                            chatUnread > 99 ? '৯৯+' : bnDigits(chatUnread),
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
            const MessageBox(
              'App-এর নতুন version এসেছে। Play Store থেকে update করে নিন।',
              error: false,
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
                child: const Text('আবার চেষ্টা করুন'),
              ),
            ],
            data: (d) => m.isManager
                ? _managerHome(context, d, m.inviteCode)
                : _memberHome(context, d, name, s.config),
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
        label: 'মাসের Summary দেখুন',
        child: GestureDetector(
          onTap: () => _openSummary(context),
          child: _RateCard(d: d),
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _LedgerTile(
              label: 'আমার Meal খাতা',
              value: d.m('meal_balance'),
              onTap: () => _openBalance(context, Ledger.meal),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _LedgerTile(
              label: 'আমার Shared খাতা',
              value: d.m('shared_balance'),
              onTap: () => _openBalance(context, Ledger.shared),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      _Panel(
        title: 'আজকের মিল · ${bnDayMonth(d.today)}',
        action: 'এন্ট্রি দিন',
        onAction: () => onOpenTab(1),
        child: _MealCells(counts: d.messMeals, showTotal: true),
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          _QuickAction(
            icon: Icons.restaurant_outlined,
            label: 'মিল',
            onTap: () => onOpenTab(1),
          ),
          _QuickAction(
            icon: Icons.shopping_bag_outlined,
            label: 'বাজার',
            onTap: () async {
              final added = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) =>
                      AddBazarScreen(turnUserId: bazarToday?.userId),
                ),
              );
              if (added == true && context.mounted)
                showSnack(context, 'বাজার যোগ হয়েছে');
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
            label: 'Shared খরচ',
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
        caption: 'আজ বাজারের পালা',
        title: bazarToday?.name ?? 'এখনো ঠিক করা হয়নি',
        trailing: bazarTomorrow == null
            ? null
            : 'কাল: ${bazarTomorrow.name.split(' ').first}',
      ),
      const SizedBox(height: 16),
      _SectionTitle(
        'সাম্প্রতিক পরিবর্তন',
        action: 'সব দেখুন',
        onAction: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const ActivityScreen())),
      ),
      const SizedBox(height: 8),
      _WhiteBox(
        child: d.activity.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'এখনো কোনো হিসাব যোগ হয়নি',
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
                            : const Border(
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
      _WhiteBox(
        radius: 18,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'স্বাগতম, ${name.split(' ').first}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _SoftLedger(
                    label: 'আমার Meal খাতা',
                    value: d.m('meal_balance'),
                    onTap: () => _openBalance(context, Ledger.meal),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SoftLedger(
                    label: 'আমার Shared খাতা',
                    value: d.m('shared_balance'),
                    onTap: () => _openBalance(context, Ledger.shared),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(height: 1, color: _lineSoft),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _KeyValue(
                    'Meal rate এখন ',
                    '৳${bnNumber(d.t('meal_rate'))}',
                  ),
                ),
                _KeyValue('আমার মিল ', bnNumber(d.m('meals'), maxDecimals: 1)),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _Panel(
        title: 'আজ আমার মিল',
        action: 'সব দেখুন',
        onAction: () => onOpenTab(1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _MealCells(counts: d.myMeals, showTotal: false),
            const SizedBox(height: 10),
            const Text(
              'মিল manager যোগ করে। ভুল মনে হলে মিলে ট্যাপ করে comment দিন।',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ),
      if (d.menu != null && (cfg?.feature('weekly_menu') ?? true)) ...[
        const SizedBox(height: 14),
        _Panel(
          title: 'আজকের menu',
          action: 'পুরো সপ্তাহ',
          onAction: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const MenuScreen())),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (key, label) in const [
                ('breakfast', 'সকাল'),
                ('lunch', 'দুপুর'),
                ('dinner', 'রাত'),
              ])
                if ((d.menu![key] ?? const []).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$label: ',
                            style: const TextStyle(color: AppColors.muted),
                          ),
                          TextSpan(text: d.menu![key]!.join(', ')),
                        ],
                      ),
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF3D4A43),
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
              caption: 'আমার পরের duty',
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const DutyScreen())),
              title: duty == null
                  ? 'এখনো ঠিক হয়নি'
                  : '${bnRelativeDay(duty.date, d.today)} · ${duty.duty}',
            ),
          ),
          const SizedBox(width: 10),
          ],
          Expanded(
            child: _InfoTile(
              caption: 'আমার বাজারের পালা',
              onTap: () => onOpenTab(2),
              title: bazar == null
                  ? 'এখনো ঠিক হয়নি'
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
    required this.avatarColor,
    required this.unread,
    required this.onBell,
    required this.onAvatar,
  });
  final String subtitle, title, initial;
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
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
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
              ? 'Notification, ${bnDigits(unread)}টি না পড়া'
              : 'Notification',
          button: true,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onBell,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.line),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const Icon(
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
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        child: Text(
                          unread > 99 ? '৯৯+' : bnDigits(unread),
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
          child: CircleAvatar(
            radius: 22,
            backgroundColor: avatarColor,
            child: Text(
              initial,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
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
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'এখনকার Meal Rate',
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
                        decoration: const BoxDecoration(
                          color: AppColors.mint,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text('লাইভ', style: TextStyle(fontSize: 12)),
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
                    TextSpan(text: '৳${bnNumber(d.t('meal_rate'))}'),
                    const TextSpan(
                      text: ' / মিল',
                      style: TextStyle(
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
                      const Text('মোট বাজার', style: dim),
                      Text(
                        bnMoney(d.t('bazar_total')),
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
                      const Text('মোট মিল', style: dim),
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
          ],
        ),
      ),
    );
  }
}

/// +৳ পাবে (green) / −৳ দেবে (orange) / ৳০ সমান
({Color fg, Color bg, String word}) _tone(num v, {bool member = false}) {
  if (v > 0)
    return (
      fg: _okGreen,
      bg: AppColors.primarySoft,
      word: member ? 'পাবেন' : 'পাবে',
    );
  if (v < 0)
    return (
      fg: AppColors.due,
      bg: AppColors.dueSoft,
      word: member ? 'দিতে হবে' : 'দেবে',
    );
  return (fg: AppColors.muted, bg: AppColors.ground, word: 'হিসাব সমান');
}

class _LedgerTile extends StatelessWidget {
  const _LedgerTile({required this.label, required this.value, this.onTap});
  final String label;
  final num value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = _tone(value);
    return _WhiteBox(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontSize: 13, color: AppColors.muted),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    bnMoney(value, withPlus: true),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: value == 0 ? AppColors.ink : t.fg,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: t.bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    t.word,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: t.fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SoftLedger extends StatelessWidget {
  const _SoftLedger({required this.label, required this.value, this.onTap});
  final String label;
  final num value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = _tone(value, member: true);
    final ink = value < 0 ? _dueText : (value > 0 ? _okGreen : AppColors.muted);
    return Material(
      color: t.bg,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: ink)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  bnMoney(value, withPlus: true),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: value == 0 ? AppColors.ink : t.fg,
                  ),
                ),
              ),
              Text(
                t.word,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KeyValue extends StatelessWidget {
  const _KeyValue(this.k, this.v);
  final String k, v;
  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: k),
        TextSpan(
          text: v,
          style: const TextStyle(
            color: AppColors.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
    style: const TextStyle(fontSize: 14, color: AppColors.muted),
  );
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
      color: Colors.white,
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
              style: const TextStyle(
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
      ('সকাল', counts.breakfast, false),
      ('দুপুর', counts.lunch, false),
      ('রাত', counts.dinner, false),
      if (showTotal) ('মোট', counts.total, true),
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
      side: const BorderSide(color: _amberLine),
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
              backgroundColor: Colors.white,
              child: leading == null
                  ? const Icon(
                      Icons.shopping_bag_outlined,
                      size: 20,
                      color: Color(0xFF8A5300),
                    )
                  : Text(
                      leading!,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF8A5300),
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
                    style: const TextStyle(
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
                style: const TextStyle(fontSize: 12, color: AppColors.amber),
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
    color: amber ? AppColors.amberSoft : Colors.white,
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.due, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            n.urgent ? 'জরুরি Notice' : 'নতুন Notice',
            style: const TextStyle(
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
            style: const TextStyle(fontSize: 13, color: AppColors.muted),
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
                prominent ? 'সদস্যদের যোগ করুন' : 'Invite code',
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
              const Text(
                'এই code দিয়ে অন্যরা mess-এ যোগ দেবে',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ],
          ),
        ),
        IconButton.filledTonal(
          tooltip: 'Code copy করুন',
          icon: const Icon(Icons.copy_rounded),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: code));
            showSnack(context, 'Invite code copy হয়েছে');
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
        title: 'আমার হিসাব',
        hint: 'Meal আর Shared খাতা, কত বাকি',
        onTap: () => _openBalance(context, Ledger.meal),
      ),
      (
        icon: Icons.summarize_outlined,
        color: AppColors.primary,
        title: 'মাসের Summary',
        hint: 'Meal rate, সবার হিসাব, মাস বন্ধ',
        onTap: () => _openSummary(context),
      ),
      (
        icon: Icons.account_balance_wallet_outlined,
        color: AppColors.shared,
        title: 'Deposit',
        hint: 'কে কত টাকা দিয়েছে',
        onTap: () => open(const DepositScreen()),
      ),
      (
        icon: Icons.house_outlined,
        color: AppColors.shared,
        title: 'Shared খরচ',
        hint: 'বাসা ভাড়া, বিদ্যুৎ, গ্যাস, বুয়া',
        onTap: () => open(const SharedScreen()),
      ),
    ];
    final life = <MoreItem>[
      (
        icon: Icons.campaign_outlined,
        color: AppColors.amber,
        title: 'Notice Board',
        hint: 'মেসের ঘোষণা আর নিয়ম',
        onTap: () => open(const NoticesScreen()),
      ),
      if (s.config?.feature('duty') ?? true)
      (
        icon: Icons.checklist_rounded,
        color: AppColors.amber,
        title: 'Duty Roster',
        hint: 'বাজার, রান্না, পরিষ্কারের পালা',
        onTap: () => open(const DutyScreen()),
      ),
      if (s.config?.feature('weekly_menu') ?? true)
      (
        icon: Icons.restaurant_menu_rounded,
        color: AppColors.amber,
        title: 'সাপ্তাহিক Menu',
        hint: 'কোন দিন কী রান্না হবে',
        onTap: () => open(const MenuScreen()),
      ),
      if (s.config?.feature('poll') ?? true)
      (
        icon: Icons.how_to_vote_outlined,
        color: AppColors.amber,
        title: 'Poll',
        hint: 'ভোট দিয়ে সিদ্ধান্ত নিন',
        onTap: () => open(const PollsScreen()),
      ),
    ];
    final mess = <MoreItem>[
      (
        icon: Icons.group_outlined,
        color: AppColors.primary,
        title: 'Member',
        hint: m.isManager ? 'Member যোগ, বাদ, manager করা' : 'মেসে কারা আছে',
        onTap: () => open(const MembersScreen()),
      ),
      (
        icon: Icons.history_rounded,
        color: AppColors.primary,
        title: 'Activity Log',
        hint: 'কে কখন কী বদলেছে',
        onTap: () => open(const ActivityScreen()),
      ),
      (
        icon: Icons.settings_outlined,
        color: AppColors.primary,
        title: 'Settings',
        hint: 'Profile, password, মেসের নিয়ম',
        onTap: () => open(const SettingsScreen()),
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 24),
      children: [
        const Text(
          'আরও',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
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
                    CircleAvatar(
                      radius: 26,
                      backgroundColor: m.isManager
                          ? AppColors.primary
                          : AppColors.shared,
                      child: Text(
                        _HomeTab._initial(name),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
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
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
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
        _MoreGroup(title: 'হিসাব-নিকাশ', items: money),
        const SizedBox(height: 22),
        _MoreGroup(title: 'মেসের কাজ', items: life),
        const SizedBox(height: 22),
        _MoreGroup(title: 'মেস', items: mess),
        const SizedBox(height: 22),
        _MoreGroup(
          title: 'সাহায্য',
          items: [
            (
              icon: Icons.support_agent_rounded,
              color: AppColors.shared,
              title: 'Help ও Support',
              hint: 'হিসাব বা app নিয়ে প্রশ্ন, উত্তর দেবে app-এর টিম',
              onTap: () => open(const SupportScreen()),
            ),
            if (m.isManager)
              (
                icon: Icons.forum_outlined,
                color: AppColors.shared,
                title: 'Admin টিমকে লিখুন',
                hint: 'Manager হিসেবে app-এর টিমের সাথে সরাসরি কথা',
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
                  leading: const Icon(
                    Icons.logout_rounded,
                    color: AppColors.due,
                  ),
                  title: const Text(
                    'Mess ছেড়ে দিন',
                    style: TextStyle(color: AppColors.due),
                  ),
                  onTap: () => confirmLeaveMess(context, s),
                ),
                const Divider(height: 1, color: _lineSoft),
                ListTile(
                  leading: const Icon(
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
          style: const TextStyle(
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
                  const Divider(height: 1, indent: 64, color: _lineSoft),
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
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.muted,
                    ),
                  ),
                  trailing: const Icon(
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
          const Icon(Icons.pause_circle_outline_rounded, size: 56, color: AppColors.muted),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          const Text(
            'কিছু সময়ের জন্য বন্ধ রাখা হয়েছে। শীঘ্রই আবার চালু হবে।',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted),
          ),
        ],
      ),
    ),
  );
}
