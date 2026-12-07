import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ActionButton } from "@/components/action-button";
import { Badge, Card, Empty, NoAccess, PageHeader, Pagination, Skeleton, Tabs, type Tone } from "@/components/ui";
import { can, requireAdmin } from "@/lib/admin";
import { bnAgo, bnDate, bnDateTime, bnNum } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";
import { handleReport } from "../actions";

export const metadata: Metadata = { title: "Report ও অভিযোগ" };
const PAGE = 20;

type Snap = Record<string, unknown>;
type Row = {
  id: string;
  target_type: "message" | "meal" | "bazar" | "deposit" | "shared_expense";
  target_id: string;
  reason: "abuse" | "wrong_entry" | "spam" | "other";
  details: string | null;
  snapshot: Snap | null;
  status: "open" | "resolved" | "dismissed";
  admin_note: string | null;
  created_at: string;
  handled_at: string | null;
  reporter_name: string | null;
  mess_id: string | null;
  mess_name: string | null;
  author_name: string | null;
  handled_by_name: string | null;
  target_gone: boolean;
  same_target: number;
  total: number;
};
type Search = { status?: string; page?: string };

const targetLabel: Record<Row["target_type"], string> = {
  message: "Chat message",
  meal: "Meal",
  bazar: "বাজার",
  deposit: "জমা",
  shared_expense: "শেয়ার্ড খরচ",
};
const reasonLabel: Record<Row["reason"], { text: string; tone: Tone }> = {
  abuse: { text: "গালাগালি / খারাপ ব্যবহার", tone: "red" },
  spam: { text: "Spam", tone: "amber" },
  wrong_entry: { text: "ভুল হিসাব", tone: "blue" },
  other: { text: "অন্য কারণ", tone: "gray" },
};
const statusBadge: Record<Row["status"], { text: string; tone: Tone }> = {
  open: { text: "খোলা", tone: "amber" },
  resolved: { text: "সমাধান হয়েছে", tone: "green" },
  dismissed: { text: "বাতিল", tone: "gray" },
};

function href(s: Search) {
  const p = new URLSearchParams(Object.entries(s).filter(([, v]) => v) as [string, string][]);
  const qs = p.toString();
  return qs ? `/reports?${qs}` : "/reports";
}

const taka = (v: unknown) => `৳${bnNum(Number(v ?? 0))}`;

/** What was reported, as it looked when the report was made. */
function Snapshot({ r }: { r: Row }) {
  const s = r.snapshot ?? {};
  let body: React.ReactNode;
  switch (r.target_type) {
    case "message":
      body = s.body ? (
        <p className="whitespace-pre-wrap">{String(s.body)}</p>
      ) : (
        <p className="italic text-muted">{s.type === "voice" ? "Voice message" : s.type === "image" ? "ছবি" : "লেখা নেই"}</p>
      );
      break;
    case "meal":
      body = (
        <p>
          {bnDate(String(s.date))} · সকাল {bnNum(Number(s.breakfast))}, দুপুর {bnNum(Number(s.lunch))}, রাত{" "}
          {bnNum(Number(s.dinner))}
          {Number(s.guest) > 0 && `, অতিথি ${bnNum(Number(s.guest))}`}
        </p>
      );
      break;
    case "bazar":
      body = (
        <p>
          {bnDate(String(s.date))} · <b>{taka(s.amount)}</b>
          {s.items ? ` · ${String(s.items)}` : ""}
        </p>
      );
      break;
    case "deposit":
      body = (
        <p>
          {bnDate(String(s.date))} · <b>{taka(s.amount)}</b> · {s.ledger === "shared" ? "শেয়ার্ড খরচ" : "মিল"} খাতে
        </p>
      );
      break;
    default:
      body = (
        <p>
          {bnDate(String(s.date))} · {String(s.title ?? "")} · <b>{taka(s.amount)}</b>
        </p>
      );
  }
  return (
    <div className="rounded-xl bg-ground px-4 py-3 text-sm">
      <p className="mb-1 text-xs text-muted">
        {targetLabel[r.target_type]}
        {r.author_name && ` · ${r.target_type === "message" ? "পাঠিয়েছে" : "entry দিয়েছে"} ${r.author_name}`}
        {r.target_gone && " · এখন আর নেই"}
      </p>
      {body}
    </div>
  );
}

function ReportCard({ r, mayAct }: { r: Row; mayAct: boolean }) {
  const st = statusBadge[r.status];
  const rs = reasonLabel[r.reason];
  return (
    <Card className="p-5">
      <div className="flex flex-wrap items-center gap-2">
        <Badge tone={rs.tone}>{rs.text}</Badge>
        <Badge tone={st.tone}>{st.text}</Badge>
        {r.same_target > 1 && <Badge tone="red">মোট {bnNum(r.same_target)} জন report করেছে</Badge>}
        <span className="ml-auto text-xs text-muted" title={bnDateTime(r.created_at)}>
          {bnAgo(r.created_at)}
        </span>
      </div>
      <p className="mt-3 text-sm">
        <b>{r.reporter_name ?? "মুছে যাওয়া user"}</b> report করেছে
        {r.mess_id && (
          <>
            {" · "}
            <Link href={`/messes/${r.mess_id}`} className="font-medium text-primary">
              {r.mess_name}
            </Link>
          </>
        )}
      </p>
      {r.details && <p className="mt-2 border-l-4 border-line pl-3 text-sm text-ink">“{r.details}”</p>}
      <div className="mt-3">
        <Snapshot r={r} />
      </div>

      {r.status !== "open" ? (
        <div className="mt-4 flex flex-wrap items-end justify-between gap-3 border-t border-line pt-4 text-sm">
          <div>
            <p className="text-muted">
              {r.handled_by_name ?? "কেউ একজন"} · {bnAgo(r.handled_at)}
            </p>
            {r.admin_note && <p className="mt-1">{r.admin_note}</p>}
          </div>
          {mayAct && (
            <ActionButton label="আবার খুলুন" action={handleReport.bind(null, r.id, "open", false)} />
          )}
        </div>
      ) : (
        mayAct && (
          <div className="mt-4 flex flex-wrap gap-2 border-t border-line pt-4">
            {r.target_type === "message" && !r.target_gone && (
              <ActionButton
                label="Message মুছে দিন"
                tone="danger"
                confirm="Message টা মুছে দেবেন?"
                detail="Chat-এ সবার কাছ থেকে message টা মুছে যাবে, জায়গায় লেখা থাকবে 'message মুছে ফেলা হয়েছে'। এই message-এর সব report সমাধান হয়ে যাবে।"
                reason
                reasonLabel="Note (log-এ থাকবে)"
                action={handleReport.bind(null, r.id, "resolved", true)}
              />
            )}
            <ActionButton
              label="সমাধান হয়েছে"
              tone="primary"
              confirm="সমাধান হয়েছে বলে রাখবেন?"
              detail="যেমন manager-কে বলে হিসাব ঠিক করানো হয়েছে। কী করা হলো লিখে রাখুন।"
              reason
              reasonLabel="কী করা হলো"
              action={handleReport.bind(null, r.id, "resolved", false)}
            />
            <ActionButton
              label="বাতিল করুন"
              confirm="Report বাতিল করবেন?"
              detail="কোনো সমস্যা পাওয়া যায়নি মনে হলে। কিছু বদলাবে না।"
              reason
              reasonLabel="কেন বাতিল"
              action={handleReport.bind(null, r.id, "dismissed", false)}
            />
          </div>
        )
      )}
    </Card>
  );
}

async function Content({ searchParams }: { searchParams: Promise<Search> }) {
  const admin = await requireAdmin();
  if (!can(admin, "reports")) return <NoAccess />;
  const s = await searchParams;
  const status = s.status === "all" ? "all" : ["resolved", "dismissed"].includes(s.status ?? "") ? s.status! : "open";
  const page = Math.max(1, Number(s.page) || 1);
  const sb = await supabase();
  const { data, error } = await sb.rpc("admin_list_reports", {
    p_status: status === "all" ? null : status,
    p_limit: PAGE,
    p_offset: (page - 1) * PAGE,
  });
  const rows = (data ?? []) as Row[];
  const total = rows[0]?.total ?? 0;
  const st = status === "open" ? undefined : status;

  return (
    <>
      <div className="mb-4">
        <Tabs
          active={status}
          items={[
            { key: "open", label: "খোলা", href: href({}) },
            { key: "resolved", label: "সমাধান হয়েছে", href: href({ status: "resolved" }) },
            { key: "dismissed", label: "বাতিল", href: href({ status: "dismissed" }) },
            { key: "all", label: "সব", href: href({ status: "all" }) },
          ]}
        />
      </div>
      {error ? (
        <Card>
          <Empty>তালিকা আনা যায়নি। Page reload করুন।</Empty>
        </Card>
      ) : rows.length === 0 ? (
        <Card>
          <Empty>{status === "open" ? "কোনো খোলা report নেই 🎉" : "কিছু নেই"}</Empty>
        </Card>
      ) : (
        <>
          <div className="grid gap-4 xl:grid-cols-2">
            {rows.map((r) => (
              <ReportCard key={r.id} r={r} mayAct={can(admin, "reports")} />
            ))}
          </div>
          {total > PAGE && (
            <Card className="mt-4">
              <Pagination page={page} pages={Math.ceil(total / PAGE)} href={(p) => href({ status: st, page: String(p) })} />
            </Card>
          )}
          <p className="mt-3 text-xs text-muted">মোট {bnNum(total)}টি</p>
        </>
      )}
    </>
  );
}

export default function ReportsPage({ searchParams }: PageProps<"/reports">) {
  return (
    <>
      <PageHeader title="Report ও অভিযোগ" sub="App থেকে member-রা যা report করেছে: chat message, ভুল হিসাব" />
      <Suspense fallback={<Skeleton />}>
        <Content searchParams={searchParams as Promise<Search>} />
      </Suspense>
    </>
  );
}
