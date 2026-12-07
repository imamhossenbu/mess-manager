import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../session/session_controller.dart';

/// Everything the Settings screen shows, loaded in one go.
class SettingsData {
  SettingsData({
    required this.name,
    required this.phone,
    required this.room,
    required this.email,
    required this.customSplit,
    required this.menuEnabled,
    required this.members,
    required this.managers,
  });

  final String name;
  final String? phone;
  final String? room;
  final String email;
  final bool customSplit; // mess default for new shared costs
  final bool menuEnabled;
  final int members;
  final int managers;
}

Future<SettingsData> loadSettings(SupabaseClient db, Membership m) async {
  final uid = db.auth.currentUser!.id;
  final r = await Future.wait<dynamic>([
    db.from('profiles').select('full_name, phone').eq('id', uid).maybeSingle(),
    db.from('messes').select('default_split, menu_enabled').eq('id', m.messId).single(),
    db.from('mess_members').select('user_id, role, room').eq('mess_id', m.messId).isFilter('left_at', null),
  ]);
  final profile = r[0] as Map<String, dynamic>?;
  final mess = r[1] as Map<String, dynamic>;
  final rows = (r[2] as List).cast<Map<String, dynamic>>();
  final mine = rows.where((x) => x['user_id'] == uid).firstOrNull;
  final authName = db.auth.currentUser!.userMetadata?['full_name'] as String?;
  return SettingsData(
    name:
        ((profile?['full_name'] as String?)?.trim().isNotEmpty == true ? profile!['full_name'] as String : authName)
            ?.trim() ??
        '',
    phone: profile?['phone'] as String?,
    room: mine?['room'] as String?,
    email: db.auth.currentUser!.email ?? '',
    customSplit: mess['default_split'] == 'custom',
    menuEnabled: mess['menu_enabled'] as bool? ?? false,
    members: rows.length,
    managers: rows.where((x) => x['role'] == 'manager').length,
  );
}

final settingsProvider = FutureProvider.autoDispose<SettingsData>((ref) {
  final s = ref.watch(sessionProvider);
  return loadSettings(s.client, s.membership!);
});

/// Saves name, phone (profiles) and room (own mess_members row).
Future<void> saveProfile(SupabaseClient db, String messId, {required String name, String? phone, String? room}) async {
  final uid = db.auth.currentUser!.id;
  await db.from('profiles').update({'full_name': name, 'phone': phone}).eq('id', uid);
  await db
      .from('mess_members')
      .update({'room': room})
      .eq('mess_id', messId)
      .eq('user_id', uid)
      .isFilter('left_at', null);
}

Future<void> setDefaultSplit(SupabaseClient db, String messId, bool custom) =>
    db.from('messes').update({'default_split': custom ? 'custom' : 'equal'}).eq('id', messId);

/// Bangladeshi mobile number: 01XXXXXXXXX (Bangla digits allowed, +88 optional).
String? normalizePhone(String input) {
  const bn = '০১২৩৪৫৬৭৮৯';
  var s = input.split('').map((c) => bn.contains(c) ? '${bn.indexOf(c)}' : c).join();
  s = s.replaceAll(RegExp(r'[\s\-]'), '');
  if (s.startsWith('+88')) s = s.substring(3);
  if (s.startsWith('88') && s.length == 13) s = s.substring(2);
  return RegExp(r'^01[3-9]\d{8}$').hasMatch(s) ? s : null;
}
