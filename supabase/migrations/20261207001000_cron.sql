-- =====================================================================
-- 1000 scheduled jobs (pg_cron). Times are UTC; Bangladesh = UTC+6.
-- =====================================================================
create extension if not exists pg_cron;

-- every night 02:30 Bangladesh time: purge accounts whose 30-day grace is over
select cron.schedule('purge-deleted-accounts', '30 20 * * *', $$select public.purge_due_accounts()$$);

-- every night 03:00 Bangladesh time: drop read notifications older than 90 days
select cron.schedule('cleanup-notifications', '0 21 * * *',
  $$delete from public.notifications where read_at is not null and created_at < now() - interval '90 days'$$);
