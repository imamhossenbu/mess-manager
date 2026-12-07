import type { Metadata } from "next";
import { Suspense } from "react";
import { ActionButton } from "@/components/action-button";
import { Badge, Card, initial, NoAccess, PageHeader, Skeleton, Tabs } from "@/components/ui";
import { allPermissions, can, permissionInfo, requireAdmin, type Permission } from "@/lib/admin";
import { bnAgo, bnDate, bnNum } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";
import { cancelInvite, deleteRole, removeAdmin, setAdminDisabled } from "../actions";
import { Collapsible, InviteForm, RoleEditor, RoleSelect } from "./team-tools";

export const metadata: Metadata = { title: "Admin টিম ও Role" };

type Member = {
  user_id: string;
  name: string;
  email: string | null;
  role_id: string;
  role_name: string;
  is_super: boolean;
  disabled_at: string | null;
  created_at: string;
  invited_by_name: string | null;
  last_sign_in_at: string | null;
  is_me: boolean;
};
type Invite = { id: string; email: string; role_name: string; invited_by_name: string | null; created_at: string; expires_at: string; has_account: boolean };
type Team = { admins: Member[]; invites: Invite[]; my_permissions: Permission[]; is_super: boolean };
type Role = { id: string; name: string; description: string | null; is_locked: boolean; permissions: Permission[]; admins: number };

async function Content({ searchParams }: { searchParams: Promise<{ tab?: string }> }) {
  const admin = await requireAdmin();
  if (!can(admin, "manage_admins")) return <NoAccess />;
  const tab = (await searchParams).tab === "roles" ? "roles" : "team";
  const sb = await supabase();
  const [{ data: t }, { data: r }] = await Promise.all([sb.rpc("admin_list_team"), sb.rpc("admin_list_roles")]);
  const team = t as Team | null;
  const roles = (r ?? []) as Role[];
  if (!team) return <p className="text-muted">তথ্য আনা যায়নি। Page reload করুন।</p>;

  // the same rule the database enforces, so the screen only offers what will work
  const mine = new Set(team.my_permissions);
  const grantable = roles
    .filter((x) => team.is_super || (!x.is_locked && x.permissions.every((p) => mine.has(p))))
    // smallest roles first, Super Admin last, so the invite form never defaults to full power
    .sort((a, b) => Number(a.is_locked) - Number(b.is_locked) || a.permissions.length - b.permissions.length);
  const grantablePerms = team.is_super ? allPermissions : allPermissions.filter((p) => mine.has(p));
  const myRoleId = team.admins.find((a) => a.is_me)?.role_id;

  return (
    <>
      <div className="mb-5">
        <Tabs
          active={tab}
          items={[
            { key: "team", label: `টিম (${bnNum(team.admins.length)})`, href: "/team" },
            { key: "roles", label: `Role (${bnNum(roles.length)})`, href: "/team?tab=roles" },
          ]}
        />
      </div>

      {tab === "team" ? (
        <div className="space-y-6">
          <Card className="p-6">
            <h2 className="font-bold">নতুন admin যোগ করুন</h2>
            <p className="mb-4 mt-0.5 text-sm text-muted">
              ওই email-এ app-এর account থাকলে সাথে সাথে যোগ হবে। না থাকলে invite থাকবে; app-এ account খুলে admin panel-এ login করলেই admin হবেন।
            </p>
            <InviteForm roles={grantable.map((x) => ({ id: x.id, name: x.name }))} />
          </Card>

          <Card>
            <ul className="divide-y divide-line">
              {team.admins.map((a) => {
                const locked = a.is_me || (a.is_super && !team.is_super);
                return (
                  <li key={a.user_id} className={`flex flex-wrap items-center gap-4 px-5 py-4 ${a.disabled_at ? "bg-ground/60" : ""}`}>
                    <div className={`grid size-10 place-items-center rounded-full font-semibold ${a.is_super ? "bg-primary text-white" : "bg-primary-soft text-primary"}`}>
                      {initial(a.name || a.email || "?")}
                    </div>
                    <div className="min-w-0 flex-1">
                      <p className="flex flex-wrap items-center gap-2 font-medium">
                        {a.name || "নাম নেই"}
                        {a.is_me && <Badge tone="blue">আপনি</Badge>}
                        {a.disabled_at && <Badge tone="red">Access বন্ধ</Badge>}
                      </p>
                      <p className="truncate text-xs text-muted">
                        {a.email} · যোগ {bnDate(a.created_at)}
                        {a.invited_by_name && ` (${a.invited_by_name})`} · শেষ login {bnAgo(a.last_sign_in_at)}
                      </p>
                    </div>
                    <RoleSelect
                      user={a.user_id}
                      current={a.role_id}
                      roles={grantable.map((x) => ({ id: x.id, name: x.name }))}
                      disabled={locked}
                    />
                    {locked ? (
                      <span className="w-48 text-right text-xs text-muted">{a.is_me ? "নিজের access বদলানো যায় না" : "শুধু Super Admin বদলাতে পারেন"}</span>
                    ) : (
                      <div className="flex w-48 justify-end gap-2">
                        {a.disabled_at ? (
                          <ActionButton label="চালু করুন" action={setAdminDisabled.bind(null, a.user_id, false)} />
                        ) : (
                          <ActionButton
                            label="বন্ধ করুন"
                            confirm={`${a.name}-এর admin access বন্ধ করবেন?`}
                            detail="এখনই admin panel-এ আর কিছু করতে পারবেন না। পরে আবার চালু করা যাবে।"
                            action={setAdminDisabled.bind(null, a.user_id, true)}
                          />
                        )}
                        <ActionButton
                          label="সরান"
                          tone="danger"
                          confirm={`${a.name}-কে admin টিম থেকে সরাবেন?`}
                          detail="App-এর সাধারণ account থাকবে, শুধু admin access চলে যাবে। Activity log-এ তার কাজ থেকে যাবে।"
                          action={removeAdmin.bind(null, a.user_id)}
                        />
                      </div>
                    )}
                  </li>
                );
              })}
            </ul>
          </Card>

          {team.invites.length > 0 && (
            <Card>
              <h2 className="border-b border-line px-5 py-3 font-bold">অপেক্ষায় থাকা invite</h2>
              <ul className="divide-y divide-line">
                {team.invites.map((i) => (
                  <li key={i.id} className="flex flex-wrap items-center gap-4 px-5 py-3 text-sm">
                    <div className="min-w-0 flex-1">
                      <p className="font-medium">{i.email}</p>
                      <p className="text-xs text-muted">
                        {i.role_name} · {i.invited_by_name ?? "—"} · মেয়াদ {bnDate(i.expires_at)} পর্যন্ত
                        {i.has_account ? " · account আছে, login করলেই admin হবেন" : " · এখনো account খোলেননি"}
                      </p>
                    </div>
                    <ActionButton label="বাতিল" confirm="Invite বাতিল করবেন?" action={cancelInvite.bind(null, i.id)} />
                  </li>
                ))}
              </ul>
            </Card>
          )}
        </div>
      ) : (
        <div className="space-y-4">
          <Card className="p-6">
            <Collapsible label="+ নতুন role">
              <RoleEditor role={{ id: null, name: "", description: "", permissions: [] }} info={permissionInfo} grantable={grantablePerms} />
            </Collapsible>
          </Card>
          {roles.map((x) => {
            const editable = !x.is_locked && (team.is_super || (x.id !== myRoleId && x.permissions.every((p) => mine.has(p))));
            return (
              <Card key={x.id} className="p-6">
                <div className="flex flex-wrap items-start justify-between gap-3">
                  <div>
                    <p className="flex items-center gap-2 text-lg font-bold">
                      {x.name}
                      {x.is_locked && <Badge tone="green">সব অনুমতি · বদলানো যায় না</Badge>}
                    </p>
                    {x.description && <p className="text-sm text-muted">{x.description}</p>}
                    <p className="mt-1 text-xs text-muted">{bnNum(x.admins)} জন admin এই role-এ</p>
                  </div>
                  {editable && x.admins === 0 && (
                    <ActionButton label="মুছুন" tone="danger" confirm={`"${x.name}" role মুছবেন?`} action={deleteRole.bind(null, x.id)} />
                  )}
                </div>
                <div className="mt-3 flex flex-wrap gap-1.5">
                  {x.permissions.length === 0 && <span className="text-sm text-muted">কোনো অনুমতি নেই</span>}
                  {x.permissions.map((p) => (
                    <Badge key={p} tone="blue">
                      {permissionInfo[p]?.label ?? p}
                    </Badge>
                  ))}
                </div>
                {editable && (
                  <div className="mt-4 border-t border-line pt-4">
                    <Collapsible label="অনুমতি বদলান">
                      <RoleEditor
                        role={{ id: x.id, name: x.name, description: x.description ?? "", permissions: x.permissions }}
                        info={permissionInfo}
                        grantable={grantablePerms}
                      />
                    </Collapsible>
                  </div>
                )}
              </Card>
            );
          })}
        </div>
      )}
    </>
  );
}

export default function TeamPage({ searchParams }: PageProps<"/team">) {
  return (
    <>
      <PageHeader title="Admin টিম ও Role" sub="কে admin, কার কী অনুমতি। কেউ নিজের চেয়ে বেশি অনুমতি অন্যকে দিতে পারেন না।" />
      <Suspense fallback={<Skeleton />}>
        <Content searchParams={searchParams as Promise<{ tab?: string }>} />
      </Suspense>
    </>
  );
}
