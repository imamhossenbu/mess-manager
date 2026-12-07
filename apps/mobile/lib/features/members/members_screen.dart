import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart' show initialOf, messMembersProvider;
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'members_data.dart';

const _rowLine = Color(0xFFEEF1EE);

/// "রুম ২ · আপনি" / "রুম নেই" / "৩ নভেম্বর ছেড়েছে"
String memberSub(MessMember m, {required bool me}) {
  final parts = [m.room == null ? 'রুম নেই' : 'রুম ${bnDigits(m.room!)}'];
  if (me) parts.add('আপনি');
  if (!m.active) parts.add('${bnDayMonth(m.leftAt!)} ছেড়েছে');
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
        await _run(() => setManager(db, mess, m.userId, true), '${m.name} এখন manager');
      case _Action.removeManager:
        final ok = await showConfirmDialog(
          context,
          title: me ? 'নিজে manager থেকে সরবেন?' : '${m.name}-কে manager থেকে সরাবেন?',
          message: me
              ? 'এরপর আপনি আর মিল, বাজার বা হিসাব বদলাতে পারবেন না। অন্য manager আবার আপনাকে manager বানাতে পারবে।'
              : 'সে আর মিল, বাজার বা হিসাব বদলাতে পারবে না, শুধু দেখতে পারবে।',
          confirmLabel: 'সরান',
        );
        if (ok && mounted) {
          await _run(
            () => setManager(db, mess, m.userId, false),
            me ? 'আপনি এখন member' : '${m.name} এখন member',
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
          await _run(() => setRoom(db, mess, m.userId, room), 'রুম বদলানো হয়েছে', touchesMe: me);
        }
      case _Action.remove:
        final ok = await showConfirmDialog(
          context,
          title: '${m.name}-কে mess থেকে সরাবেন?',
          message:
              'সে আর এই mess-এর কিছু দেখতে বা যোগ করতে পারবে না। তার এ পর্যন্ত মিল, জমা আর হিসাব থেকে যাবে। '
              'পরে invite code দিয়ে আবার যোগ দিতে পারবে।',
          confirmLabel: 'সরান',
          danger: true,
        );
        if (ok && mounted) await _run(() => removeMember(db, mess, m.userId), '${m.name}-কে সরানো হয়েছে');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final me = s.user!.id;
    final list = _list;
    final active = list?.where((m) => m.active).length;

    return Scaffold(
      appBar: AppBar(title: Text(active == null ? 'Member' : 'Member (${bnDigits(active)} জন)')),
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
                        title: 'নতুন invite code বানাবেন?',
                        message: 'পুরনো code আর কাজ করবে না। যারা আগে থেকে mess-এ আছে তাদের কোনো সমস্যা হবে না।',
                        confirmLabel: 'নতুন code',
                      );
                      if (ok && mounted) {
                        await _run(
                          () => newInviteCode(s.client, s.membership!.messId),
                          'নতুন invite code তৈরি হয়েছে',
                          touchesMe: true,
                        );
                      }
                    },
            ),
            const SizedBox(height: 14),
            if (_error != null) ...[
              MessageBox(_error!),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('আবার চেষ্টা করুন')),
            ] else if (list == null)
              const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Material(
                color: Colors.white,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: AppColors.line),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < list.length; i++) ...[
                      if (i > 0) const Divider(height: 1, color: _rowLine),
                      _MemberRow(member: list[i], me: list[i].userId == me, onTap: () => _open(list[i])),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 14),
            const Text(
              'একসাথে একাধিক manager থাকতে পারে। শেষ manager-কে সরানো যাবে না। '
              'কাউকে mess থেকে সরালে বা কেউ ছেড়ে গেলে তার পুরনো হিসাব থেকে যায়।',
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
      decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(18)),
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
                  child: const Text('নতুন code', style: TextStyle(fontSize: 13)),
                ),
            ],
          ),
          Text(
            code,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 4, color: Colors.white),
          ),
          const SizedBox(height: 4),
          const Text(
            'এই code দিয়ে নতুন কেউ app থেকে mess-এ যোগ দেবে',
            style: TextStyle(fontSize: 13, color: Color(0xE6FFFFFF)),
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
                  if (context.mounted) showSnack(context, 'Invite code copy হয়েছে');
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Copy'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: pill.copyWith(
                  backgroundColor: const WidgetStatePropertyAll(Colors.white),
                  foregroundColor: const WidgetStatePropertyAll(AppColors.primary),
                ),
                onPressed: () => SharePlus.instance.share(
                  ShareParams(
                    text:
                        '"$messName" mess-এ যোগ দিন। মেস ম্যানেজার app-এ login করে "Code দিয়ে যোগ দিন"-এ এই code দিন: $code',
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
                    style: const TextStyle(fontSize: 12, color: AppColors.muted),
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
      if (m.phone != null) (_Action.call, 'কল করুন · ${bnDigits(m.phone!)}', Icons.call_outlined, AppColors.ink),
      if (m.active && iAmManager && !m.isManager)
        (_Action.makeManager, 'Manager বানান', Icons.verified_user_outlined, AppColors.primary),
      if (m.active && iAmManager && m.isManager)
        (_Action.removeManager, 'Manager থেকে সরান', Icons.remove_moderator_outlined, AppColors.ink),
      if (m.active && (iAmManager || me)) (_Action.room, 'রুম নম্বর বদলান', Icons.meeting_room_outlined, AppColors.ink),
      if (m.active && iAmManager && !me)
        (_Action.remove, 'Mess থেকে সরান', Icons.person_remove_outlined, AppColors.due),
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
                    style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.primary),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      Text(
                        '${memberSub(m, me: me)} · ${bnDayMonth(m.joinedAt)} ${bnDigits(m.joinedAt.year)} থেকে',
                        style: const TextStyle(fontSize: 13, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Divider(height: 1, color: _rowLine),
            if (actions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  m.active
                      ? 'শুধু manager member-দের তথ্য বদলাতে পারে।'
                      : 'এই member mess ছেড়ে গেছে। পুরনো হিসাব থেকে গেছে।',
                  style: const TextStyle(fontSize: 14, color: AppColors.muted),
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
                widget.me ? 'আপনার রুম' : '${widget.member.name}-এর রুম',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _room,
                autofocus: true,
                maxLength: 30,
                textInputAction: TextInputAction.done,
                onSubmitted: (v) => Navigator.of(context).pop(v),
                decoration: const InputDecoration(hintText: 'যেমন: ২ বা ছাদের রুম', counterText: ''),
              ),
              const SizedBox(height: 14),
              FilledButton(onPressed: () => Navigator.of(context).pop(_room.text), child: const Text('সেভ করুন')),
            ],
          ),
        ),
      ),
    );
  }
}
