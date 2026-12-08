import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/fmt.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../mess/home_data.dart' show homeDataProvider, menuDay, todayBd;
import '../session/session_controller.dart';
import 'menu_data.dart';
import 'menu_edit_screen.dart';

/// The week's menu, Saturday to Friday, today marked. Managers get a way into the editor.
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  MenuWeek? _menu;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    try {
      final m = await loadMenu(s.client, s.membership!.messId, menuWeekStart(todayBd()));
      if (mounted) setState(() => _menu = m);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  Future<void> _edit() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => MenuEditScreen(initial: _menu!)));
    ref.invalidate(homeDataProvider);
    await _load();
  }

  Future<void> _turnOn() async {
    setState(() => _busy = true);
    final s = ref.read(sessionProvider);
    try {
      await setMenuFlags(s.client, s.membership!.messId, enabled: true);
      await _load();
      if (mounted) await _edit();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(sessionProvider).membership!.isManager;
    final m = _menu;
    final today = menuDay(todayBd());

    return Scaffold(
      appBar: AppBar(title: Text('menu.title'.tr())),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
          children: [
            if (_error != null) ...[
              MessageBox(_error!),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: Text('gate.retry'.tr())),
            ] else if (m == null)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (!m.enabled)
              _Off(manager: manager, busy: _busy, onTurnOn: _turnOn)
            else ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      menuWeekLabel(m.weekStart),
                      style: TextStyle(fontSize: 14, color: AppColors.muted),
                    ),
                  ),
                  if (manager)
                    TextButton.icon(
                      onPressed: _edit,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text('menu.editTitle'.tr()),
                    ),
                ],
              ),
              if (m.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    manager
                        ? 'menu.emptyManager'.tr()
                        : 'menu.emptyMember'.tr(),
                    style: TextStyle(fontSize: 14, color: AppColors.muted),
                  ),
                ),
              for (var d = 0; d < 7; d++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _DayCard(day: d, today: d == today, menu: m),
                ),
              if (!m.repeat)
                Text('menu.thisWeekOnly'.tr(), style: TextStyle(fontSize: 13, color: AppColors.muted)),
            ],
          ],
        ),
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.day, required this.today, required this.menu});
  final int day;
  final bool today;
  final MenuWeek menu;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: today ? AppColors.primary : AppColors.line, width: today ? 1.5 : 1),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 56,
          child: Text(
            today ? 'common.today'.tr() : weekdayShort(day),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: today ? AppColors.primary : AppColors.ink,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (key, label) in mealTimes)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$label: ',
                        style: TextStyle(color: AppColors.muted),
                      ),
                      TextSpan(text: menu.items(day, key).isEmpty ? '—' : menu.items(day, key).join(', ')),
                    ],
                  ),
                  style: const TextStyle(fontSize: 14, height: 1.45),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Off extends StatelessWidget {
  const _Off({required this.manager, required this.busy, required this.onTurnOn});
  final bool manager, busy;
  final VoidCallback onTurnOn;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 40, 8, 0),
    child: Column(
      children: [
        Icon(Icons.restaurant_menu_rounded, size: 44, color: AppColors.muted),
        const SizedBox(height: 10),
        Text(
          manager ? 'menu.offManager'.tr() : 'menu.offMember'.tr(),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          manager
              ? 'menu.offHintManager'.tr()
              : 'menu.offHintMember'.tr(),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.muted),
        ),
        if (manager) ...[
          const SizedBox(height: 18),
          PrimaryButton(label: 'menu.turnOn'.tr(), loading: busy, onPressed: onTurnOn),
        ],
      ],
    ),
  );
}
