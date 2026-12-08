# Edge Functions

## send-push

Turns new `public.notifications` rows and new chat messages into FCM pushes.

Flow: insert → trigger (`notifications_push`, `chat_messages_push`) → `public._push()` →
pg_net POST (after commit) → `send-push` → FCM HTTP v1 → phone.

What it does:

- skips categories the user muted in `notification_prefs` (support and admin messages are always sent)
- chat: everyone in the mess except the sender and anyone mentioned (they get a mention push instead);
  `@সবাই` messages are sent only as mention pushes
- Android groups a mess's chat pushes under one tag; channels are `chat` and `general`
  (created in `MainActivity.kt`)
- deletes tokens FCM reports as unregistered, and stamps `notifications.pushed_at`

### One-time setup

1. **Firebase project**: console.firebase.google.com → Add project.
   - Add an Android app with package `com.messmanager.mess_manager`.
   - Copy these values from the app's config into `apps/mobile/env/dev.json`. That file is gitignored.
     ```
     FIREBASE_API_KEY, FIREBASE_PROJECT_ID, FIREBASE_SENDER_ID, FIREBASE_ANDROID_APP_ID
     ```
   - iOS, later:
     - add an iOS app and set `FIREBASE_IOS_APP_ID`
     - upload an APNs key in Firebase → Cloud Messaging
     - in Xcode, add the Push Notifications capability
2. **Service account**: Firebase → Project settings → Service accounts → Generate new private key.
   - Keep the JSON out of the repo. `*firebase-adminsdk*.json` is gitignored.
3. **Deploy**, from the repo root, with the Supabase CLI and an access token:
   ```sh
   # SUPABASE_ACCESS_TOKEN in .env (scopes: Project settings read, Edge Functions + secrets read/write)
   npx supabase functions deploy send-push --remote="$SUPABASE_PROJECT_REF" --no-verify-jwt --use-api
   # base64 keeps the key's \n escapes intact; pass through an env file so nothing lands in shell history
   printf 'PUSH_SECRET=%s\nFIREBASE_SERVICE_ACCOUNT_B64=%s\n' "<long random string>" \
     "$(base64 < path/to/service-account.json | tr -d '\n')" > /tmp/push.env
   npx supabase secrets set --remote="$SUPABASE_PROJECT_REF" --env-file /tmp/push.env && rm /tmp/push.env
   ```
4. **Point the database at it**: run once in SQL, using the same secret.
   ```sql
   select vault.create_secret('https://<project-ref>.supabase.co/functions/v1/send-push', 'push_url');
   select vault.create_secret('<same long random string>', 'push_secret');
   ```
   Until both Vault secrets exist, nothing is sent and nothing fails.

### Check

```sql
select id, status_code, left(content::text, 200) from net._http_response order by created desc limit 5;
select type, title, pushed_at from public.notifications order by created_at desc limit 5;
```

## Bangla / English রিলিজের ক্রম

১. migration `20261208000100` (আগেই apply করা আছে)।
২. `npx supabase functions deploy send-push --remote="$SUPABASE_PROJECT_REF" --no-verify-jwt --use-api`
৩. তারপর অ্যাপ রিলিজ করুন।

## Planned

- `send-broadcast`: sends admin broadcasts to the chosen users.
