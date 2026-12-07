import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Badge, Card, Empty, initial, NoAccess, PageHeader, Pagination, SearchBox, Skeleton, Tabs } from "@/components/ui";
import { can, requireAdmin } from "@/lib/admin";
import { bnAgo, bnNum } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";
import { ticketCategory, ticketNo, ticketStatus, type TicketStatus } from "@/lib/tickets";

export const metadata: Metadata = { title: "Support ticket" };
const PAGE = 25;

type Row = {
  id: string;
  number: number;
  subject: string;
  category: string;
  status: TicketStatus;
  user_name: string;
  user_email: string | null;
  mess_name: string | null;
  assigned_name: string | null;
  last_body: string | null;
  last_is_admin: boolean | null;
  messages: number;
  updated_at: string;
  total: number;
};
type Search = { q?: string; status?: string; page?: string };

function href(s: Search) {
  const p = new URLSearchParams(Object.entries(s).filter(([, v]) => v) as [string, string][]);
  const qs = p.toString();
  return qs ? `/tickets?${qs}` : "/tickets";
}

async function Content({ searchParams }: { searchParams: Promise<Search> }) {
  const admin = await requireAdmin();
  if (!can(admin, "tickets")) return <NoAccess />;
  const s = await searchParams;
  const tab = ["answered", "closed", "mine", "all"].includes(s.status ?? "") ? s.status! : "open";
  const page = Math.max(1, Number(s.page) || 1);
  const sb = await supabase();
  const { data, error } = await sb.rpc("admin_list_tickets", {
    p_status: ["open", "answered", "closed"].includes(tab) ? tab : null,
    p_q: s.q?.trim() || null,
    p_mine: tab === "mine",
    p_limit: PAGE,
    p_offset: (page - 1) * PAGE,
  });
  const rows = (data ?? []) as Row[];
  const total = rows[0]?.total ?? 0;
  const status = tab === "open" ? undefined : tab;

  return (
    <>
      <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
        <Tabs
          active={tab}
          items={[
            { key: "open", label: "উত্তরের অপেক্ষায়", href: href({ q: s.q }) },
            { key: "answered", label: "উত্তর দেওয়া", href: href({ q: s.q, status: "answered" }) },
            { key: "closed", label: "বন্ধ", href: href({ q: s.q, status: "closed" }) },
            { key: "mine", label: "আমার দায়িত্বে", href: href({ q: s.q, status: "mine" }) },
            { key: "all", label: "সব", href: href({ q: s.q, status: "all" }) },
          ]}
        />
        <SearchBox q={s.q} placeholder="#নম্বর, বিষয়, নাম বা email" hidden={{ status }} />
      </div>
      <Card>
        {error ? (
          <Empty>তালিকা আনা যায়নি। Page reload করুন।</Empty>
        ) : rows.length === 0 ? (
          <Empty>{s.q ? `"${s.q}" দিয়ে কোনো ticket পাওয়া যায়নি` : tab === "open" ? "সব ticket-এর উত্তর দেওয়া হয়েছে 🎉" : "কোনো ticket নেই"}</Empty>
        ) : (
          <>
            <ul className="divide-y divide-line">
              {rows.map((t) => {
                const st = ticketStatus[t.status];
                return (
                  <li key={t.id}>
                    <Link href={`/tickets/${t.id}`} className="flex items-start gap-3 px-5 py-4 hover:bg-ground">
                      <div className="grid size-9 shrink-0 place-items-center rounded-full bg-primary-soft font-semibold text-primary">
                        {initial(t.user_name || "?")}
                      </div>
                      <div className="min-w-0 flex-1">
                        <p className="flex flex-wrap items-center gap-2">
                          <span className="text-sm text-muted">{ticketNo(t.number)}</span>
                          <span className="truncate font-medium">{t.subject}</span>
                          <Badge tone={st.tone}>{st.text}</Badge>
                        </p>
                        <p className="mt-0.5 truncate text-sm text-muted">
                          {t.last_is_admin ? "আপনারা: " : `${t.user_name}: `}
                          {t.last_body ?? "ছবি"}
                        </p>
                        <p className="mt-1 text-xs text-muted">
                          {ticketCategory[t.category]} · {t.user_name}
                          {t.mess_name && ` · ${t.mess_name}`}
                          {t.assigned_name ? ` · দায়িত্বে ${t.assigned_name}` : " · কারও দায়িত্বে নেই"}
                        </p>
                      </div>
                      <div className="shrink-0 text-right text-xs text-muted">
                        <p>{bnAgo(t.updated_at)}</p>
                        <p className="mt-1">{bnNum(t.messages)}টি message</p>
                      </div>
                    </Link>
                  </li>
                );
              })}
            </ul>
            <Pagination page={page} pages={Math.ceil(total / PAGE)} href={(p) => href({ q: s.q, status, page: String(p) })} />
          </>
        )}
      </Card>
      <p className="mt-3 text-xs text-muted">মোট {bnNum(total)}টি</p>
    </>
  );
}

export default function TicketsPage({ searchParams }: PageProps<"/tickets">) {
  return (
    <>
      <PageHeader title="Support ticket" sub="User-দের প্রশ্ন আর সমস্যা। উত্তর দিলে user app-এ notification পায়।" />
      <Suspense fallback={<Skeleton />}>
        <Content searchParams={searchParams as Promise<Search>} />
      </Suspense>
    </>
  );
}
