"use client";

import { useState, useTransition } from "react";
import type { Permission } from "@/lib/admin";
import { inviteAdmin, saveRole, setAdminRole } from "../actions";

type RoleOption = { id: string; name: string };

const field = "rounded-xl border border-line bg-white px-3 py-2.5 text-sm outline-none focus:border-primary";

export function InviteForm({ roles }: { roles: RoleOption[] }) {
  const [email, setEmail] = useState("");
  const [role, setRole] = useState(roles[0]?.id ?? "");
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [pending, start] = useTransition();
  if (roles.length === 0) return <p className="text-sm text-muted">আপনি দিতে পারেন এমন কোনো role নেই।</p>;
  return (
    <form
      className="flex flex-wrap items-start gap-2"
      onSubmit={(e) => {
        e.preventDefault();
        start(async () => {
          const r = await inviteAdmin(email, role);
          setMsg(r.ok ? { ok: true, text: r.message ?? "হয়েছে" } : { ok: false, text: r.error });
          if (r.ok) setEmail("");
        });
      }}
    >
      <input
        type="email"
        required
        value={email}
        onChange={(e) => setEmail(e.target.value)}
        placeholder="email@example.com"
        aria-label="Email"
        className={`${field} w-72`}
      />
      <select value={role} onChange={(e) => setRole(e.target.value)} aria-label="Role" className={field}>
        {roles.map((r) => (
          <option key={r.id} value={r.id}>
            {r.name}
          </option>
        ))}
      </select>
      <button disabled={pending} className="rounded-xl bg-primary px-4 py-2.5 text-sm font-semibold text-white hover:bg-primary-dark disabled:opacity-60">
        {pending ? "হচ্ছে…" : "যোগ করুন"}
      </button>
      {msg && <p className={`basis-full text-sm ${msg.ok ? "text-primary" : "text-due"}`}>{msg.text}</p>}
    </form>
  );
}

export function RoleSelect({ user, current, roles, disabled }: { user: string; current: string; roles: RoleOption[]; disabled?: boolean }) {
  const [pending, start] = useTransition();
  const [value, setValue] = useState(current);
  const [err, setErr] = useState<string | null>(null);
  return (
    <span className="inline-flex flex-col">
      <select
        aria-label="Role"
        value={value}
        disabled={disabled || pending}
        onChange={(e) => {
          const next = e.target.value;
          setValue(next);
          start(async () => {
            const r = await setAdminRole(user, next);
            if (!r.ok) {
              setErr(r.error);
              setValue(current);
            } else setErr(null);
          });
        }}
        className="rounded-lg border border-line bg-white px-2.5 py-1.5 text-sm outline-none focus:border-primary disabled:bg-ground disabled:text-muted"
      >
        {/* the current role stays listed even if the caller cannot grant it */}
        {!roles.some((r) => r.id === current) && <option value={current}>—</option>}
        {roles.map((r) => (
          <option key={r.id} value={r.id}>
            {r.name}
          </option>
        ))}
      </select>
      {err && <span className="mt-1 text-xs text-due">{err}</span>}
    </span>
  );
}

type RoleDraft = { id: string | null; name: string; description: string; permissions: Permission[] };

export function RoleEditor({
  role,
  info,
  grantable,
  onDone,
}: {
  role: RoleDraft;
  info: Record<Permission, { label: string; hint: string }>;
  grantable: Permission[];
  onDone?: () => void;
}) {
  const [d, setD] = useState(role);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [pending, start] = useTransition();
  const toggle = (p: Permission) =>
    setD((x) => ({ ...x, permissions: x.permissions.includes(p) ? x.permissions.filter((y) => y !== p) : [...x.permissions, p] }));
  return (
    <form
      className="space-y-4"
      onSubmit={(e) => {
        e.preventDefault();
        start(async () => {
          const r = await saveRole(d.id, d.name, d.description, d.permissions);
          setMsg(r.ok ? { ok: true, text: r.message ?? "Save হয়েছে" } : { ok: false, text: r.error });
          if (r.ok && !d.id) {
            setD({ id: null, name: "", description: "", permissions: [] });
            onDone?.();
          }
        });
      }}
    >
      <div className="grid gap-3 md:grid-cols-2">
        <input required maxLength={40} value={d.name} onChange={(e) => setD({ ...d, name: e.target.value })} placeholder="Role-এর নাম" aria-label="Role-এর নাম" className={field} />
        <input value={d.description} onChange={(e) => setD({ ...d, description: e.target.value })} placeholder="ছোট বর্ণনা (ঐচ্ছিক)" aria-label="বর্ণনা" className={field} />
      </div>
      <div className="grid gap-2 sm:grid-cols-2">
        {(Object.keys(info) as Permission[]).map((p) => {
          const allowed = grantable.includes(p);
          return (
            <label
              key={p}
              title={allowed ? undefined : "আপনার নিজের এই অনুমতি নেই, তাই দিতে পারবেন না"}
              className={`flex items-start gap-3 rounded-xl border p-3 text-sm ${d.permissions.includes(p) ? "border-primary bg-primary-soft/50" : "border-line"} ${allowed ? "cursor-pointer" : "opacity-50"}`}
            >
              <input type="checkbox" disabled={!allowed} checked={d.permissions.includes(p)} onChange={() => toggle(p)} className="mt-0.5 size-4 accent-primary" />
              <span>
                <span className="block font-medium">{info[p].label}</span>
                <span className="text-xs text-muted">{info[p].hint}</span>
              </span>
            </label>
          );
        })}
      </div>
      <div className="flex items-center gap-3">
        <button disabled={pending} className="rounded-xl bg-primary px-4 py-2 text-sm font-semibold text-white hover:bg-primary-dark disabled:opacity-60">
          {pending ? "হচ্ছে…" : d.id ? "Save করুন" : "Role তৈরি করুন"}
        </button>
        {msg && <span className={`text-sm ${msg.ok ? "text-primary" : "text-due"}`}>{msg.text}</span>}
      </div>
    </form>
  );
}

export function Collapsible({ label, children }: { label: string; children: React.ReactNode }) {
  const [open, setOpen] = useState(false);
  return (
    <div>
      <button type="button" onClick={() => setOpen(!open)} className="text-sm font-semibold text-primary">
        {open ? "বন্ধ করুন" : label}
      </button>
      {open && <div className="mt-4">{children}</div>}
    </div>
  );
}
