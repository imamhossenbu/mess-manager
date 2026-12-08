import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart' show initialOf, messMembersProvider;
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'members_data.dart';

Color get _rowLine => AppColors.lineSoft;

/// "রুম ২ · আপনি" / "রুম নেই" / "৩ নভেম্বর ছেড়েছে"
String memberSub(MessMember m, {required bool me}) {
  final parts = [m.room == null ? 'members.noRoom'.tr() : 'members.room'.tr(namedArgs: {'room': bnDigits(m.room!)})];
  if (me) parts.add('members.you'.tr());
  if (!m.active) parts.add('members.left'.tr(namedArgs: {'date': bnDayMonth(m.leftAt!)}));
  return parts.join(' · ');
}

/// Everyone in the mess with the invite code on top. Managers change roles, rooms and
/// remove people; everyone can see the list, call someone and fix their own room.
class MembersScreen extends ConsumerStatefulWidget {
  const MembersScreen({super.key});

  @override
  ConsumerState<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends ConsumerState<MembersScreen> {
  List<MessMember>? _list;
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
      final list = await loadMembers(s.client, s.membership!.messId);
      if (mounted) setState(() => _list = list);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  /// Runs a change, then refreshes this list and everything that shows members.
  Future<void> _run(Future<void> Function() change, String done, {bool touchesMe = false}) async {
    final s = ref.read(sessionProvider);
    try {
      await change();
      if (touchesMe) await s.refreshMembership();
      ref.invalidate(messMembersProvider);
      ref.invalidate(homeDataProvider);
      if (mounted) showSnack(context, done);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  Future<void> _open(MessMember m) async {
    final s = ref.read(sessionProvider);
    final mess = s.membership!.messId;
    final me = m.userId == s.user!.id;
    final action = await showModalBottomSheet<_Action>(
      context: context,
      showDragHandle: true,
      builder: (_) => _MemberSheet(member: m, me: me, iAmManager: s.membership!.isManager),
    );
    if (action == null || !mounted) return;
    final db = s.client;
    switch (action) {
      case _Action.call:
        await launchUrl(Uri(scheme: 'tel', path: m.phone));
      case _Action.makeManager:
        await _run(() => setManager(db, mess, m.userId, true), 'members.nowManager'.tr(namedArgs: {'name': m.name}));
      case _Action.removeManager:
        final ok = await showConfirmDialog(
          context,
          title: me ? 'members.stepDownTitle'.tr() : 'members.removeManagerTitle'.tr(namedArgs: {'name': m.name}),
          message: me ? 'members.stepDownMessage'.tr() : 'members.removeManagerMessage'.tr(),
          confirmLabel: 'members.removeConfirm'.tr(),
        );
        if (ok && mounted) {
          await _run(
            () => setManager(db, mess, m.userId, false),
            me ? 'members.nowMemberSelf'.tr() : 'members.nowMember'.tr(namedArgs: {'name': m.name}),
            touchesMe: me,
          );
        }
      case _Action.room:
        final room = await showModalBottomSheet<String>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => _RoomSheet(member: m, me: me),
        );
        if (room != null && mounted) {
          await _run(() => setRoom(db, mess, m.userId, room), 'members.roomChanged'.tr(), touchesMe: me);
        }
      case _Action.remove:
        final ok = await showConfirmDialog(
          context,
          title: 'members.kickTitle'.tr(namedArgs: {'name': m.name}),
          message: 'members.kickMessage'.tr(),
          confirmLabel: 'members.removeConfirm'.tr(),
          danger: true,
        );
        if (ok && mounted) await _run(() => removeMember(db, mess, m.userId), 'members.kicked'.tr(namedArgs: {'name': m.name}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final me = s.user!.id;
    final list = _list;
    final active = list?.where((m) => m.active).length;

    return Scaffold(
      appBar: AppBar(title: Text(active == null ? 'Member' : 'members.titleCount'.tr(namedArgs: {'n': bnDigits(active)}))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          children: [
            _InviteCard(
              messName: s.membership!.messName,
              code: s.membership!.inviteCode,
              onNewCode: !s.membership!.isManager
                  ? null
                  : () async {
                      final ok = await showConfirmDialog(
                        context,
                        title: 'members.newCodeTitle'.tr(),
                        message: 'members.newCodeMessage'.tr(),
                        confirmLabel: 'members.newCodeConfirm'.tr(),
                      );
                      if (ok && mounted) {
                        await _run(
                          () => newInviteCode(s.client, s.membership!.messId),
                          'members.newCodeDone'.tr(),
                          touchesMe: true,
                        );
                      }
                    },
            ),
            const SizedBox(height: 14),
            if (_error != null) ...[
              MessageBox(_error!),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: Text('gate.retry'.tr())),
            ] else if (list == null)
              const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Material(
                color: AppColors.surface,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: AppColors.line),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < list.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: _rowLine),
                      _MemberRow(member: list[i], me: list[i].userId == me, onTap: () => _open(list[i])),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 14),
            Text(
              'members.info'.tr(),
              style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _InviteCard extends StatelessWidget {
  const _InviteCard({required this.messName, required this.code, this.onNewCode});
  final String messName, code;
  final VoidCallback? onNewCode;

  @override
  Widget build(BuildContext context) {
    final pill = FilledButton.styleFrom(
      minimumSize: const Size(0, 38),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(color: AppColors.hero, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Invite code', style: TextStyle(fontSize: 13, color: Color(0xE6FFFFFF))),
              ),
              if (onNewCode != null)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 32)),
                  onPressed: onNewCode,
                  child: Text('members.newCodeConfirm'.tr(), style: const TextStyle(fontSize: 13)),
                ),
            ],
          ),
          Text(
            code,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 4, color: Colors.white),
          ),
          const SizedBox(height: 4),
          Text(
            'members.codeHint'.tr(),
            style: const TextStyle(fontSize: 13, color: Color(0xE6FFFFFF)),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.icon(
                style: pill.copyWith(
                  backgroundColor: const WidgetStatePropertyAll(Color(0x2EFFFFFF)),
                  foregroundColor: const WidgetStatePropertyAll(Colors.white),
                ),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  if (context.mounted) showSnack(context, 'home.invite.copied'.tr());
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Copy'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: pill.copyWith(
                  backgroundColor: const WidgetStatePropertyAll(Colors.white),
                  foregroundColor: WidgetStatePropertyAll(AppColors.hero), // white pill: deep green reads in both themes
                ),
                onPressed: () => SharePlus.instance.share(
                  ShareParams(
                    text: 'members.share'.tr(namedArgs: {'mess': messName, 'code': code}),
                  ),
                ),
                icon: const Icon(Icons.share_outlined, size: 18),
                label: const Text('Share'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member, required this.me, required this.onTap});
  final MessMember member;
  final bool me;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final m = member;
    final (badge, badgeBg, badgeFg) = !m.active
        ? ('Inactive', AppColors.ground, AppColors.muted)
        : m.isManager
        ? ('Manager', AppColors.primary, Colors.white)
        : ('Member', AppColors.sharedSoft, AppColors.shared);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: m.active ? AppColors.primarySoft : AppColors.ground,
              child: Text(
                initialOf(m.name),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: m.active ? AppColors.primary : AppColors.muted,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: m.active ? AppColors.ink : AppColors.muted,
                    ),
                  ),
                  Text(
                    memberSub(m, me: me),
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(10)),
              child: Text(
                badge,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: badgeFg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _Action { call, makeManager, removeManager, room, remove }

/// What can be done to one member, depending on who is looking.
class _MemberSheet extends StatelessWidget {
  const _MemberSheet({required this.member, required this.me, required this.iAmManager});
  final MessMember member;
  final bool me, iAmManager;

  @override
  Widget build(BuildContext context) {
    final m = member;
    final actions = <(_Action, String, IconData, Color)>[
      if (m.phone != null) (_Action.call, 'members.action.call'.tr(namedArgs: {'phone': bnDigits(m.phone!)}), Icons.call_outlined, AppColors.ink),
      if (m.active && iAmManager && !m.isManager)
        (_Action.makeManager, 'members.action.makeManager'.tr(), Icons.verified_user_outlined, AppColors.primary),
      if (m.active && iAmManager && m.isManager)
        (_Action.removeManager, 'members.action.removeManager'.tr(), Icons.remove_moderator_outlined, AppColors.ink),
      if (m.active && (iAmManager || me)) (_Action.room, 'members.action.room'.tr(), Icons.meeting_room_outlined, AppColors.ink),
      if (m.active && iAmManager && !me)
        (_Action.remove, 'members.action.remove'.tr(), Icons.person_remove_outlined, AppColors.due),
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: AppColors.primarySoft,
                  child: Text(
                    initialOf(m.name),
                    style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.primary),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      Text(
                        'members.since'.tr(namedArgs: {
                          'sub': memberSub(m, me: me),
                          'date': '${bnDayMonth(m.joinedAt)} ${bnDigits(m.joinedAt.year)}',
                        }),
                        style: TextStyle(fontSize: 13, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Divider(height: 1, color: _rowLine),
            if (actions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  m.active
                      ? 'members.onlyManager'.tr()
                      : 'members.hasLeft'.tr(),
                  style: TextStyle(fontSize: 14, color: AppColors.muted),
                ),
              ),
            for (final (a, label, icon, color) in actions)
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.of(context).pop(a),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      Icon(icon, size: 22, color: color),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 16,
                            color: color,
                            fontWeight: a == _Action.makeManager ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RoomSheet extends StatefulWidget {
  const _RoomSheet({required this.member, required this.me});
  final MessMember member;
  final bool me;

  @override
  State<_RoomSheet> createState() => _RoomSheetState();
}

class _RoomSheetState extends State<_RoomSheet> {
  late final _room = TextEditingController(text: widget.member.room == null ? '' : bnDigits(widget.member.room!));

  @override
  void dispose() {
    _room.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.me ? 'members.myRoom'.tr() : 'members.roomOf'.tr(namedArgs: {'name': widget.member.name}),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _room,
                autofocus: true,
                maxLength: 30,
                textInputAction: TextInputAction.done,
                onSubmitted: (v) => Navigator.of(context).pop(v),
                decoration: InputDecoration(hintText: 'members.roomHint'.tr(), counterText: ''),
              ),
              const SizedBox(height: 14),
              FilledButton(onPressed: () => Navigator.of(context).pop(_room.text), child: Text('chat.composer.save'.tr())),
            ],
          ),
        ),
      ),
    );
  }
}
