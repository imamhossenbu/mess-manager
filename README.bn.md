<p align="right"><a href="README.md">English</a> · <b>বাংলা</b></p>

<div align="center">

<img src="apps/website/img/logo.svg" width="88" alt="মেস ম্যানেজার logo">

# মেস ম্যানেজার

**খাতা নয়, phone-এ মেসের হিসাব।** বাংলাদেশের ব্যাচেলর মেসের জন্য Android app।
মিল, বাজার, জমা, মাস শেষের হিসাব: সবার phone-এ একই হিসাব, সাথে সাথে।

[**⬇ App নামান (Android)**](https://mess-manager-website.vercel.app) ·
[Website](https://mess-manager-website.vercel.app) ·
[সব version](https://github.com/imamhossenbu/mess-manager/releases) ·
[Feature spec](docs/SPEC.md)

বিনা খরচে · কোনো বিজ্ঞাপন নেই · বাংলা ও English · Light ও Dark mode

</div>

---

<p align="center">
  <img src="apps/website/img/shot-home.webp" width="19%" alt="Home">
  <img src="apps/website/img/shot-meal.webp" width="19%" alt="মিল Calendar">
  <img src="apps/website/img/shot-bazar.webp" width="19%" alt="বাজার">
  <img src="apps/website/img/shot-summary.webp" width="19%" alt="মাসের Summary">
  <img src="apps/website/img/shot-chat.webp" width="19%" alt="মেসের Chat">
</p>

## কী কী করা যায়

| | |
|---|---|
| **মিল** | সকাল, দুপুর, রাত আর guest-এর মিল রোজ দেওয়া; calendar-এ দিন বা member ধরে দেখা |
| **দুই খাতা** | Meal-এর খাতা আর Shared খরচের খাতা আলাদা, মাস শেষে carry forward |
| **বাজার ও খরচ** | কে কবে কত টাকার বাজার করল, রশিদের ছবিসহ; shared খরচ সমান বা নিজের মতো ভাগ |
| **জমা** | Cash / bKash / Nagad, transaction ID সহ; কে পাবে আর কে দেবে এক নজরে |
| **মাসের summary** | পুরো মাসের হিসাব এক চাপে, PDF করে share |
| **Chat** | ছবি, voice, @mention, reply, reaction, seen tick |
| **Duty, poll, notice** | বাজার-রান্নার পালা (app মনে করিয়ে দেয়), খাবারের ভোট, manager-এর নোটিশ, সাপ্তাহিক menu |
| **Push notification** | Message, mention, notice, duty, বাকির reminder; প্রত্যেকে নিজের ভাষায় পায় |
| **Activity log** | কে, কখন, কোন entry বদলাল, আগে কী ছিল আর পরে কী হলো |

পুরো তালিকা আর হিসাবের নিয়ম: [`docs/SPEC.md`](docs/SPEC.md)

## Repo-তে কী আছে

| অংশ | কোথায় | কী দিয়ে | কোথায় চলে |
|---|---|---|---|
| Mobile app | [`apps/mobile/`](apps/mobile/) | Flutter, Riverpod, go_router | Android ([APK](https://github.com/imamhossenbu/mess-manager/releases/latest)) |
| Admin panel | [`apps/admin/`](apps/admin/) | Next.js 16, Tailwind | Vercel |
| Download website | [`apps/website/`](apps/website/) | HTML, CSS, ছোট JavaScript (build নেই) | [Vercel](https://mess-manager-website.vercel.app) |
| Database ও auth | [`supabase/`](supabase/) | Supabase (Postgres 17, Mumbai), RLS | Supabase |
| Push notification | [`supabase/functions/send-push/`](supabase/functions/send-push/) | Edge Function → Firebase Cloud Messaging | Supabase |
| Email (OTP) template | [`supabase/templates/`](supabase/templates/) | HTML | Supabase Auth |
| Script | [`scripts/`](scripts/) | bash | নিজের machine |

```
apps/
  mobile/      Flutter app (lib/features/<feature>/ ধরে ভাগ করা)
  admin/       Next.js admin panel
  website/     download website (index.html, css/, js/, img/)
supabase/
  migrations/  database-এর সব বদল, তারিখ অনুযায়ী
  functions/   Edge Function (send-push)
  templates/   OTP email
scripts/       db-migrate.sh, db-test.sh, release-apk.sh
docs/          SPEC.md, screenshots/
```

## নিজের machine-এ চালানো

যা লাগবে: Flutter 3.47+ (Dart 3.13), Node.js 20+, `psql`, আর একটা Supabase project।

### ১. Database
```bash
cp .env.example .env          # Supabase-এর URL, key, project ref, DB password বসান
scripts/db-migrate.sh         # বাকি থাকা migration চালায় (--status দিলে তালিকা দেখায়)
scripts/db-test.sh            # database smoke test; সব কাজ rollback হয়, আসল data-তে হাত দেয় না
```
বিস্তারিত: [`supabase/README.md`](supabase/README.md)। নতুন table বানালে `authenticated` আর `service_role`-কে
আলাদা করে `GRANT` দিতে হয়, এই project নিজে থেকে দেয় না।

### ২. Mobile app
```bash
cd apps/mobile
cp env/example.json env/dev.json   # SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, Firebase-এর মান
flutter pub get
flutter run --dart-define-from-file=env/dev.json
flutter test
```
App-এ শুধু **publishable** key যায়, secret key কখনো না। বিস্তারিত: [`apps/mobile/README.md`](apps/mobile/README.md)

### ৩. Admin panel
```bash
cd apps/admin
cp .env.example .env.local    # NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY
npm install
npm run dev                   # http://localhost:3000
```
শুধু `admins` table-এ থাকা account ঢুকতে পারে। Role আর permission panel-এর "Admin টিম ও Role" থেকে ঠিক হয়।
বিস্তারিত: [`apps/admin/README.md`](apps/admin/README.md)

### ৪. Website
```bash
cd apps/website
npm install && npm test       # unit test + page check (link, ছবি, first load ≤ 600 KB)
python3 -m http.server 8000   # http://localhost:8000
```
বাংলা লেখা `index.html`-এ, English লেখা `js/strings.mjs`-এ। বিস্তারিত: [`apps/website/README.md`](apps/website/README.md)

## নতুন version ছাড়া (Android)

1. `apps/mobile/pubspec.yaml`-এ `version` বাড়ান, যেমন `1.0.1+2`।
2. APK বানান:
   ```bash
   scripts/release-apk.sh 1.0.1             # build করে size, SHA-256 আর signature দেখায়
   scripts/release-apk.sh 1.0.1 --publish   # সাথে GitHub release-ও বানায়
   ```
   APK-টা release key দিয়ে sign হয়, ছোট রাখতে native library compress আর Dart code obfuscate করা হয় (≈১৯ MB)।
   Crash-এর stack trace পড়ার symbol থাকে `build/symbols/<version>`-এ, প্রতিটা release-এর জন্য রেখে দিন।
3. Website-এর বোতাম সবসময় সবচেয়ে নতুন release-এর `mess-manager.apk` নামায়। শুধু `apps/website/index.html`-এ
   লেখা version আর size হাতে বদলান।
4. পুরনো user-দের জানাতে admin panel-এর **App control** থেকে নতুন version-এর নম্বর দিন। App তখন "নতুন version
   এসেছে" বার্তা দেখায়, চাপলে website খোলে।

**Signing key:** `apps/mobile/android/key.properties` আর `apps/mobile/android/app/upload-keystore.jks` git-এ নেই,
থাকবেও না ([`key.properties.example`](apps/mobile/android/key.properties.example) দেখুন)। এ দুটো হারালে একই
app-এর update আর দেওয়া যাবে না, তাই নিরাপদ জায়গায় backup রাখুন।

## Deploy

| কী | কীভাবে |
|---|---|
| Website | Vercel project, Root Directory `apps/website`, Framework "Other"। `main`-এ push করলেই update। |
| Admin panel | Vercel project, Root Directory `apps/admin`, সাথে `NEXT_PUBLIC_SUPABASE_URL` আর `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`। |
| Database | `scripts/db-migrate.sh` |
| send-push | `npx supabase functions deploy send-push --no-verify-jwt --use-api` (Firebase-এর সেটআপ: [`supabase/functions/README.md`](supabase/functions/README.md)) |

## নিরাপত্তা

- `.env`, `apps/admin/.env.local`, `apps/mobile/env/*.json`, `key.properties` আর `*.jks` কখনো commit করবেন না।
  সবগুলো `.gitignore`-এ আছে।
- প্রতিটা table-এ Row Level Security চালু। একজন member শুধু নিজের মেসের data দেখতে পায়।
- Secret key শুধু script আর server-এ থাকে, app বা website-এ কখনো না।

## এখনো যা বাকি

- Offline entry, net এলে sync
- iOS build (Firebase-এর APNs সেটআপ লাগবে)
