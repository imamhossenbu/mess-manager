import 'package:easy_localization/easy_localization.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A person in the mess, current or former.
class MessMember {
  const MessMember({
    required this.userId,
    required String name,
    required this.isManager,
    required this.joinedAt,
    this.leftAt,
    this.room,
    this.phone,
  }) : _name = name; // ignore: prefer_initializing_formals

  final String userId;
  final String _name;
  final bool isManager;
  final DateTime joinedAt;
  final DateTime? leftAt;
  final String? room;
  final String? phone;

  /// The name people see; a missing name shows the current language's "no name".
  String get name => _name.isEmpty ? 'chat.noName'.tr() : _name;

  bool get active => leftAt == null;

  factory MessMember.fromRow(Map r) {
    final p = (r['profiles'] as Map?) ?? const {};
    final name = (p['full_name'] as String?)?.trim() ?? '';
    final room = (r['room'] as String?)?.trim() ?? '';
    final phone = (p['phone'] as String?)?.trim() ?? '';
    return MessMember(
      userId: r['user_id'] as String,
      name: name,
      isManager: r['role'] == 'manager',
      joinedAt: DateTime.parse(r['joined_at'] as String).toLocal(),
      leftAt: r['left_at'] == null ? null : DateTime.parse(r['left_at'] as String).toLocal(),
      room: room.isEmpty ? null : room,
      phone: phone.isEmpty ? null : phone,
    );
  }
}

/// Current members first (managers on top, then by joining), former members after.
Future<List<MessMember>> loadMembers(SupabaseClient db, String mess) async {
  final rows =
      await db
              .from('mess_members')
              .select('user_id, role, room, joined_at, left_at, profiles(full_name, phone)')
              .eq('mess_id', mess)
              .order('joined_at', ascending: true)
          as List;
  final all = rows.cast<Map>().map(MessMember.fromRow).toList();
  final former = all.where((m) => !m.active).toList()..sort((a, b) => b.leftAt!.compareTo(a.leftAt!));
  return [...all.where((m) => m.active && m.isManager), ...all.where((m) => m.active && !m.isManager), ...former];
}

Future<void> setManager(SupabaseClient db, String mess, String user, bool manager) =>
    db.rpc('set_member_role', params: {'p_mess': mess, 'p_user': user, 'p_role': manager ? 'manager' : 'member'});

Future<void> removeMember(SupabaseClient db, String mess, String user) =>
    db.rpc('remove_member', params: {'p_mess': mess, 'p_user': user});

Future<void> setRoom(SupabaseClient db, String mess, String user, String? room) => db
    .from('mess_members')
    .update({'room': (room ?? '').trim().isEmpty ? null : room!.trim()})
    .eq('mess_id', mess)
    .eq('user_id', user)
    .isFilter('left_at', null);

Future<String> newInviteCode(SupabaseClient db, String mess) async =>
    await db.rpc('regenerate_invite_code', params: {'p_mess': mess}) as String;
