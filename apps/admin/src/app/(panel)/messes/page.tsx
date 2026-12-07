import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Badge, Card, Empty, messStatusTone, NoAccess, PageHeader, Pagination, SearchBox, Skeleton, Tabs } from "@/components/ui";
import { can, requireAdmin } from "@/lib/admin";
import { bnDate, bnNum, messStatusLabel } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "সব Mess" };
const PAGE = 20;

type Row = {
  id: string;
  name: string;
  address: string | null;
  status: string;
  invite_code: string;
  members: number;
  manager_names: string | null;
  created_at: string;
  total: number;
};
type Search = { q?: string; status?: string; page?: string };

function href(s: Search) {
  const p = new URLSearchParams(Object.entries(s).filter(([, v]) => v) as [string, string][]);
  const qs = p.toString();
  return qs ? `/messes?${qs}` : "/messes";
}

async function Content({ searchParams }: { searchParams: Promise<Search> }) {
  const admin = await requireAdmin();
  if (!can(admin, "view_data")) return <NoAccess />;
  const s = await searchParams;
  const page = Math.max(1, Number(s.page) || 1);
  const status = ["active", "blocked", "closed"].includes(s.status ?? "") ? s.status : undefined;
  const sb = await supabase();
  const { data, error } = await sb.rpc("admin_list_messes", {
    p_q: s.q?.trim() || null,
    p_status: status ?? null,
    p_limit: PAGE,
    p_offset: (page - 1) * PAGE,
  });
  const rows = (data ?? []) as Row[];
  const total = rows[0]?.total ?? 0;

  return (
    <>
      <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
        <Tabs
          active={status ?? "all"}
          items={[
            { key: "all", label: "সব", href: href({ q: s.q }) },
            { key: "active", label: "চালু", href: href({ q: s.q, status: "active" }) },
            { key: "blocked", label: "Blocked", href: href({ q: s.q, status: "blocked" }) },
            { key: "closed", label: "বন্ধ", href: href({ q: s.q, status: "closed" }) },
          ]}
        />
        <SearchBox q={s.q} placeholder="নাম, invite code বা ঠিকানা" hidden={{ status }} />
      </div>
      <Card>
        {error ? (
          <Empty>তালিকা আনা যায়নি। Page reload করুন।</Empty>
        ) : rows.length === 0 ? (
          <Empty>{s.q ? `"${s.q}" দিয়ে কোনো mess পাওয়া যায়নি` : "কোনো mess নেই"}</Empty>
        ) : (
          <>
            <table className="w-full text-sm">
              <thead>
                <tr className="border-b border-line text-left text-xs text-muted">
                  <th className="px-5 py-3 font-medium">Mess</th>
                  <th className="px-5 py-3 font-medium">Manager</th>
                  <th className="px-5 py-3 font-medium">Member</th>
                  <th className="px-5 py-3 font-medium">Invite code</th>
                  <th className="px-5 py-3 font-medium">খোলা হয়েছে</th>
                  <th className="px-5 py-3 font-medium">অবস্থা</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-line">
                {rows.map((m) => (
                  <tr key={m.id} className="hover:bg-ground">
                    <td className="px-5 py-3">
                      <Link href={`/messes/${m.id}`} className="font-semibold text-primary hover:underline">
                        {m.name}
                      </Link>
                      {m.address && <p className="text-xs text-muted">{m.address}</p>}
                    </td>
                    <td className="px-5 py-3">{m.manager_names ?? "—"}</td>
                    <td className="px-5 py-3">{bnNum(m.members)} জন</td>
                    <td className="px-5 py-3 font-mono tracking-widest">{m.invite_code}</td>
                    <td className="px-5 py-3 text-muted">{bnDate(m.created_at)}</td>
                    <td className="px-5 py-3">
                      <Badge tone={messStatusTone[m.status]}>{messStatusLabel[m.status]}</Badge>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
            <Pagination page={page} pages={Math.ceil(total / PAGE)} href={(p) => href({ ...s, status, page: String(p) })} />
          </>
        )}
      </Card>
      <p className="mt-3 text-xs text-muted">মোট {bnNum(total)}টি mess</p>
    </>
  );
}

export default function MessesPage({ searchParams }: PageProps<"/messes">) {
  return (
    <>
      <PageHeader title="সব Mess" sub="খুঁজুন, অবস্থা দেখুন, বিস্তারিত খুলুন" />
      <Suspense fallback={<Skeleton />}>
        <Content searchParams={searchParams as Promise<Search>} />
      </Suspense>
    </>
  );
}
