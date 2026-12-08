# Mess Manager

মেসের হিসাব রাখার app: মিল, বাজার, দুই খাতার জমা (Meal আর Shared), মাসের summary, carry forward,
chat, notice, duty, poll আর সাপ্তাহিক menu। বাংলাদেশের bachelor mess-এর জন্য।

| অংশ | কোথায় | অবস্থা |
|---|---|---|
| Database (Supabase, Postgres 17, Mumbai) | [`supabase/`](supabase/) | ✅ চালু |
| Email template (OTP) | [`supabase/templates/`](supabase/templates/) | ✅ চালু |
| Mobile app (Flutter) | [`apps/mobile/`](apps/mobile/) | 🚧 login, OTP, mess তৈরি/join, home |
| Admin panel (Next.js) | [`apps/admin/`](apps/admin/) | শুরু হয়নি |
| Download website (Vercel) | [`apps/website/`](apps/website/) | ✅ তৈরি, deploy বাকি |
| Feature list | [`docs/SPEC.md`](docs/SPEC.md) | ✅ |

## শুরু করতে
```bash
cp .env.example .env          # Supabase-এর key বসান
scripts/db-migrate.sh         # database migration
scripts/db-test.sh            # database smoke test (সব rollback হয়)
```
বিস্তারিত: [`supabase/README.md`](supabase/README.md)
