<p align="right"><b>English</b> · <a href="README.bn.md">বাংলা</a></p>

<div align="center">

<img src="docs/images/cover.jpg" width="100%" alt="Mess Manager app screens: meals, bazaar, home, monthly summary and chat">

# Mess Manager · মেস ম্যানেজার

**Shared-house accounts for Bangladeshi messes, on everyone's phone**

<img src="https://img.shields.io/badge/Flutter-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter">
<img src="https://img.shields.io/badge/Supabase-3FCF8E?style=flat-square&logo=supabase&logoColor=white" alt="Supabase">
<img src="https://img.shields.io/badge/PostgreSQL-4169E1?style=flat-square&logo=postgresql&logoColor=white" alt="PostgreSQL">
<img src="https://img.shields.io/badge/Firebase-FFCA28?style=flat-square&logo=firebase&logoColor=black" alt="Firebase">
<img src="https://img.shields.io/badge/Next.js-000000?style=flat-square&logo=nextdotjs&logoColor=white" alt="Next.js">

<a href="https://mess-manager-website.vercel.app"><b>Download for Android</b></a> &nbsp;·&nbsp; <a href="https://mess-manager-website.vercel.app"><b>Website</b></a> &nbsp;·&nbsp; <a href="https://github.com/imamhossenbu/mess-manager/releases"><b>Releases</b></a> &nbsp;·&nbsp; <a href="docs/SPEC.md"><b>Feature spec</b></a>

</div>

---

A "mess" is a shared home where members split meals and bills. Mess Manager replaces the paper ledger: everyone sees the same meals, shopping, deposits and month-end balance, updated live. It is free, has no ads, and works in Bangla and English with light and dark themes.

## Features

| | |
| --- | --- |
| **Meals** | Breakfast, lunch, dinner and guest meals, with a calendar by day or member |
| **Two ledgers** | Meal costs and shared costs kept apart and carried forward each month |
| **Shopping and costs** | Who spent what, with receipt photos; split evenly or your own way |
| **Deposits** | Cash, bKash or Nagad with transaction ID, and who owes whom |
| **Monthly summary** | The whole month in one tap, shared as a PDF |
| **Chat** | Photos, voice, mentions, replies, reactions and read receipts |
| **Duties, polls and notices** | Shopping and cooking turns with reminders, food votes and weekly menu |
| **Activity log** | Who changed which entry, when, and what it was before |

## How it fits together

```mermaid
flowchart LR
    App[Mobile app<br/>Flutter] --> DB[(Supabase<br/>Postgres, Auth, RLS)]
    Admin[Admin panel<br/>Next.js] --> DB
    DB --> Push[send-push<br/>Edge Function]
    Push --> FCM[Firebase Cloud Messaging]
    FCM --> App
```

| Part | Folder | Built with |
| --- | --- | --- |
| Mobile app | [`apps/mobile`](apps/mobile/) | Flutter, Riverpod, go_router |
| Admin panel | [`apps/admin`](apps/admin/) | Next.js 16, Tailwind CSS |
| Download website | [`apps/website`](apps/website/) | HTML, CSS and a little JavaScript |
| Database and auth | [`supabase`](supabase/) | Postgres 17 with Row Level Security |
| Push notifications | [`supabase/functions/send-push`](supabase/functions/send-push/) | Edge Function and Firebase |

## Run locally

You need Flutter 3.47+, Node.js 20+, `psql` and a Supabase project.

**1. Database**

```bash
cp .env.example .env       # Supabase URL, keys, project ref, database password
scripts/db-migrate.sh      # applies pending migrations
scripts/db-test.sh         # smoke test; everything is rolled back
```

**2. Mobile app**

```bash
cd apps/mobile
cp env/example.json env/dev.json
flutter pub get
flutter run --dart-define-from-file=env/dev.json
```

**3. Admin panel**

```bash
cd apps/admin
cp .env.example .env.local
npm install
npm run dev                # http://localhost:3000
```

Releases, deployment and signing are covered in the [Bangla README](README.bn.md) and in each folder's own README.

## Security

- Row Level Security is on for every table, so members only see their own mess.
- The app ships only the publishable key. Secret keys stay in scripts and on the server.

## Still to come

- Offline entries that sync when the network returns
- iOS build
