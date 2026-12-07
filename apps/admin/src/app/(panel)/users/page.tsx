import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ActionButton } from "@/components/action-button";
import { Badge, Card, Empty, initial, NoAccess, PageHeader, Pagination, SearchBox, Skeleton, Tabs } from "@/components/ui";
import { can, requireAdmin } from "@/lib/admin";
import { bnAgo, bnDate, bnNum, roleLabel } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";
import { logoutEverywhere, sendPasswordReset, setUserBlocked } from "../actions";

export const metadata: Metadata = { title: "সব User" };
const PAGE = 25;

type Row = {
  id: string;
  name: string;
  email: string | null;
  phone: string | null;
  created_at: string;
  last_sign_in_at: string | null;
  blocked_at: string | null;
  deleted_at: string | null;
  mess_id: string | null;
  mess_name: string | null;
  mess_role: "manager" | "member" | null;
  admin_role: string | null;
  total: number;
};
type Search = { q?: string; filter?: string; page?: string; u?: string };

function href(s: Search) {
  const p = new URLSearchParams(Object.entries(s).filter(([, v]) => v) as [string, string][]);
  const qs = p.toString();
  return qs ? `/users?${qs}` : "/users";
}

function UserBadges({ u }: { u: Row }) {
  return (
    <span className="flex flex-wrap gap-1">
      {u.blocked_at && <Badge tone="red">Blocked</Badge>}
      {u.deleted_at && <Badge tone="amber">মোছা হচ্ছে</Badge>}
      {u.admin_role && <Badge tone="blue">{u.admin_role}</Badge>}
    </span>
  );
}

async function Content({ searchParams }: { searchParams: Promise<Search> }) {
  const admin = await requireAdmin();
  if (!can(admin, "view_data")) return <NoAccess />;
  const s = await searchParams;
  const page = Math.max(1, Number(s.page) || 1);
  const filter = ["blocked", "deleting", "admins", "no_mess"].includes(s.filter ?? "") ? s.filter : undefined;
  const sb = await supabase();
  const { data, error } = await sb.rpc("admin_list_users", {
    p_q: s.q?.trim() || null,
    p_filter: filter ?? null,
    p_limit: PAGE,
    p_offset: (page - 1) * PAGE,
  });
  const rows = (data ?? []) as Row[];
  const total = rows[0]?.total ?? 0;
  const selected = rows.find((r) => r.id === s.u) ?? null;
  const mayAct = can(admin, "suspend");
  const base = { q: s.q, filter, page: page > 1 ? String(page) : undefined };

  return (
    <>
      <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
        <Tabs
          active={filter ?? "all"}
          items={[
            { key: "all", label: "সব", href: href({ q: s.q }) },
            { key: "blocked", label: "Blocked", href: href({ q: s.q, filter: "blocked" }) },
            { key: "deleting", label: "মোছা হচ্ছে", href: href({ q: s.q, filter: "deleting" }) },
            { key: "admins", label: "Admin", href: href({ q: s.q, filter: "admins" }) },
            { key: "no_mess", label: "Mess নেই", href: href({ q: s.q, filter: "no_mess" }) },
          ]}
        />
        <SearchBox q={s.q} placeholder="নাম, email বা phone" hidden={{ filter }} />
      </div>

      <div className="grid gap-6 xl:grid-cols-[1fr_360px]">
        <Card>
          {error ? (
            <Empty>তালিকা আনা যায়নি। Page reload করুন।</Empty>
          ) : rows.length === 0 ? (
            <Empty>{s.q ? `"${s.q}" দিয়ে কাউকে পাওয়া যায়নি` : "কোনো user নেই"}</Empty>
          ) : (
            <>
              <ul className="divide-y divide-line">
                {rows.map((u) => (
                  <li key={u.id}>
                    <Link
                      href={href({ ...base, u: u.id })}
                      scroll={false}
                      className={`flex items-center gap-3 px-5 py-3 hover:bg-ground ${u.id === s.u ? "bg-primary-soft" : ""}`}
                    >
                      <div className="grid size-9 shrink-0 place-items-center rounded-full bg-primary-soft font-semibold text-primary">
                        {initial(u.name || u.email || "?")}
                      </div>
                      <div className="min-w-0 flex-1">
                        <p className="flex items-center gap-2 truncate font-medium">
                          {u.name || "নাম নেই"} <UserBadges u={u} />
                        </p>
                        <p className="truncate text-xs text-muted">{u.email}</p>
                      </div>
                      <div className="hidden text-right text-xs text-muted md:block">
                        <p>{u.mess_name ? `${u.mess_name} · ${roleLabel[u.mess_role ?? "member"]}` : "Mess নেই"}</p>
                        <p>শেষ login {bnAgo(u.last_sign_in_at)}</p>
                      </div>
                    </Link>
                  </li>
                ))}
              </ul>
              <Pagination page={page} pages={Math.ceil(total / PAGE)} href={(p) => href({ q: s.q, filter, page: String(p) })} />
            </>
          )}
        </Card>

        <div>
          {selected ? (
            <Card className="sticky top-8 p-6">
              <div className="flex items-center gap-3">
                <div className="grid size-12 place-items-center rounded-full bg-primary text-lg font-semibold text-white">
                  {initial(selected.name || selected.email || "?")}
                </div>
                <div className="min-w-0">
                  <p className="truncate text-lg font-bold">{selected.name || "নাম নেই"}</p>
                  <p className="truncate text-sm text-muted">{selected.email}</p>
                </div>
              </div>
              <div className="mt-3">
                <UserBadges u={selected} />
              </div>
              <dl className="mt-5 space-y-3 text-sm">
                {[
                  ["Phone", selected.phone ?? "—"],
                  ["Mess", selected.mess_name ? `${selected.mess_name} (${roleLabel[selected.mess_role ?? "member"]})` : "কোনো mess-এ নেই"],
                  ["Account খোলা", bnDate(selected.created_at)],
                  ["শেষ login", bnAgo(selected.last_sign_in_at)],
                  ...(selected.blocked_at ? [["Block করা হয়েছে", bnDate(selected.blocked_at)]] : []),
                  ...(selected.deleted_at ? [["মোছার request", bnDate(selected.deleted_at)]] : []),
                ].map(([k, v]) => (
                  <div key={k} className="flex justify-between gap-4">
                    <dt className="text-muted">{k}</dt>
                    <dd className="text-right font-medium">{v}</dd>
                  </div>
                ))}
              </dl>
              {selected.mess_id && (
                <Link href={`/messes/${selected.mess_id}`} className="mt-4 inline-block text-sm font-semibold text-primary">
                  Mess দেখুন →
                </Link>
              )}
              {mayAct && (
                <div className="mt-6 flex flex-col items-stretch gap-2 border-t border-line pt-5">
                  {selected.email && (
                    <ActionButton
                      label="Password reset-এর code পাঠান"
                      confirm="Password reset-এর code পাঠাবেন?"
                      detail={`${selected.email}-এ একটা code যাবে। User app-এ "Password ভুলে গেছেন" থেকে নতুন password দিতে পারবে।`}
                      action={sendPasswordReset.bind(null, selected.id, selected.email)}
                    />
                  )}
                  <ActionButton
                    label="সব device থেকে logout"
                    confirm="সব device থেকে logout করাবেন?"
                    detail="User-কে আবার email আর password দিয়ে ঢুকতে হবে। Phone-এ push আসাও বন্ধ হবে, যতক্ষণ না আবার ঢোকে।"
                    action={logoutEverywhere.bind(null, selected.id)}
                  />
                  {selected.blocked_at ? (
                    <ActionButton
                      label="Unblock করুন"
                      tone="primary"
                      confirm={`${selected.name}-কে unblock করবেন?`}
                      reason
                      action={setUserBlocked.bind(null, selected.id, false)}
                    />
                  ) : (
                    <ActionButton
                      label="Block করুন"
                      tone="danger"
                      confirm={`${selected.name}-কে block করবেন?`}
                      detail="সব device থেকে বের করে দেওয়া হবে, আর login করতে পারবে না। Mess-এর হিসাবও দেখতে পারবে না। পরে unblock করা যাবে।"
                      reason
                      action={setUserBlocked.bind(null, selected.id, true)}
                    />
                  )}
                </div>
              )}
            </Card>
          ) : (
            <Card className="p-6 text-center text-sm text-muted">বিস্তারিত দেখতে বাঁ দিক থেকে কাউকে বেছে নিন</Card>
          )}
        </div>
      </div>
      <p className="mt-3 text-xs text-muted">মোট {bnNum(total)} জন</p>
    </>
  );
}

export default function UsersPage({ searchParams }: PageProps<"/users">) {
  return (
    <>
      <PageHeader title="সব User" sub="খুঁজুন, বিস্তারিত দেখুন, দরকার হলে block করুন" />
      <Suspense fallback={<Skeleton />}>
        <Content searchParams={searchParams as Promise<Search>} />
      </Suspense>
    </>
  );
}
