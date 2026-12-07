import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Badge, Card, Empty, messStatusTone, NoAccess, PageHeader, Skeleton, Stat } from "@/components/ui";
import { can, requireAdmin } from "@/lib/admin";
import { bnAgo, bnMonthShort, bnNum, messStatusLabel } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Dashboard" };

type Dash = {
  messes: number;
  messes_active: number;
  messes_blocked: number;
  users: number;
  users_new_7d: number;
  active_today: number;
  open_reports: number;
  open_tickets: number;
  new_messes_by_month: { month: string; count: number }[];
  recent_messes: { id: string; name: string; status: string; created_at: string; members: number }[];
};

async function Content() {
  const admin = await requireAdmin();
  if (!can(admin, "view_data")) return <NoAccess />;
  const sb = await supabase();
  const { data, error } = await sb.rpc("admin_dashboard");
  if (error || !data) return <Card className="p-6 text-due">Dashboard আনা যায়নি। Page reload করুন।</Card>;
  const d = data as Dash;
  const max = Math.max(1, ...d.new_messes_by_month.map((m) => m.count));

  return (
    <>
      <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Stat label="মোট Mess" value={d.messes} hint={`${bnNum(d.messes_active)}টি চালু`} />
        <Stat label="মোট User" value={d.users} hint={`৭ দিনে নতুন ${bnNum(d.users_new_7d)}`} tone="blue" />
        <Stat label="আজ সক্রিয়" value={d.active_today} hint="app খুলেছে" tone="amber" />
        <Stat
          label="খোলা Report"
          value={d.open_reports}
          hint={`খোলা ticket ${bnNum(d.open_tickets)}`}
          tone={d.open_reports > 0 ? "red" : "gray"}
        />
      </div>

      <div className="mt-6 grid gap-6 xl:grid-cols-5">
        <Card className="p-6 xl:col-span-3">
          <h2 className="font-semibold">নতুন Mess · শেষ ৬ মাস</h2>
          <div className="mt-6 flex h-48 items-end gap-4" role="img" aria-label="প্রতি মাসে নতুন mess">
            {d.new_messes_by_month.map((m) => (
              <div key={m.month} className="flex flex-1 flex-col items-center gap-2">
                <span className="text-xs font-semibold text-muted">{bnNum(m.count)}</span>
                <div
                  className="w-full max-w-14 rounded-t-lg bg-primary"
                  style={{ height: `${Math.max(4, (m.count / max) * 150)}px`, opacity: m.count ? 1 : 0.25 }}
                />
                <span className="text-xs text-muted">{bnMonthShort(m.month)}</span>
              </div>
            ))}
          </div>
        </Card>

        <Card className="xl:col-span-2">
          <div className="flex items-center justify-between px-6 pt-5">
            <h2 className="font-semibold">সদ্য খোলা Mess</h2>
            <Link href="/messes" className="text-sm font-semibold text-primary">
              সব দেখুন
            </Link>
          </div>
          {d.recent_messes.length === 0 ? (
            <Empty>এখনো কোনো mess নেই</Empty>
          ) : (
            <ul className="mt-3 divide-y divide-line">
              {d.recent_messes.map((m) => (
                <li key={m.id}>
                  <Link href={`/messes/${m.id}`} className="flex items-center gap-3 px-6 py-3 hover:bg-ground">
                    <div className="min-w-0 flex-1">
                      <p className="truncate font-medium">{m.name}</p>
                      <p className="text-xs text-muted">
                        {bnNum(m.members)} জন · {bnAgo(m.created_at)}
                      </p>
                    </div>
                    <Badge tone={messStatusTone[m.status]}>{messStatusLabel[m.status]}</Badge>
                  </Link>
                </li>
              ))}
            </ul>
          )}
        </Card>
      </div>
    </>
  );
}

export default function DashboardPage() {
  return (
    <>
      <PageHeader title="Dashboard" sub="পুরো app-এর এক নজরে অবস্থা" />
      <Suspense fallback={<Skeleton rows={3} />}>
        <Content />
      </Suspense>
    </>
  );
}
