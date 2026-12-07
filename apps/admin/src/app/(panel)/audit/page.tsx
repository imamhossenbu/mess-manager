import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Card, Empty, NoAccess, PageHeader, Pagination, Skeleton } from "@/components/ui";
import { can, requireAdmin } from "@/lib/admin";
import { auditArgs, auditKinds, describeAction, describeDetail, targetHref, targetText, type AuditFilter, type AuditRow } from "@/lib/audit";
import { bnDateTime, bnNum } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Activity log" };
const PAGE = 50;

type Search = AuditFilter & { page?: string };

function qs(s: Search) {
  const p = new URLSearchParams(Object.entries(s).filter(([, v]) => v) as [string, string][]);
  return p.toString();
}

const field = "rounded-xl border border-line bg-white px-3 py-2 text-sm outline-none focus:border-primary";

async function Content({ searchParams }: { searchParams: Promise<Search> }) {
  const admin = await requireAdmin();
  if (!can(admin, "audit_log")) return <NoAccess />;
  const s = await searchParams;
  const page = Math.max(1, Number(s.page) || 1);
  const sb = await supabase();
  const [{ data, error }, { data: admins }] = await Promise.all([
    sb.rpc("admin_list_audit", { ...auditArgs(s), p_limit: PAGE, p_offset: (page - 1) * PAGE }),
    sb.rpc("admin_audit_admins"),
  ]);
  const rows = (data ?? []) as AuditRow[];
  const total = rows[0]?.total ?? 0;
  const filter: AuditFilter = { admin: s.admin, kind: s.kind, from: s.from, to: s.to, q: s.q };
  const filtered = Object.values(filter).some(Boolean);

  return (
    <>
      <form className="mb-4 flex flex-wrap items-end gap-3">
        <label className="text-xs text-muted">
          Admin
          <select name="admin" defaultValue={s.admin ?? ""} className={`${field} mt-1 block`}>
            <option value="">সবাই</option>
            {((admins ?? []) as { user_id: string; name: string }[]).map((a) => (
              <option key={a.user_id} value={a.user_id}>
                {a.name}
              </option>
            ))}
          </select>
        </label>
        <label className="text-xs text-muted">
          কাজের ধরন
          <select name="kind" defaultValue={s.kind ?? ""} className={`${field} mt-1 block`}>
            <option value="">সব</option>
            {Object.entries(auditKinds).map(([k, v]) => (
              <option key={k} value={k}>
                {v}
              </option>
            ))}
          </select>
        </label>
        <label className="text-xs text-muted">
          থেকে
          <input type="date" name="from" defaultValue={s.from} className={`${field} mt-1 block`} />
        </label>
        <label className="text-xs text-muted">
          পর্যন্ত
          <input type="date" name="to" defaultValue={s.to} className={`${field} mt-1 block`} />
        </label>
        <label className="text-xs text-muted">
          খুঁজুন
          <input name="q" defaultValue={s.q} placeholder="Mess, user, কারণ…" className={`${field} mt-1 block w-56`} />
        </label>
        <button className="rounded-xl bg-primary px-4 py-2 text-sm font-semibold text-white hover:bg-primary-dark">দেখান</button>
        {filtered && (
          <Link href="/audit" className="px-2 py-2 text-sm text-muted hover:text-ink">
            Filter মুছুন
          </Link>
        )}
        <a
          href={`/audit/export${qs(filter) ? `?${qs(filter)}` : ""}`}
          className="ml-auto rounded-xl border border-line bg-white px-4 py-2 text-sm font-semibold hover:bg-ground"
        >
          ⬇ CSV download
        </a>
      </form>

      <Card className="overflow-x-auto">
        {error ? (
          <Empty>Log আনা যায়নি। Page reload করুন।</Empty>
        ) : rows.length === 0 ? (
          <Empty>{filtered ? "এই filter-এ কিছু পাওয়া যায়নি" : "এখনো কোনো কাজ হয়নি"}</Empty>
        ) : (
          <>
            <table className="w-full text-sm">
              <thead className="border-b border-line text-left text-xs text-muted">
                <tr>
                  <th className="px-5 py-3 font-medium">সময়</th>
                  <th className="px-3 py-3 font-medium">Admin</th>
                  <th className="px-3 py-3 font-medium">কী করেছেন</th>
                  <th className="px-3 py-3 font-medium">কোথায় / কাকে</th>
                  <th className="px-5 py-3 font-medium">বিস্তারিত</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-line">
                {rows.map((r) => {
                  const to = targetHref(r);
                  return (
                    <tr key={r.id} className="align-top hover:bg-ground/60">
                      <td className="whitespace-nowrap px-5 py-3 text-muted">{bnDateTime(r.created_at)}</td>
                      <td className="whitespace-nowrap px-3 py-3 font-medium">{r.admin_name ?? "—"}</td>
                      <td className="px-3 py-3">{describeAction(r.action)}</td>
                      <td className="px-3 py-3">
                        {to ? (
                          <Link href={to} className="text-primary hover:underline">
                            {targetText(r) ?? "দেখুন"}
                          </Link>
                        ) : (
                          (targetText(r) ?? <span className="text-muted">{r.target_id ? "মুছে গেছে" : "—"}</span>)
                        )}
                      </td>
                      <td className="max-w-md px-5 py-3 text-muted">{describeDetail(r) || "—"}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
            <Pagination page={page} pages={Math.ceil(total / PAGE)} href={(p) => `/audit?${qs({ ...filter, page: String(p) })}`} />
          </>
        )}
      </Card>
      <p className="mt-3 text-xs text-muted">মোট {bnNum(total)}টি কাজ। Log বদলানো বা মোছা যায় না।</p>
    </>
  );
}

export default function AuditPage({ searchParams }: PageProps<"/audit">) {
  return (
    <>
      <PageHeader title="Activity log" sub="Admin টিমের প্রতিটা কাজ: কে, কখন, কী করেছেন" />
      <Suspense fallback={<Skeleton />}>
        <Content searchParams={searchParams as Promise<Search>} />
      </Suspense>
    </>
  );
}
