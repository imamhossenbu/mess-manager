import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Turns any error into a short message in the chosen language for the user.
String friendlyError(Object error) {
  if (error is AuthException) return _auth(error);
  if (error is PostgrestException) return _db(error);
  if (error is SocketException || error is TimeoutException) {
    return 'errors.network'.tr();
  }
  final s = error.toString();
  if (s.contains('SocketException') || s.contains('Failed host lookup') || s.contains('ClientException')) {
    return 'errors.network'.tr();
  }
  return 'errors.generic'.tr();
}

String _auth(AuthException e) {
  final code = e.code ?? '';
  final msg = e.message.toLowerCase();
  switch (code) {
    case 'invalid_credentials':
      return 'errors.auth.invalidCredentials'.tr();
    case 'email_not_confirmed':
      return 'errors.auth.emailNotConfirmed'.tr();
    case 'otp_expired':
      return 'errors.auth.codeInvalid'.tr();
    case 'over_email_send_rate_limit':
    case 'over_request_rate_limit':
      return 'errors.auth.rateLimit'.tr();
    case 'weak_password':
      return 'errors.auth.weakPassword'.tr();
    case 'user_already_exists':
    case 'email_exists':
      return 'errors.auth.accountExists'.tr();
    case 'same_password':
      return 'errors.auth.samePassword'.tr();
    case 'email_address_invalid':
      return 'errors.auth.emailInvalid'.tr();
    case 'user_banned':
      return 'errors.auth.banned'.tr();
  }
  if (msg.contains('invalid login')) return 'errors.auth.invalidCredentials'.tr();
  if (msg.contains('expired') || msg.contains('invalid') && msg.contains('token')) {
    return 'errors.auth.codeInvalid'.tr();
  }
  if (msg.contains('rate limit') || e.statusCode == '429') {
    return 'errors.auth.rateLimit'.tr();
  }
  return 'errors.auth.generic'.tr();
}

/// Our SQL functions raise errors with a HINT code (see supabase/README.md).
const _hints = {
  'NOT_AUTHENTICATED',
  'NOT_MANAGER',
  'NOT_MEMBER',
  'ALREADY_IN_MESS',
  'INVALID_CODE',
  'MESS_INACTIVE',
  'SOLE_MANAGER',
  'LAST_MANAGER',
  'SHARES_MISMATCH',
  'SHARES_REQUIRED',
  'NO_MEMBERS',
  'BAD_WEEK',
  'MENU_ITEMS',
  'POLL_OPTIONS',
  'POLL_CLOSES',
  'POLL_CLOSED',
  'USE_LEAVE',
  'MONTH_CLOSED',
  'NEXT_MONTH_CLOSED',
  'STOCK_TOO_HIGH',
  'INVALID_AMOUNT',
  'NOT_FOUND',
  'NOT_ALLOWED',
  'NOT_PENDING',
  'EMPTY_ROTATION',
  'DUTY_FUTURE',
  'BAD_RANGE',
  'DUTY_PAST',
  'SWAP_PENDING',
  'SWAP_STALE',
};

String _db(PostgrestException e) {
  final hint = e.hint;
  if (hint != null && _hints.contains(hint)) return 'errors.hint.$hint'.tr();
  if (e.code == '42501') return 'errors.noPermission'.tr();
  return 'errors.generic'.tr();
}
