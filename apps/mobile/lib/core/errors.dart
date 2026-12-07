import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Turns any error into a short Bangla message for the user.
String friendlyError(Object error) {
  if (error is AuthException) return _auth(error);
  if (error is PostgrestException) return _db(error);
  if (error is SocketException || error is TimeoutException) {
    return 'Internet নেই বা খুব ধীর। সংযোগ দেখে আবার চেষ্টা করুন।';
  }
  final s = error.toString();
  if (s.contains('SocketException') || s.contains('Failed host lookup') || s.contains('ClientException')) {
    return 'Internet নেই বা খুব ধীর। সংযোগ দেখে আবার চেষ্টা করুন।';
  }
  return 'কিছু একটা ভুল হয়েছে। আবার চেষ্টা করুন।';
}

String _auth(AuthException e) {
  final code = e.code ?? '';
  final msg = e.message.toLowerCase();
  switch (code) {
    case 'invalid_credentials':
      return 'Email বা password ভুল।';
    case 'email_not_confirmed':
      return 'Email এখনো যাচাই হয়নি।';
    case 'otp_expired':
      return 'কোডটা ভুল বা মেয়াদ শেষ। নতুন কোড নিন।';
    case 'over_email_send_rate_limit':
    case 'over_request_rate_limit':
      return 'অনেকবার চেষ্টা হয়েছে। একটু পরে আবার চেষ্টা করুন।';
    case 'weak_password':
      return 'Password খুব সহজ। অক্ষর আর সংখ্যা মিলিয়ে অন্তত ৮টা দিন।';
    case 'user_already_exists':
    case 'email_exists':
      return 'এই email দিয়ে আগেই account আছে। Login করুন।';
    case 'same_password':
      return 'নতুন password আগেরটার থেকে আলাদা হতে হবে।';
    case 'email_address_invalid':
      return 'Email ঠিকানাটা ঠিক নেই।';
    case 'user_banned':
      return 'এই account বন্ধ করা আছে। Support-এ যোগাযোগ করুন।';
  }
  if (msg.contains('invalid login')) return 'Email বা password ভুল।';
  if (msg.contains('expired') || msg.contains('invalid') && msg.contains('token')) {
    return 'কোডটা ভুল বা মেয়াদ শেষ। নতুন কোড নিন।';
  }
  if (msg.contains('rate limit') || e.statusCode == '429') {
    return 'অনেকবার চেষ্টা হয়েছে। একটু পরে আবার চেষ্টা করুন।';
  }
  return 'Login-এ সমস্যা হয়েছে। আবার চেষ্টা করুন।';
}

/// Our SQL functions raise errors with a HINT code (see supabase/README.md).
const _hints = {
  'NOT_AUTHENTICATED': 'আবার login করুন।',
  'NOT_MANAGER': 'এটা শুধু manager করতে পারে।',
  'NOT_MEMBER': 'আপনি এই mess-এর সদস্য নন।',
  'ALREADY_IN_MESS': 'আপনি আগেই একটা mess-এ আছেন।',
  'INVALID_CODE': 'Invite code ভুল। আবার দেখে লিখুন।',
  'MESS_INACTIVE': 'এই mess এখন বন্ধ আছে।',
  'SOLE_MANAGER': 'আপনি একমাত্র manager। আগে অন্য কাউকে manager বানান।',
  'LAST_MANAGER': 'Mess-এ অন্তত একজন manager থাকতে হবে।',
  'SHARES_MISMATCH': 'সবার ভাগ যোগ করলে মোট টাকার সমান হতে হবে।',
  'SHARES_REQUIRED': 'প্রত্যেকের ভাগ লিখুন।',
  'NO_MEMBERS': 'Mess-এ কোনো সদস্য নেই।',
  'BAD_WEEK': 'সপ্তাহ বা দিনটা ঠিক নেই, আবার চেষ্টা করুন।',
  'MENU_ITEMS': 'এক বেলায় সর্বোচ্চ ১২টা item রাখা যায়।',
  'POLL_OPTIONS': 'অন্তত ২টা আর বেশি হলে ১০টা আলাদা option দিন।',
  'POLL_CLOSES': 'শেষ হওয়ার সময় এখনের পরে আর ৩১ দিনের মধ্যে হতে হবে।',
  'POLL_CLOSED': 'Poll শেষ হয়ে গেছে।',
  'USE_LEAVE': 'নিজেকে সরাতে "Mess ছেড়ে দিন" ব্যবহার করুন।',
  'MONTH_CLOSED': 'এই মাস শেষ করা হয়েছে। কিছু বদলাতে হলে manager আগে মাসটা আবার খুলবে।',
  'NOT_FOUND': 'খুঁজে পাওয়া যায়নি।',
  'NOT_ALLOWED': 'আপনার এই অনুমতি নেই।',
  'NOT_PENDING': 'এই অনুরোধের উত্তর আগেই দেওয়া হয়েছে।',
  'EMPTY_ROTATION': 'পালার তালিকায় অন্তত একজন রাখুন।',
  'DUTY_FUTURE': 'Duty-র দিন আসার আগে "হয়ে গেছে" দেওয়া যাবে না।',
  'BAD_RANGE': 'শেষের তারিখ শুরুর পরে আর ৬০ দিনের মধ্যে হতে হবে।',
  'DUTY_PAST': 'এই duty-র দিন চলে গেছে বা হয়ে গেছে, এখন আর বদলানো যাবে না।',
  'SWAP_PENDING': 'এই duty-র জন্য আগেই একটা বদলের অনুরোধ পাঠানো আছে।',
  'SWAP_STALE': 'এর মধ্যে duty-টা বদলে গেছে, তাই এই অনুরোধ আর কাজ করবে না।',
};

String _db(PostgrestException e) {
  final hint = e.hint;
  if (hint != null && _hints.containsKey(hint)) return _hints[hint]!;
  if (e.code == '42501') return 'আপনার এই অনুমতি নেই।';
  return 'কিছু একটা ভুল হয়েছে। আবার চেষ্টা করুন।';
}
