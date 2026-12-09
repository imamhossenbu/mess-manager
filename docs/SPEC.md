# Mess Manager: Feature Spec

Tech: **Flutter** (mobile app) + **Next.js** (Admin panel, web) + **Supabase** (Auth, Postgres, Realtime, Storage, Edge Functions; দুইটা project একই database ব্যবহার করবে) + **FCM** (push)

---

## 1. Role ও Permission

| Role | কে | কী করতে পারবে |
|---|---|---|
| **Admin** | App-এর মালিক (`profiles.is_admin = true`)। Mobile app-এ না, **আলাদা Next.js web panel** থেকে কাজ করবে | সব mess, সব user দেখা ও control করা: block/unblock, mess বন্ধ করা, যেকোনো data edit/delete |
| **Manager** | যে mess তৈরি করে, সে নিজে থেকেই manager হবে | নিজের mess-এর সবকিছু: member add/remove, অন্যকে manager বানানো বা manager থেকে সরানো, meal/বাজার/খরচ/deposit add-edit-delete, মাস close/reopen, পুরনো মাস edit, settings |
| **Member** | Invite code বা QR দিয়ে join করা লোক | সব হিসাব দেখা, chat, comment/আপত্তি, poll-এ vote, PDF download |

- একসাথে একাধিক manager থাকতে পারবে। শেষ manager-কে সরানো যাবে না।
- সব permission Supabase RLS দিয়ে database-এর ভেতরেই enforce হবে, শুধু app-এ লুকিয়ে রাখা যথেষ্ট না।

## 2. হিসাব: দুইটা আলাদা খাতা

প্রতিটা member-এর প্রতি মাসে **দুইটা আলাদা balance** থাকবে। দুইটার deposit আর carry forward-ও আলাদা।

### ক) Meal-এর খাতা
```
আসল বাজার খরচ   = আগের মাস থেকে আসা মাল + এ মাসের বাজার − পরের মাসে যাওয়া মাল
meal_rate        = আসল বাজার খরচ ÷ মাসের মোট meal (guest meal সহ)
member_meal_cost = member-এর meal × meal_rate
member_balance   = member-এর meal deposit − member_meal_cost   (+ পাবে, − দেবে; শুধু এ মাসের)
মেসে ক্যাশ       = এ মাসের মোট meal deposit − মেস ফান্ড থেকে করা বাজার
```
বাজার বা meal add/edit/delete করার সাথে সাথে meal rate আবার হিসাব হবে, আর Realtime দিয়ে সবার কাছে চলে যাবে।

**বাজারের টাকা কে দিল:** বাজার যোগ করার সময় দুইটা আলাদা জিনিস বাছতে হবে:
- **কে বাজার করল** (পালা আর তালিকার জন্য)
- **কে টাকা দিল:** "মেস ফান্ড" অথবা কোনো member। আগে থেকে "মেস ফান্ড" বাছা থাকবে।
  - মেস ফান্ড: টাকা মেসের ক্যাশ থেকে কমবে।
  - কোনো member: ঠিক ওই টাকা তার নামে meal deposit হবে (বাজার edit করলে deposit-ও বদলাবে, delete করলে মুছে যাবে)। মেসের ক্যাশ বদলাবে না।

### খ) Shared-এর খাতা
ভাড়া, বিদ্যুৎ, গ্যাস, পানি, ইন্টারনেট, বুয়ার বেতন ইত্যাদি। **Meal-এর হিসাবের সাথে মিশবে না।**
```
member_balance = member-এর shared deposit − member-এর shared ভাগ
shared ক্যাশ   = এ মাসের মোট shared deposit − মোট shared খরচ
```
ভাগ করার দুইটা option থাকবে। Mess তৈরির সময় এটা জিজ্ঞেস করা হবে না: default ঠিক করা যাবে **Settings** থেকে, আর প্রতিটা খরচ যোগ করার সময় আলাদা করে বদলানো যাবে:
1. **সমান ভাগ:** খরচ ÷ ওই খরচে যুক্ত member সংখ্যা (default হিসেবে সব active member)
2. **Custom ভাগ:** কাকে কাকে যুক্ত করা হবে বেছে নেওয়া যাবে, আর প্রত্যেকের ভাগ টাকায় দেওয়া যাবে। যোগফল মোট খরচের সমান না হলে সেভ করা যাবে না

### প্রতিটা মাস নিজের মধ্যে শেষ (শুধু বেঁচে যাওয়া মাল পরের মাসে যায়)
- **টাকা পরের মাসে যায় না।** মাস শেষে সবাই পাওনা-দেনা মিটিয়ে নেয়, মেসের ক্যাশ ০ হয়ে যায়। Member-দের পাওনা/দেনাও পরের মাসে যায় না।
- **পরের মাসে যায় শুধু বেঁচে যাওয়া বাজারের মাল** (চাল, তেল, ডাল, মসলা ইত্যাদি), টাকার অঙ্কে, শুধু মোট দাম (জিনিস ধরে তালিকা না; রশিদ বাজার entry-তে থাকে)।
- মাসের Summary-তে manager দুইটা ঘর লিখতে পারবেন:
  - **আগের মাস থেকে আসা মাল:** নিজে থেকেই আগের মাসের "পরের মাসে যাওয়া মাল" বসে থাকবে; manager চাইলে হাতে বদলাতে পারবেন (প্রথম মাসেও এখানেই লিখবেন)
  - **পরের মাসে যাওয়া মাল:** মাস শেষে manager হাতে লিখবেন
- পরের মাসে যাওয়া মাল (এ মাসের আগের মাল + বাজার)-এর বেশি হতে পারবে না।
- মাস close করলে ওই মাসের সব entry আর মালের ঘর lock হয়ে যাবে; বদলাতে হলে আগে reopen করতে হবে (সব কিছু activity log-এ থাকবে)। Close করা মাসের "আগের মাস থেকে আসা মাল" যদি আগের মাস থেকে নিজে থেকে আসে, তাহলে আগের মাসের "পরের মাসে যাওয়া মাল"-ও বদলানো যাবে না।
- **Home-এ "মেসে ক্যাশ জমা আছে" card** সবাই দেখবে: এ মাসের জমা, মেস ফান্ড থেকে বাজার, নিজের টাকায় বাজার (ক্যাশে প্রভাব নেই), আর shared ক্যাশ।

## 3. Feature List

### Mess ও User
- **Email + password দিয়ে login।** নতুন account খুললে email-এ ৬ সংখ্যার OTP দিয়ে verify হবে। Phone number লাগবে না।
- **Forgot password:** email দিলে reset code যাবে। Code আর নতুন password দিলে password বদলাবে, আর অন্য সব device থেকে logout হয়ে যাবে।
- Mess তৈরি, invite code বা QR দিয়ে join
- Member profile (নাম, ছবি, ফোন, রুম), inactive করা যাবে
- **Profile edit (Settings → Edit):** profile ছবি camera বা gallery থেকে upload, crop আর মুছে ফেলা (Supabase Storage-এর `avatars` bucket); নাম, রুম, মোবাইল নম্বর (ঐচ্ছিক) বদলানো; email বদলাতে নতুন email-এ OTP verify লাগবে; password বদলানো

### Meal
- রোজকার entry: সকাল / দুপুর / রাত / guest (০, ০.৫, ১, ২...)
- Calendar view, member ধরে বা দিন ধরে দেখা

### বাজার ও খরচ
- বাজার entry: কে করল, কে টাকা দিল (মেস ফান্ড বা কোনো member), কত টাকা, কী কী কিনল, রশিদের ছবি (ঐচ্ছিক: চাইলে দেবে, না দিলেও সেভ হবে)
- বাজারের পালা (rotation)
- Shared খরচ (সমান বা custom ভাগ)

### Deposit
- Meal deposit আর shared deposit আলাদা entry
- Method: cash / bKash / Nagad / অন্য কিছু, সাথে transaction ID

### Dashboard ও Report
- আজকের meal, এখনকার meal rate, আমার দুইটা balance, আসল বাজার খরচ, মেসে ক্যাশ জমা আছে
- কে পাবে আর কে দেবে (দুইটা খাতা আলাদা করে)
- **মাসের summary:** বেঁচে যাওয়া মাল (আগের মাস থেকে আসা / পরের মাসে যাওয়া), মেসের ক্যাশ (দুই খাতা), আর প্রত্যেক member-এর meal, meal খরচ, shared-এর ভাগ, deposit, পাবে/দেবে
- **PDF download আর share**

### যোগাযোগ
- **WhatsApp-এর মতো group chat:** text, ছবি, voice, @mention, reply, reaction, seen/delivered tick, typing indicator, edit/delete
- Notice board (manager-এর ঘোষণা)
- যেকোনো entry-তে comment বা আপত্তি
- **Push notification:** message, mention, notice, বাজারের পালা, due-র reminder, entry-তে comment
- Realtime: কেউ কিছু বদলালে সবার কাছে সাথে সাথে update

### বাড়তি
- **Duty roster, নিজেদের মতো ধরন দিয়ে:** রান্না, পরিষ্কার, বাথরুম, পানি আনা ইত্যাদি। Manager যত খুশি নতুন ধরন যোগ করতে পারবে, প্রতিটার জন্য ঠিক করবে কত দিন পর পর (প্রতিদিন / একদিন পর পর / সপ্তাহে ১ দিন) আর কারা পালাক্রমে করবে। App নিজে থেকেই পালা সাজাবে, পরে হাতে বদলানো যাবে। Duty হয়ে গেলে চিহ্ন দেওয়া যাবে, আর একজন আরেকজনের সাথে duty বদলের অনুরোধ করতে পারবে। Filter: তারিখ (আজ / এই সপ্তাহ / নির্দিষ্ট তারিখ), duty-র ধরন, আর "শুধু আমার duty"; তিনটা একসাথে কাজ করবে
- Weekly menu আর খাবারের poll। যেকোনো member poll খুলতে পারবে, আর চলতি poll-এ নতুন option যোগ করতে পারবে (কে যোগ করেছে দেখাবে)। Poll যে খুলেছে সে বা manager option মুছতে পারবে
- Bangla / English দুই ভাষা, Dark mode ✅
- Offline entry, net এলে sync
- Activity log: কে, কখন, কোন entry, আগে কী ছিল আর পরে কী হলো

### বাদ দেওয়া হয়েছে
- Meal on/off আর cutoff time
- Auto/default meal
- বাজারের list

## 4. Database (প্রাথমিক)

> আসল, চালু schema: `supabase/migrations/` (বিস্তারিত: `supabase/README.md`)। নিচের তালিকা শুরুর পরিকল্পনা।

```
profiles          id, name, phone, avatar_url, is_admin, is_blocked, fcm_token
messes            id, name, address, invite_code, default_split_mode, created_by
mess_members      mess_id, user_id, role(manager|member), room, is_active, joined_at
months            id, mess_id, year, month, is_closed, closed_at, stock_in, stock_in_manual, stock_out   -- বেঁচে যাওয়া মাল (টাকায়)
meals             id, month_id, user_id, date, breakfast, lunch, dinner, guest
bazar             id, month_id, shopper_id, paid_by (null = মেস ফান্ড), date, amount, items, receipt_url
shared_expenses   id, month_id, title, category, amount, split_mode(equal|custom), date
shared_splits     expense_id, user_id, amount | weight
deposits          id, month_id, user_id, type(meal|shared), amount, method, txn_id, date
bazar_rotation    id, mess_id, user_id, date
duty_types        id, mess_id, name, color, repeat(daily|alternate|weekly), member_ids[]
duty_roster       id, mess_id, duty_type_id, user_id, date, done_at
duty_swaps        id, roster_id, from_user, to_user, status
menus             id, mess_id, week_start, day, meal_time, item
polls / poll_options(created_by) / poll_votes
notices           id, mess_id, title, body, created_by, created_at
comments          id, entity_type, entity_id, user_id, body, is_objection
chat_messages     id, mess_id, sender_id, type(text|image|voice), body, media_url, reply_to, edited_at, deleted_at
chat_mentions     message_id, user_id
chat_reactions    message_id, user_id, emoji
chat_receipts     message_id, user_id, delivered_at, seen_at
activity_log      id, mess_id, actor_id, table_name, row_id, action, old_data, new_data, created_at
```

- Meal rate আর balance-এর হিসাব Postgres view বা function দিয়ে হবে, তাই সবসময় ঠিক থাকবে
- Activity log Postgres trigger দিয়ে নিজে থেকেই লেখা হবে
- Push notification যাবে Supabase Edge Function + FCM দিয়ে (database webhook থেকে trigger হবে)

## 5. Flutter Stack
`supabase_flutter`, `flutter_riverpod`, `go_router`, `drift` (offline cache আর sync), `firebase_messaging`, `pdf` + `printing`, `fl_chart`, `table_calendar`, `record` + `just_audio` (voice), `image_picker`, `easy_localization` (Bangla/English)

## 6. Admin Panel (Next.js, আলাদা project)
- Mobile app-এ কোনো admin screen থাকবে না। Admin panel হবে একটা আলাদা Next.js web app, যেটা **একই Supabase project** ব্যবহার করবে
- Login: Supabase Auth (email + password)। শুধু `admins` table-এ থাকলে ঢুকতে পারবে; কী করতে পারবে তা ঠিক হবে তার role-এর অনুমতি দিয়ে, এটা middleware-এ check হবে
- Screen (design canvas-এর "Admin Panel (Web)" page-এ আছে):
  1. **Login:** শুধু admin account
  2. **Dashboard:** মোট mess, user, আজকের active user, খোলা report; শেষ ৬ মাসে নতুন mess-এর chart; সদ্য খোলা mess
  3. **সব Mess:** খোঁজা, অবস্থা দিয়ে বাছাই (Active / Blocked / বন্ধ), block/unblock, page ধরে দেখা
  4. **Mess-এর বিস্তারিত:** invite code বদলানো, block, mess বন্ধ করা; Member tab (manager বানানো/সরানো), মাসের হিসাব tab (দুই খাতার carry, PDF, edit), Activity tab
  5. **সব User:** খোঁজা; পাশে বিস্তারিত; password reset email, সব device থেকে logout, admin বানানো, block
  6. **Report ও অভিযোগ:** খোলা/সমাধান হয়েছে; report-এর বিষয়বস্তু, কে report করেছে, admin note; message মোছা, user/mess block, সমাধান
  7. **Notification পাঠান:** সব user / শুধু manager / নির্দিষ্ট mess; শিরোনাম, message, এখনই বা সময় ঠিক করে; phone-এ কেমন দেখাবে তার preview; আগে পাঠানো notification-এর তালিকা
  8. **Activity Log:** admin-রা কী করেছে, মোছা যায় না; ধরন আর তারিখ দিয়ে বাছাই; CSV download
  9. **Support ticket:** খোলা / উত্তর দেওয়া / বন্ধ; ধরন (হিসাব, App, Account, পরামর্শ); কার দায়িত্বে; user-এর device আর app version; তৈরি উত্তর; internal note; উত্তর দিলে user-এর phone-এ push যাবে
  10. **App control** (শুধু Super Admin): সর্বশেষ আর সর্বনিম্ন version (এর নিচে থাকলে force update screen আসবে), নতুন version-এর banner; maintenance mode (message আর কখন আবার চালু হবে); feature চালু/বন্ধ (chat, poll, duty, সাপ্তাহিক menu, PDF, dark mode, push); privacy, terms আর support email
  12. **Manager-দের message:** manager-রা app থেকে admin-কে সরাসরি message করতে পারে (WhatsApp-এর মতো)। বাঁ দিকে কথোপকথনের তালিকা (mess-এর নাম, না-পড়া কতগুলো), ডান দিকে chat; "Mess দেখুন", আর দরকার হলে কথা থেকেই "Ticket বানান"; উত্তর দিলে manager-এর phone-এ push যাবে
  11. **Admin টিম ও Role:** invite দিয়ে admin যোগ করা (role-এর তালিকায় নতুন বানানো role-ও আসবে); প্রতিটা admin-এর পাশে "Role বদলান" আর "সরিয়ে দিন"; **নতুন role বানানো** (নাম + কোন কোন অনুমতি পাবে), role-এর অনুমতি বদলানো বা role মোছা (কেউ ওই role-এ থাকলে মোছা যাবে না)। Super Admin role বদলানো বা মোছা যায় না, আর অন্তত একজন Super Admin সবসময় থাকতে হবে। অনুমতিগুলো: mess/user দেখা, ticket, report, suspend/block, broadcast, app control, account মোছা অনুমোদন, activity log, admin ও role সামলানো, manager-দের message
- নিরাপত্তা: `service_role` key শুধু server-এ থাকবে (Server Actions বা Route Handlers), কখনো browser-এ যাবে না। অথবা RLS policy-তে `is_admin()` function দিয়ে admin-কে সব row দেখার অনুমতি দেওয়া যায়
- Admin যা করবে, সব `admin_audit_log`-এ লেখা থাকবে (update/delete বন্ধ)
- বাড়তি table: `reports (id, reporter_id, mess_id, target_type(message|entry), target_id, reason, details, status, admin_note)`, `broadcasts (id, title, body, target, mess_ids[], scheduled_at, sent_count)`, `admin_audit_log (id, admin_id, action, target_type, target_id, detail, created_at)`
- **App-এ Report:** chat message চেপে ধরলে মেনুতে (Reply, Copy, Forward, **Report করুন**), আর entry-র বিস্তারিত screen-এর ⋯ মেনুতে। কারণ বাছতে হবে (গালিগালাজ বা হয়রানি / ভুল বা ভুয়া হিসাব / Spam / অন্য কিছু), চাইলে বিস্তারিত লেখা যাবে। কে report করেছে, mess-এর কেউ জানবে না; শুধু admin দেখবে
- আরও table:
  - `admin_roles (id, name, is_locked, permissions text[])`: Super Admin হলো locked role
  - `admins (user_id, role_id, invited_by, created_at)`: প্রতিটা server action-এ `has_permission('...')` check হবে
  - `support_tickets (id, user_id, mess_id, category, subject, status, assigned_to, app_version, device, created_at)`
  - `ticket_messages (id, ticket_id, sender_id, is_admin, body, image_url, is_internal, created_at)`
  - `app_config (id=1, latest_version, min_version, soft_update, maintenance, maintenance_msg, maintenance_until, feature_flags jsonb, privacy_url, terms_url, support_email)`: app খোলার সময় এটা পড়বে
  - `deletion_requests (user_id, requested_at, purge_after)`
  - `admin_conversations (id, manager_id, mess_id, last_message_at, unread_admin, unread_manager)`: প্রতি manager-এর একটাই কথোপকথন
  - `admin_messages (id, conversation_id, sender_id, is_admin, body, image_url, created_at, seen_at)`: realtime; RLS-এ manager শুধু নিজেরটা দেখবে, admin দেখবে "Manager-দের message" অনুমতি থাকলে

## 7. App-এর screen ভাগ (Member / Manager / দুজনেরই)
- **শুরু:** Login, Signup, OTP, Forgot/Reset password, Mess তৈরি বা join, **Force update**, **Maintenance**
- **দুজনেরই:** Chat, Notification, Entry-র বিস্তারিত, Menu ও Poll, Profile edit, **সাহায্য ও Support** (FAQ, আমার ticket, নতুন ticket, ticket-এর কথোপকথন), **Account মুছে ফেলা**
- **Member:** Home (নিজের দুই balance, আজকের মিল আর menu, পরের duty, বাজারের পালা), মিল (শুধু নিজের), বাজার (শুধু দেখা), আমার হিসাব, মাসের summary (edit নেই), Notice (শুধু পড়া), Duty (swap request), More, Settings (mess settings নেই)
- **Manager:** উপরের সব, আর যোগ/edit/মোছা, **Admin-এর সাথে সরাসরি কথা** (More আর Settings থেকে; member-রা এটা দেখবে না), Member ও Manager, সব মাস ও carry, Activity log, **Notice দিন**, **সাপ্তাহিক menu সাজান**, Mess settings

### Notice দেওয়া (Manager)
- ধরন: সাধারণ / জরুরি / টাকা-পয়সা / খাবার; শিরোনাম, বিস্তারিত, ছবি (ঐচ্ছিক)
- উপরে pin করা, সবাইকে push, কত দিন দেখাবে (এরপর নিজে থেকে লুকিয়ে যাবে)
- `notices`-এ যোগ হবে: `category, image_url, pinned, push_sent, expires_at`

### সাপ্তাহিক menu (ঐচ্ছিক)
- Settings-এ "সাপ্তাহিক menu" switch আছে (`messes.menu_enabled`)। বন্ধ থাকলে কোথাও দেখাবে না
- শনি থেকে শুক্র, প্রতিদিন সকাল, দুপুর আর রাত, প্রতিটায় কয়েকটা item; এক দিনের menu অন্য দিনে copy করা যায়
- "প্রতি সপ্তাহে একই menu" চালু থাকলে প্রতি সপ্তাহে নিজে থেকে চলবে; বন্ধ থাকলে নির্দিষ্ট সপ্তাহের জন্য আলাদা menu
- Member Home-এ আজকের menu, আর Menu ও Poll-এ পুরো সপ্তাহ দেখাবে
- Table: `weekly_menu (id, mess_id, week_start NULL=প্রতি সপ্তাহ, day 0-6, meal_time(breakfast|lunch|dinner), items text[])`

### Account মুছে ফেলা
- Mess-এর একমাত্র manager হলে আগে অন্য কাউকে manager বানাতে হবে
- "মুছে ফেলুন" লিখে আর password দিয়ে নিশ্চিত করতে হবে; ৩০ দিন সময় থাকবে, এর মধ্যে login করলে বাতিল হয়ে যাবে
- Profile, ছবি, email আর chat-এর লেখা মুছে যাবে। হিসাবের row থেকে যাবে "সাবেক সদস্য" নামে, যাতে অন্যদের হিসাব না বদলায়
- ৩০ দিন পর একটা scheduled Edge Function (cron) সব মুছে দেবে (Play Store-এর নিয়মেও এটা লাগে)
