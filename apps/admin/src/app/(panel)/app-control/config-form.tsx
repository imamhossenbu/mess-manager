"use client";

import { useRef, useState, useTransition } from "react";
import { saveAppConfig, type AppConfigInput } from "../actions";

/** Switches the mobile app actually honours. Other keys in feature_flags are kept as they are. */
const features: { key: string; label: string; hint: string }[] = [
  { key: "chat", label: "চ্যাট", hint: "বন্ধ করলে চ্যাট tab-এ 'চ্যাট এখন বন্ধ' দেখাবে" },
  { key: "poll", label: "Poll", hint: "আরও tab থেকে Poll সরে যাবে" },
  { key: "duty", label: "Duty Roster", hint: "আরও tab আর হোমের duty ঘর সরে যাবে" },
  { key: "weekly_menu", label: "সাপ্তাহিক Menu", hint: "আরও tab আর হোমের আজকের menu সরে যাবে" },
  { key: "pdf", label: "মাসের হিসাব PDF / Share", hint: "Summary-র PDF আর Share বোতাম সরে যাবে" },
  { key: "push", label: "Push notification", hint: "নতুন phone আর register হবে না; app-এর ভেতরের notification থাকবে" },
  { key: "dark_mode", label: "Dark mode", hint: "Settings থেকে চেহারা বাছাই সরে যাবে, app সবসময় সাদা থাকবে" },
];

const field = "w-full rounded-xl border border-line bg-white px-3 py-2.5 text-sm outline-none focus:border-primary";

function Switch({ on, onChange, label }: { on: boolean; onChange: (v: boolean) => void; label: string }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={on}
      aria-label={label}
      onClick={() => onChange(!on)}
      className={`relative h-6 w-11 shrink-0 rounded-full transition ${on ? "bg-primary" : "bg-line"}`}
    >
      <span className={`absolute top-0.5 size-5 rounded-full bg-white shadow transition ${on ? "left-5.5" : "left-0.5"}`} />
    </button>
  );
}

function Section({ title, sub, children, tone }: { title: string; sub: string; children: React.ReactNode; tone?: "danger" }) {
  return (
    <section className={`rounded-2xl border bg-white p-6 ${tone === "danger" ? "border-danger/30" : "border-line"}`}>
      <h2 className="text-lg font-bold">{title}</h2>
      <p className="mb-5 mt-0.5 text-sm text-muted">{sub}</p>
      {children}
    </section>
  );
}

const cmp = (a: string, b: string) => {
  const x = a.split(".").map(Number), y = b.split(".").map(Number);
  for (let i = 0; i < 3; i++) if ((x[i] ?? 0) !== (y[i] ?? 0)) return (x[i] ?? 0) < (y[i] ?? 0) ? -1 : 1;
  return 0;
};

/** ISO time → value for <input type=datetime-local> in the browser's zone. */
const toLocal = (iso: string | null) => {
  if (!iso) return "";
  const d = new Date(iso);
  return new Date(d.getTime() - d.getTimezoneOffset() * 60_000).toISOString().slice(0, 16);
};

export function ConfigForm({ initial }: { initial: AppConfigInput }) {
  const [c, setC] = useState<AppConfigInput>(initial);
  const [until, setUntil] = useState(() => toLocal(initial.maintenance_until));
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [pending, start] = useTransition();
  const dialog = useRef<HTMLDialogElement>(null);
  const set = <K extends keyof AppConfigInput>(k: K, v: AppConfigInput[K]) => {
    setC((p) => ({ ...p, [k]: v }));
    setMsg(null);
  };
  const flag = (k: string) => c.feature_flags[k] !== false;

  const versionOk = (v: string) => /^\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(v.trim());
  const raisesMin = versionOk(c.min_version) && versionOk(initial.min_version) && cmp(c.min_version, initial.min_version) > 0;
  const turnsOnMaintenance = c.maintenance && !initial.maintenance;
  const changed = JSON.stringify({ ...c, maintenance_until: until }) !== JSON.stringify({ ...initial, maintenance_until: toLocal(initial.maintenance_until) });
  const warnings = [
    turnsOnMaintenance && "Maintenance চালু হলে কেউ app ব্যবহার করতে পারবে না, শুধু maintenance screen দেখবে।",
    raisesMin && `${c.min_version}-এর চেয়ে পুরনো app-এ 'Update করুন' screen আসবে, update না করে আর চালানো যাবে না।`,
  ].filter(Boolean) as string[];

  const save = () =>
    start(async () => {
      const r = await saveAppConfig({ ...c, maintenance_until: c.maintenance && until ? new Date(until).toISOString() : null });
      dialog.current?.close();
      setMsg(r.ok ? { ok: true, text: r.message ?? "Save হয়েছে" } : { ok: false, text: r.error });
    });

  return (
    <div className="space-y-6">
      <Section
        tone={c.maintenance ? "danger" : undefined}
        title="Maintenance mode"
        sub="Server-এ বড় কাজের সময় app বন্ধ রাখুন। Admin panel চালু থাকবে।"
      >
        <div className="flex items-center justify-between gap-4">
          <p className={`font-semibold ${c.maintenance ? "text-danger" : ""}`}>{c.maintenance ? "চালু: app বন্ধ আছে" : "বন্ধ: app স্বাভাবিক চলছে"}</p>
          <Switch on={c.maintenance} onChange={(v) => set("maintenance", v)} label="Maintenance mode" />
        </div>
        {c.maintenance && (
          <div className="mt-4 grid gap-4 md:grid-cols-[1fr_260px]">
            <label className="block text-sm">
              <span className="mb-1 block font-medium">User-রা যা দেখবে</span>
              <textarea
                rows={3}
                maxLength={300}
                value={c.maintenance_message}
                onChange={(e) => set("maintenance_message", e.target.value)}
                placeholder="App আরও ভালো করতে server-এ কাজ চলছে। আপনার কোনো হিসাব হারাবে না।"
                className={field}
              />
            </label>
            <label className="block text-sm">
              <span className="mb-1 block font-medium">কখন শেষ হবে (ঐচ্ছিক)</span>
              <input
                type="datetime-local"
                suppressHydrationWarning
                value={until}
                onChange={(e) => {
                  setUntil(e.target.value);
                  setMsg(null);
                }}
                className={field}
              />
              <span className="mt-1 block text-xs text-muted">এই সময়ে নিজে থেকে বন্ধ হয়ে যাবে (৫ মিনিটের মধ্যে)</span>
            </label>
          </div>
        )}
      </Section>

      <Section title="App version" sub="Play Store-এ নতুন version দেওয়ার পর এখানে লিখুন।">
        <div className="grid gap-4 md:grid-cols-2">
          <label className="block text-sm">
            <span className="mb-1 block font-medium">সর্বশেষ version</span>
            <input value={c.latest_version} onChange={(e) => set("latest_version", e.target.value)} placeholder="1.2.0" className={field} />
            <span className="mt-1 block text-xs text-muted">এর চেয়ে পুরনো app-এ &quot;নতুন version এসেছে&quot; banner (নিচের switch চালু থাকলে)</span>
          </label>
          <label className="block text-sm">
            <span className="mb-1 block font-medium">সর্বনিম্ন version</span>
            <input value={c.min_version} onChange={(e) => set("min_version", e.target.value)} placeholder="1.0.0" className={field} />
            <span className="mt-1 block text-xs text-muted">এর চেয়ে পুরনো app চলবে না, update করতেই হবে</span>
          </label>
        </div>
        <div className="mt-4 flex items-center justify-between gap-4 rounded-xl bg-ground px-4 py-3">
          <div>
            <p className="text-sm font-medium">নতুন version-এর banner দেখান</p>
            <p className="text-xs text-muted">পুরনো app-এ বন্ধ করা যায় এমন একটা update বার্তা</p>
          </div>
          <Switch on={c.soft_update} onChange={(v) => set("soft_update", v)} label="Update banner" />
        </div>
      </Section>

      <Section title="Feature চালু / বন্ধ" sub="কোনো feature-এ সমস্যা হলে নতুন version ছাড়াই সাময়িক বন্ধ রাখুন। কারও data মোছে না।">
        <ul className="divide-y divide-line">
          {features.map((f) => (
            <li key={f.key} className="flex items-center justify-between gap-4 py-3">
              <div>
                <p className={`text-sm font-medium ${flag(f.key) ? "" : "text-muted line-through"}`}>{f.label}</p>
                <p className="text-xs text-muted">{f.hint}</p>
              </div>
              <Switch on={flag(f.key)} onChange={(v) => set("feature_flags", { ...c.feature_flags, [f.key]: v })} label={f.label} />
            </li>
          ))}
        </ul>
      </Section>

      <Section title="Link ও যোগাযোগ" sub="Support email app-এর blocked screen-এ দেখায়। Privacy আর Terms link Play Store ও পরে app-এর Settings-এর জন্য।">
        <div className="grid gap-4 md:grid-cols-3">
          <label className="block text-sm">
            <span className="mb-1 block font-medium">Privacy policy</span>
            <input value={c.privacy_url} onChange={(e) => set("privacy_url", e.target.value)} placeholder="https://…" className={field} />
          </label>
          <label className="block text-sm">
            <span className="mb-1 block font-medium">Terms</span>
            <input value={c.terms_url} onChange={(e) => set("terms_url", e.target.value)} placeholder="https://…" className={field} />
          </label>
          <label className="block text-sm">
            <span className="mb-1 block font-medium">Support email</span>
            <input value={c.support_email} onChange={(e) => set("support_email", e.target.value)} placeholder="support@…" className={field} />
          </label>
        </div>
      </Section>

      <div className="sticky bottom-0 -mx-1 flex flex-wrap items-center gap-4 rounded-2xl border border-line bg-white/95 px-5 py-4 backdrop-blur">
        <button
          type="button"
          disabled={!changed || pending}
          onClick={() => (warnings.length ? dialog.current?.showModal() : save())}
          className="rounded-xl bg-primary px-5 py-2.5 text-sm font-semibold text-white hover:bg-primary-dark disabled:opacity-50"
        >
          {pending ? "Save হচ্ছে…" : "Save করুন"}
        </button>
        {changed && !msg && <span className="text-sm text-amber">Save করা হয়নি এমন বদল আছে</span>}
        {msg && <span className={`text-sm ${msg.ok ? "text-primary" : "text-due"}`}>{msg.text}</span>}
      </div>

      <dialog ref={dialog} className="m-auto w-full max-w-md rounded-2xl p-0 backdrop:bg-black/30">
        <div className="p-6">
          <h2 className="text-lg font-bold">সব user-এর উপর প্রভাব পড়বে</h2>
          <ul className="mt-3 list-disc space-y-2 pl-5 text-sm text-muted">
            {warnings.map((w) => (
              <li key={w}>{w}</li>
            ))}
          </ul>
          <div className="mt-6 flex justify-end gap-2">
            <button type="button" onClick={() => dialog.current?.close()} className="rounded-xl border border-line px-4 py-2 text-sm font-semibold hover:bg-ground">
              বাতিল
            </button>
            <button
              type="button"
              disabled={pending}
              onClick={save}
              className="rounded-xl bg-danger px-4 py-2 text-sm font-semibold text-white disabled:opacity-60"
            >
              {pending ? "হচ্ছে…" : "হ্যাঁ, Save করুন"}
            </button>
          </div>
        </div>
      </dialog>
    </div>
  );
}
