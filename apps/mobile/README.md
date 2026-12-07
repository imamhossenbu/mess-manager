# Mobile app (Flutter)

Android + iOS app for mess members and managers. Uses the Supabase project in `/supabase`.

## Run
```bash
cp env/example.json env/dev.json     # fill SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY (publishable only, never the secret key)
flutter pub get
flutter run --dart-define-from-file=env/dev.json
flutter test
```

## Structure
```
lib/
  main.dart                 Supabase init, ProviderScope, MaterialApp.router (Bangla locale)
  router.dart               routes + redirectFor(): gate → auth → mess setup → home
  core/                     env, theme (design palette, Hind Siliguri bundled), bn (Bangla digits/money), errors (Bangla messages, DB hint codes)
  features/session/         SessionController: app_config (maintenance / force update), auth state, current mess
  features/gate/            splash, force update, maintenance
  features/auth/            login, signup, verify OTP, forgot + reset password
  features/mess/            create / join mess, home (this month + my balances)
  widgets/                  shared widgets, OtpInput (6 boxes, clipboard detection)
```

## Done
- Login, signup with 6-digit email OTP, resend with 60 s cooldown, forgot/reset password with code
- OTP: detects a copied code when you return from the mail app (Android reads it; iOS offers a Paste button to avoid the system prompt)
- Force update / maintenance from `app_config`, soft update banner
- Create mess (becomes manager) or join with invite code; leave mess
- Home: meal rate, totals, my meal & shared balances (`month_totals`, `member_balances`), invite code for managers

## Next
Meals, bazar, deposits, shared expenses, month summary, members, notices, chat, duty, polls, push (FCM).
