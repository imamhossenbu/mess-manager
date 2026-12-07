import type { Metadata } from "next";
import { Suspense } from "react";
import { ActionButton } from "@/components/action-button";
import { Badge, Card, Empty, NoAccess, PageHeader, Pagination, Skeleton } from "@/components/ui";
import { can, requireAdmin } from "@/lib/admin";
import { bnDateTime, bnNum } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";
import { cancelBroadcast } from "../actions";
import { BroadcastComposer } from "./composer";

export const metadata: Metadata = { title: "Notification পাঠান" };
const PAGE = 20;

type Row = {
  id: string;
  title: string;
  body: string;
  target: "all" | "managers" | "messes";
  mess_names: string | null;
  scheduled_at: string;
  sent_at: string | null;
  sent_count: number;
  read_count: number;
  created_by_name: string | null;
  total: number;
};

const targetText = (r: Row) =>
  r.target === "all" ? "সবাই" : r.target === "managers" ? "সব Manager" : `Mess: ${r.mess_names ?? "—"}`;

async function History({ searchParams }: { searchParams: Promise<{ page?: string }> }) {
  const page = Math.max(1, Number((await searchParams).page) || 1);
  const sb = await supabase();
  const { data, error } = await sb.rpc("admin_list_broadcasts", { p_limit: PAGE, p_offset: (page - 1) * PAGE });
  const rows = (data ?? []) as Row[];
  const total = rows[0]?.total ?? 0;
  if (error) return <Empty>তালিকা আনা যায়নি</Empty>;
  if (rows.length === 0) return <Empty>এখনো কোনো notification পাঠানো হয়নি</Empty>;
  return (
    <>
      <ul className="divide-y divide-line">
        {rows.map((r) => (
          <li key={r.id} className="flex flex-wrap items-start gap-4 px-5 py-4">
            <div className="min-w-0 flex-1">
              <p className="flex flex-wrap items-center gap-2">
                <span className="font-semibold">{r.title}</span>
                {r.sent_at ? <Badge tone="green">পাঠানো হয়েছে</Badge> : <Badge tone="amber">Schedule করা</Badge>}
              </p>
              <p className="mt-0.5 line-clamp-2 text-sm text-muted">{r.body}</p>
              <p className="mt-1 text-xs text-muted">
                {targetText(r)} · {r.created_by_name ?? "—"} ·{" "}
                {r.sent_at ? bnDateTime(r.sent_at) : `যাবে ${bnDateTime(r.scheduled_at)}`}
              </p>
            </div>
            {r.sent_at ? (
              <div className="text-right text-sm">
                <p className="font-semibold">{bnNum(r.sent_count)} জন পেয়েছে</p>
                <p className="text-xs text-muted">
                  {bnNum(r.read_count)} জন খুলেছে
                  {r.sent_count > 0 && ` (${bnNum(Math.round((r.read_count / r.sent_count) * 100))}%)`}
                </p>
              </div>
            ) : (
              <ActionButton
                label="বাতিল করুন"
                confirm="Schedule বাতিল করবেন?"
                detail={`"${r.title}" আর পাঠানো হবে না।`}
                action={cancelBroadcast.bind(null, r.id)}
              />
            )}
          </li>
        ))}
      </ul>
      <Pagination page={page} pages={Math.ceil(total / PAGE)} href={(p) => `/broadcast?page=${p}`} />
    </>
  );
}

async function Content({ searchParams }: { searchParams: Promise<{ page?: string }> }) {
  const admin = await requireAdmin();
  if (!can(admin, "broadcast")) return <NoAccess />;
  return (
    <>
      <Card className="p-6">
        <BroadcastComposer />
      </Card>
      <h2 className="mb-3 mt-8 text-lg font-bold">আগে পাঠানো</h2>
      <Card>
        <History searchParams={searchParams} />
      </Card>
    </>
  );
}

export default function BroadcastPage({ searchParams }: PageProps<"/broadcast">) {
  return (
    <>
      <PageHeader title="Notification পাঠান" sub="সব user, সব Manager বা নির্দিষ্ট mess-এ push notification। App-এর notification list-এও থাকবে।" />
      <Suspense fallback={<Skeleton />}>
        <Content searchParams={searchParams as Promise<{ page?: string }>} />
      </Suspense>
    </>
  );
}
