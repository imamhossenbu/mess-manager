import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/language.dart';
import '../../core/theme.dart';
import '../../core/theme_mode.dart';
import '../../widgets/avatar.dart';
import '../../widgets/common.dart';
import '../lock/app_lock.dart';
import '../lock/lock_screens.dart' show AppLockSettingsScreen;
import '../members/members_screen.dart';
import '../menu/menu_data.dart' show setMenuFlags;
import '../menu/menu_screen.dart';
import '../mess/home_data.dart' show homeDataProvider;
import '../notifications/notifications_screen.dart' show NotificationPrefsScreen;
import '../session/session_controller.dart';
import '../summary/month_summary_screen.dart';
import 'account_screens.dart';
import 'settings_data.dart';

Color get _lineSoft => AppColors.lineSoft;

/// Leaves the mess after a confirm. Old records stay with the mess.
Future<void> confirmLeaveMess(BuildContext context, SessionController s) async {
  final ok = await showConfirmDialog(
    context,
    title: 'settings.leave.title'.tr(),
    message: 'settings.leave.message'.tr(),
    confirmLabel: 'settings.leave.confirm'.tr(),
    danger: true,
  );
  if (ok != true) return;
  try {
    await s.client.rpc('leave_mess');
    await s.refreshMembership();
  } catch (e) {
    if (context.mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
  }
}

String initialOfName(String name) => name.isEmpty ? '?' : name.characters.first.toUpperCase();

/// Profile, mess settings (manager only) and account actions.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool? _custom; // optimistic values while saving
  bool? _menu;
  bool _saving = false;

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _saving = true);
    try {
      await job();
      ref.invalidate(settingsProvider);
      ref.invalidate(homeDataProvider);
      await ref.read(settingsProvider.future);
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
    if (mounted) {
      setState(() {
        _saving = false;
        _custom = null;
        _menu = null;
      });
    }
  }

  void _open(Widget screen) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final m = s.membership!;
    final data = ref.watch(settingsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        bottom: _saving
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(friendlyError(e), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(settingsProvider),
                  child: Text('gate.retry'.tr()),
                ),
              ],
            ),
          ),
        ),
        data: (d) {
          final custom = _custom ?? d.customSplit;
          final menu = _menu ?? d.menuEnabled;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
            children: [
              _Box(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    PersonAvatar(
                      name: d.name,
                      url: d.avatarUrl,
                      radius: 26,
                      color: m.isManager ? AppColors.primary : AppColors.shared,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                          Text(
                            d.email,
                            style: TextStyle(fontSize: 13, color: AppColors.muted),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (d.room?.trim().isNotEmpty == true) 'members.room'.tr(namedArgs: {'room': bnDigits(d.room!.trim())}),
                              m.isManager ? 'Manager' : 'Member',
                            ].join(' · '),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: m.isManager ? AppColors.primary : AppColors.shared,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                      onPressed: () async {
                        await Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => EditProfileScreen(initial: d)));
                        ref.invalidate(settingsProvider);
                        ref.invalidate(homeDataProvider);
                      },
                      child: const Text('Edit'),
                    ),
                  ],
                ),
              ),
              if (m.isManager) ...[
                _Head('Mess settings', note: 'settings.managersOnly'.tr()),
                _Box(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
                        child: Text('settings.split.title'.tr(), style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      RadioGroup<bool>(
                        groupValue: custom,
                        onChanged: (v) {
                          if (_saving || v == null || v == custom) return;
                          setState(() => _custom = v);
                          _run(() => setDefaultSplit(s.client, m.messId, v));
                        },
                        child: Column(
                          children: [
                            RadioListTile<bool>(
                              value: false,
                              title: Text('settings.split.equal'.tr()),
                              subtitle: Text('settings.split.equalSub'.tr()),
                              dense: true,
                            ),
                            RadioListTile<bool>(
                              value: true,
                              title: Text('settings.split.custom'.tr()),
                              subtitle: Text('settings.split.customSub'.tr()),
                              dense: true,
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Text(
                          'settings.split.note'.tr(),
                          style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                        ),
                      ),
                      Divider(height: 1, color: _lineSoft),
                      SwitchListTile(
                        value: menu,
                        onChanged: _saving
                            ? null
                            : (v) {
                                setState(() => _menu = v);
                                _run(() => setMenuFlags(s.client, m.messId, enabled: v));
                              },
                        title: Text('settings.menu.title'.tr(), style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('settings.menu.sub'.tr()),
                      ),
                      Divider(height: 1, color: _lineSoft),
                      _Link(
                        icon: Icons.restaurant_menu_rounded,
                        label: 'settings.menu.edit'.tr(),
                        onTap: () => _open(const MenuScreen()),
                      ),
                      Divider(height: 1, color: _lineSoft),
                      _Link(
                        icon: Icons.group_outlined,
                        label: 'settings.people.label'.tr(),
                        value: 'settings.people.value'.tr(
                          namedArgs: {
                            'members': countLabel('settings.people.members', d.members),
                            'managers': countLabel('settings.people.managers', d.managers),
                          },
                        ),
                        onTap: () => _open(const MembersScreen()),
                      ),
                      Divider(height: 1, color: _lineSoft),
                      _Link(
                        icon: Icons.event_repeat_rounded,
                        label: 'settings.months'.tr(),
                        onTap: () => _open(const MonthSummaryScreen()),
                      ),
                    ],
                  ),
                ),
              ],
              _Head('settings.language.title'.tr()),
              _Box(
                padding: const EdgeInsets.all(12),
                child: ValueListenableBuilder(
                  valueListenable: appLanguage,
                  builder: (_, lang, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PillTabs(
                        labels: [for (final l in AppLanguage.values) l.nativeLabel],
                        index: lang.index,
                        onChanged: (i) => setLanguage(context, AppLanguage.values[i]),
                      ),
                      const SizedBox(height: 8),
                      Text(languageHint, style: TextStyle(fontSize: 13, color: AppColors.muted)),
                    ],
                  ),
                ),
              ),
              if (s.config?.feature('dark_mode') ?? true) ...[
                _Head('settings.appearance'.tr()),
                _Box(
                  padding: const EdgeInsets.all(12),
                  child: ValueListenableBuilder(
                    valueListenable: themeChoice,
                    builder: (_, choice, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PillTabs(
                          labels: [for (final c in ThemeChoice.values) c.label],
                          index: choice.index,
                          onChanged: (i) => setThemeChoice(ThemeChoice.values[i]),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          switch (choice) {
                            ThemeChoice.system => 'settings.themeHint.system'.tr(),
                            ThemeChoice.light => 'settings.themeHint.light'.tr(),
                            ThemeChoice.dark => 'settings.themeHint.dark'.tr(),
                          },
                          style: TextStyle(fontSize: 13, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const _Head('Account'),
              _Box(
                child: Column(
                  children: [
                    _Link(
                      icon: Icons.notifications_none_rounded,
                      label: 'Notification',
                      onTap: () => _open(const NotificationPrefsScreen()),
                    ),
                    Divider(height: 1, color: _lineSoft),
                    ListenableBuilder(
                      listenable: AppLock.instance,
                      builder: (_, _) => _Link(
                        icon: Icons.phonelink_lock_rounded,
                        label: 'lock.settingsTitle'.tr(),
                        value: AppLock.instance.enabled
                            ? 'lock.statusOn'.tr(namedArgs: {
                                'when': AppLock.instance.timeout == 0
                                    ? 'lock.timeout.now'.tr()
                                    : 'lock.timeout.min'.tr(namedArgs: {'n': bnDigits(AppLock.instance.timeout ~/ 60)}),
                              })
                            : 'lock.statusOff'.tr(),
                        onTap: () => _open(const AppLockSettingsScreen()),
                      ),
                    ),
                    Divider(height: 1, color: _lineSoft),
                    _Link(
                      icon: Icons.lock_outline_rounded,
                      label: 'auth.reset.button'.tr(),
                      onTap: () => _open(const ChangePasswordScreen()),
                    ),
                    Divider(height: 1, color: _lineSoft),
                    _Link(
                      icon: Icons.power_settings_new_rounded,
                      label: 'Logout',
                      color: AppColors.muted,
                      chevron: false,
                      onTap: () async {
                        final ok = await showConfirmDialog(
                          context,
                          title: 'settings.logout.title'.tr(),
                          message: 'settings.logout.message'.tr(),
                          confirmLabel: 'Logout',
                        );
                        if (ok) await s.signOut();
                      },
                    ),
                    Divider(height: 1, color: _lineSoft),
                    _Link(
                      icon: Icons.logout_rounded,
                      label: 'home.more.leave'.tr(),
                      color: AppColors.due,
                      chevron: false,
                      onTap: () => confirmLeaveMess(context, s),
                    ),
                    Divider(height: 1, color: _lineSoft),
                    _Link(
                      icon: Icons.delete_outline_rounded,
                      label: 'settings.deleteAccount'.tr(),
                      color: AppColors.danger,
                      onTap: () =>
                          _open(DeleteAccountScreen(soleManager: m.isManager && d.managers <= 1 && d.members > 1)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Center(
                child: Text(
                  'settings.version'.tr(namedArgs: {'version': bnDigits(s.appVersion)}),
                  style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.child, this.padding});
  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.line),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class _Head extends StatelessWidget {
  const _Head(this.title, {this.note});
  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Row(
      children: [
        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        if (note != null) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(20)),
            child: Text(
              note!,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.primary),
            ),
          ),
        ],
      ],
    ),
  );
}

class _Link extends StatelessWidget {
  const _Link({
    required this.icon,
    required this.label,
    required this.onTap,
    this.value,
    this.color,
    this.chevron = true,
  });
  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback onTap;
  final Color? color; // default: primary
  final bool chevron;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: color ?? AppColors.primary),
    title: Text(
      label,
      style: TextStyle(
        fontWeight: FontWeight.w600,
        color: color == null || color == AppColors.muted ? AppColors.ink : color,
      ),
    ),
    // under the label, so a long value never squeezes it
    subtitle: value == null ? null : Text(value!, style: TextStyle(fontSize: 13, color: AppColors.muted)),
    trailing: chevron ? const Icon(Icons.chevron_right_rounded) : null,
    onTap: onTap,
  );
}
