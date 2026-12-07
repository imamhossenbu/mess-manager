import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { ActionButton } from "@/components/action-button";
import { Badge, Card, Empty, initial, messStatusTone, NoAccess, Skeleton, Tabs } from "@/components/ui";
import { can, requireAdmin } from "@/lib/admin";
import { bnAgo, bnDate, bnDateTime, bnNum, messStatusLabel, roleLabel } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";
import { resetInviteCode, setMemberRole, setMessStatus } from "../../actions";

export const metadata: Metadata = { title: "Mess-এর বিস্তারিত" };

type Member = {
  user_id: string;
  name: string;
  email: string | null;
  phone: string | null;
  role: "manager" | "member";
  room: string | null;
  joined_at: string;
  left_at: string | null;
  blocked_at: string | null;
};

const tableLabel: Record<string, string> = {
  meals: "মিল",
  bazar_entries: "বাজার",
  deposits: "Deposit",
  shared_expenses: "Shared খরচ",
  months: "মাস",
  mess_members: "Member",
  notices: "Notice",
  duty_types: "Duty",
  messes: "Mess",
};
const actionLabel: Record<string, string> = { insert: "যোগ করেছে", update: "বদলেছে", delete: "মুছেছে" };

async function Content({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ tab?: string }> }) {
  const admin = await requireAdmin();
  if (!can(admin, "view_data")) return <NoAccess />;
  const { id } = await params;
  const { tab = "members" } = await searchParams;
  if (!/^[0-9a-f-]{36}$/.test(id)) notFound();

  const sb = await supabase();
  const { data: mess } = await sb
    .from("messes")
    .select("id, name, address, status, invite_code, created_at, default_split, menu_enabled")
    .eq("id", id)
    .maybeSingle();
  if (!mess) notFound();
  const { data: memberRows } = await sb.rpc("admin_mess_members", { p_mess: id });
  const members = (memberRows ?? []) as Member[];
  const current = members.filter((m) => !m.left_at);
  const managers = current.filter((m) => m.role === "manager").length;
  const mayAct = can(admin, "suspend");

  return (
    <>
      <Link href="/messes" className="text-sm font-medium text-primary">
        ← সব Mess
      </Link>
      <div className="mt-3 mb-6 flex flex-wrap items-start justify-between gap-4">
        <div>
          <div className="flex items-center gap-3">
            <h1 className="text-2xl font-bold">{mess.name}</h1>
            <Badge tone={messStatusTone[mess.status]}>{messStatusLabel[mess.status]}</Badge>
          </div>
          <p className="mt-1 text-sm text-muted">
            {[mess.address, `খোলা হয়েছে ${bnDate(mess.created_at)}`, `${bnNum(current.length)} জন member`]
              .filter(Boolean)
              .join(" · ")}
          </p>
        </div>
        {mayAct && (
          <div className="flex flex-wrap gap-2">
            {mess.status !== "active" && (
              <ActionButton
                label="আবার চালু করুন"
                tone="primary"
                confirm="Mess আবার চালু করবেন?"
                detail="Member-রা আবার সব হিসাব দেখতে ও লিখতে পারবে।"
                reason
                action={setMessStatus.bind(null, id, "active")}
              />
            )}
            {mess.status !== "blocked" && (
              <ActionButton
                label="Block করুন"
                tone="danger"
                confirm={`"${mess.name}" block করবেন?`}
                detail="Member-রা app খুললে শুধু 'block করা হয়েছে' দেখবে, কোনো হিসাব দেখতে বা লিখতে পারবে না। পরে আবার চালু করা যাবে।"
                reason
                action={setMessStatus.bind(null, id, "blocked")}
              />
            )}
            {mess.status === "active" && (
              <ActionButton
                label="বন্ধ করুন"
                confirm={`"${mess.name}" বন্ধ করবেন?`}
                detail="Member-রা পুরনো হিসাব দেখতে পারবে, কিন্তু Manager নতুন কিছু বদলাতে পারবে না।"
                reason
                action={setMessStatus.bind(null, id, "closed")}
              />
            )}
          </div>
        )}
      </div>

      <div className="grid gap-4 md:grid-cols-3">
        <Card className="p-5">
          <p className="text-sm text-muted">Invite code</p>
          <p className="mt-1 font-mono text-2xl font-bold tracking-[0.3em]">{mess.invite_code}</p>
          {mayAct && (
            <div className="mt-3">
              <ActionButton
                label="নতুন code বানান"
                confirm="Invite code বদলাবেন?"
                detail="পুরনো code দিয়ে আর কেউ যোগ দিতে পারবে না। যারা আছে তাদের কিছু হবে না।"
                action={resetInviteCode.bind(null, id)}
              />
            </div>
          )}
        </Card>
        <Card className="p-5">
          <p className="text-sm text-muted">Manager</p>
          <p className="mt-1 text-lg font-semibold">
            {current.filter((m) => m.role === "manager").map((m) => m.name).join(", ") || "—"}
          </p>
        </Card>
        <Card className="p-5">
          <p className="text-sm text-muted">Setting</p>
          <p className="mt-1 text-sm">
            Shared খরচ: {mess.default_split === "custom" ? "Custom ভাগ" : "সমান ভাগ"}
            <br />
            সাপ্তাহিক menu: {mess.menu_enabled ? "চালু" : "বন্ধ"}
          </p>
        </Card>
      </div>

      <div className="mt-8 mb-4">
        <Tabs
          active={tab}
          items={[
            { key: "members", label: `Member (${bnNum(current.length)})`, href: `/messes/${id}` },
            { key: "activity", label: "Activity", href: `/messes/${id}?tab=activity` },
          ]}
        />
      </div>

      {tab === "activity" ? (
        <Suspense fallback={<Skeleton rows={3} />}>
          <Activity mess={id} />
        </Suspense>
      ) : (
        <Card>
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b border-line text-left text-xs text-muted">
                <th className="px-5 py-3 font-medium">নাম</th>
                <th className="px-5 py-3 font-medium">যোগাযোগ</th>
                <th className="px-5 py-3 font-medium">রুম</th>
                <th className="px-5 py-3 font-medium">যোগ দিয়েছে</th>
                <th className="px-5 py-3 font-medium">Role</th>
                {mayAct && <th className="px-5 py-3" />}
              </tr>
            </thead>
            <tbody className="divide-y divide-line">
              {members.map((m) => (
                <tr key={m.user_id} className={m.left_at ? "opacity-55" : ""}>
                  <td className="px-5 py-3">
                    <div className="flex items-center gap-3">
                      <div className="grid size-8 place-items-center rounded-full bg-primary-soft font-semibold text-primary">
                        {initial(m.name)}
                      </div>
                      <div>
                        <Link href={`/users?q=${encodeURIComponent(m.email ?? m.name)}`} className="font-medium hover:underline">
                          {m.name || "—"}
                        </Link>
                        {m.blocked_at && (
                          <span className="ml-2">
                            <Badge tone="red">Blocked</Badge>
                          </span>
                        )}
                        {m.left_at && <p className="text-xs text-muted">ছেড়ে গেছে {bnDate(m.left_at)}</p>}
                      </div>
                    </div>
                  </td>
                  <td className="px-5 py-3 text-muted">
                    {m.email}
                    {m.phone && <p className="text-xs">{m.phone}</p>}
                  </td>
                  <td className="px-5 py-3">{m.room ?? "—"}</td>
                  <td className="px-5 py-3 text-muted">{bnDate(m.joined_at)}</td>
                  <td className="px-5 py-3">
                    <Badge tone={m.role === "manager" ? "green" : "gray"}>{roleLabel[m.role]}</Badge>
                  </td>
                  {mayAct && (
                    <td className="px-5 py-3 text-right">
                      {!m.left_at &&
                        (m.role === "manager" ? (
                          managers > 1 && (
                            <ActionButton
                              label="Member করুন"
                              confirm={`${m.name}-কে Manager থেকে সরাবেন?`}
                              action={setMemberRole.bind(null, id, m.user_id, "member")}
                            />
                          )
                        ) : (
                          <ActionButton
                            label="Manager বানান"
                            confirm={`${m.name}-কে Manager বানাবেন?`}
                            detail="Manager সব হিসাব যোগ, বদল আর মুছতে পারে।"
                            action={setMemberRole.bind(null, id, m.user_id, "manager")}
                          />
                        ))}
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        </Card>
      )}
    </>
  );
}

async function Activity({ mess }: { mess: string }) {
  const sb = await supabase();
  const { data } = await sb
    .from("activity_log")
    .select("id, table_name, action, created_at, actor:profiles(full_name)")
    .eq("mess_id", mess)
    .order("created_at", { ascending: false })
    .limit(60);
  const rows = (data ?? []) as unknown as {
    id: number;
    table_name: string;
    action: string;
    created_at: string;
    actor: { full_name: string } | null;
  }[];
  if (rows.length === 0) return <Card><Empty>এখনো কোনো পরিবর্তন হয়নি</Empty></Card>;
  return (
    <Card>
      <ul className="divide-y divide-line">
        {rows.map((r) => (
          <li key={r.id} className="flex items-center gap-4 px-5 py-3 text-sm">
            <Badge tone={r.action === "delete" ? "red" : r.action === "insert" ? "green" : "amber"}>
              {tableLabel[r.table_name] ?? r.table_name}
            </Badge>
            <span className="flex-1">
              <b className="font-semibold">{r.actor?.full_name ?? "System"}</b> {actionLabel[r.action] ?? r.action}
            </span>
            <span className="text-xs text-muted" title={bnDateTime(r.created_at)}>
              {bnAgo(r.created_at)}
            </span>
          </li>
        ))}
      </ul>
    </Card>
  );
}

export default function MessDetailPage({ params, searchParams }: PageProps<"/messes/[id]">) {
  return (
    <Suspense fallback={<Skeleton rows={4} />}>
      <Content params={params} searchParams={searchParams as Promise<{ tab?: string }>} />
    </Suspense>
  );
}
