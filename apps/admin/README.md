# Admin panel (Next.js)

Web admin for the app owner. It uses the same Supabase project as the mobile app.

## Security model

- The browser and server use only the **publishable key** plus the admin's own session cookie.
  The Supabase secret key is never used here.
- What an admin can do is decided in the database:
  - `has_permission()` checks the admin's role.
  - Privileged writes go through `admin_*` RPCs. These are security definer, check the permission
    and write to `admin_audit_log`.
- `src/proxy.ts` sends signed-out visitors to `/login`.
  This is only an optimistic check: every page calls `requireAdmin()`.

## Run

```sh
cp .env.example .env.local   # fill URL + publishable key
npm install
npm run dev                  # http://localhost:3000
```

### First admin

Run once in SQL to make an existing app account a Super Admin:

```sql
insert into public.admins (user_id, role_id)
select u.id, r.id from auth.users u, public.admin_roles r
where u.email = 'you@example.com' and r.is_locked;
```

## Screens

| Status | Screens |
|---|---|
| Done | Login, Dashboard, সব Mess (search, status filter, paging), Mess-এর বিস্তারিত (block / close / reopen, new invite code, Manager বানানো, Activity), সব User (search, filters, block, logout everywhere, password reset code), Report ও অভিযোগ (resolve / dismiss / reported chat message মুছে দেওয়া), Support ticket (reply, team-only note, assign, close / reopen), Manager-দের message (inbox, unread, reply, seen, যেকোনো Manager-কে নতুন message), Notification পাঠান (সবাই / সব Manager / নির্দিষ্ট mess, এখনই বা schedule, কতজন খুলেছে), Activity log (admin, ধরন, তারিখ, খোঁজা দিয়ে filter; CSV download, যা নিজেও log-এ ওঠে), App control (maintenance + শেষ হওয়ার সময়, latest / min version, feature চালু/বন্ধ যা app মানে, link ও support email), Admin টিম ও Role (যোগ / invite, role বদল, access বন্ধ, সরানো; role তৈরি ও অনুমতি) |
| Not yet | Account মোছার request অনুমোদন (`approve_deletion` permission আছে, screen নেই); mobile app-এ Support ticket, Report আর "Admin টিমকে লিখুন" screen |

Admin টিমের নিয়ম database-এ বসানো: কেউ নিজের admin access বদলাতে পারেন না; Super Admin role দেওয়া বা কোনো Super Admin-কে বদলানো শুধু Super Admin পারেন; অন্যরা নিজের নেই এমন অনুমতি কোনো role-এ দিতে পারেন না, আর নিজের role-ও বদলাতে পারেন না।

Next.js 16: Cache Components and Partial Prefetching are on. Anything that reads cookies or
`searchParams` sits inside `<Suspense>`.
