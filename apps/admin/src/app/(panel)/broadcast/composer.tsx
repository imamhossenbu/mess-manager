"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import { bnNum } from "@/lib/format";
import { broadcastAudience, pickMesses, sendBroadcast, type Audience } from "../actions";
import Image from "next/image";

type Mess = { id: string; name: string; members: number };

const targets: { key: Audience; label: string; hint: string }[] = [
  { key: "all", label: "সবাই", hint: "App-এর সব user" },
  { key: "managers", label: "সব Manager", hint: "চালু mess-গুলোর Manager" },
  { key: "messes", label: "নির্দিষ্ট mess", hint: "বেছে নেওয়া mess-এর সব member" },
];

const field = "w-full rounded-xl border border-line bg-white px-3 py-2.5 text-sm outline-none focus:border-primary";

/** datetime-local value for "now + minutes" in the browser's time zone. */
function localInput(minutes: number) {
  const d = new Date(Date.now() + minutes * 60_000);
  d.setSeconds(0, 0);
  return new Date(d.getTime() - d.getTimezoneOffset() * 60_000).toISOString().slice(0, 16);
}

export function BroadcastComposer() {
  const [title, setTitle] = useState("");
  const [body, setBody] = useState("");
  const [target, setTarget] = useState<Audience>("all");
  const [chosen, setChosen] = useState<Mess[]>([]);
  const [q, setQ] = useState("");
  const [found, setFound] = useState<Mess[]>([]);
  const [later, setLater] = useState(false);
  const [when, setWhen] = useState("");
  const [count, setCount] = useState<number | null>(null);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [pending, start] = useTransition();
  const dialog = useRef<HTMLDialogElement>(null);

  const ids = chosen.map((m) => m.id);
  const idKey = ids.join(",");

  useEffect(() => {
    let live = true;
    broadcastAudience(target, idKey ? idKey.split(",") : []).then((n) => live && setCount(n));
    return () => {
      live = false;
    };
  }, [target, idKey]);

  useEffect(() => {
    if (target !== "messes") return;
    let live = true;
    const t = setTimeout(() => pickMesses(q).then((r) => live && setFound(r)), 250);
    return () => {
      live = false;
      clearTimeout(t);
    };
  }, [q, target]);

  const toggle = (m: Mess) => setChosen((c) => (c.some((x) => x.id === m.id) ? c.filter((x) => x.id !== m.id) : [...c, m]));

  const problem = !title.trim()
    ? "শিরোনাম লিখুন"
    : !body.trim()
      ? "Message লিখুন"
      : target === "messes" && chosen.length === 0
        ? "অন্তত একটা mess বেছে নিন"
        : later && !when
          ? "সময় দিন"
          : count === 0
            ? "কারও কাছে যাবে না"
            : null;

  const send = () =>
    start(async () => {
      const r = await sendBroadcast(title, body, target, target === "messes" ? ids : [], later ? new Date(when).toISOString() : null);
      if (r.ok) {
        dialog.current?.close();
        setTitle("");
        setBody("");
        setChosen([]);
        setLater(false);
        setMsg({ ok: true, text: later ? "Schedule করা হয়েছে, সময়মতো চলে যাবে" : `${bnNum(count ?? 0)} জনের কাছে পাঠানো হয়েছে` });
      } else setMsg({ ok: false, text: r.error });
    });

  return (
    <div className="grid gap-6 lg:grid-cols-[1fr_300px]">
      <div className="space-y-5">
        <label className="block">
          <span className="mb-1 flex justify-between text-sm font-medium">
            শিরোনাম <span className="text-xs text-muted">{bnNum(title.length)}/১২০</span>
          </span>
          <input value={title} onChange={(e) => {
              setTitle(e.target.value);
              setMsg(null);
            }} maxLength={120} placeholder="যেমন: নতুন feature এসেছে" className={field} />
        </label>
        <label className="block">
          <span className="mb-1 flex justify-between text-sm font-medium">
            Message <span className="text-xs text-muted">{bnNum(body.length)}/১০০০</span>
          </span>
          <textarea value={body} onChange={(e) => setBody(e.target.value)} maxLength={1000} rows={4} className={field} />
        </label>

        <fieldset>
          <legend className="mb-2 text-sm font-medium">কাদের কাছে যাবে</legend>
          <div className="grid gap-2 sm:grid-cols-3">
            {targets.map((t) => (
              <label
                key={t.key}
                className={`cursor-pointer rounded-xl border p-3 text-sm ${target === t.key ? "border-primary bg-primary-soft" : "border-line hover:bg-ground"}`}
              >
                <input type="radio" name="target" className="sr-only" checked={target === t.key} onChange={() => setTarget(t.key)} />
                <span className="block font-semibold">{t.label}</span>
                <span className="text-xs text-muted">{t.hint}</span>
              </label>
            ))}
          </div>
        </fieldset>

        {target === "messes" && (
          <div className="rounded-xl border border-line p-3">
            {chosen.length > 0 && (
              <div className="mb-3 flex flex-wrap gap-1.5">
                {chosen.map((m) => (
                  <button
                    key={m.id}
                    type="button"
                    onClick={() => toggle(m)}
                    className="rounded-full bg-primary px-3 py-1 text-xs font-semibold text-white"
                  >
                    {m.name} ✕
                  </button>
                ))}
              </div>
            )}
            <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Mess-এর নাম বা invite code" className={field} />
            <ul className="mt-2 max-h-48 divide-y divide-line overflow-y-auto text-sm">
              {found.length === 0 && <li className="py-3 text-center text-muted">কোনো চালু mess পাওয়া যায়নি</li>}
              {found.map((m) => (
                <li key={m.id}>
                  <label className="flex cursor-pointer items-center gap-3 py-2">
                    <input type="checkbox" checked={ids.includes(m.id)} onChange={() => toggle(m)} className="size-4 accent-primary" />
                    <span className="flex-1">{m.name}</span>
                    <span className="text-xs text-muted">{bnNum(m.members)} জন</span>
                  </label>
                </li>
              ))}
            </ul>
          </div>
        )}

        <fieldset className="flex flex-wrap items-center gap-4 text-sm">
          <legend className="mb-2 w-full text-sm font-medium">কখন</legend>
          <label className="flex items-center gap-2">
            <input type="radio" checked={!later} onChange={() => setLater(false)} className="accent-primary" /> এখনই
          </label>
          <label className="flex items-center gap-2">
            <input type="radio" checked={later} onChange={() => { setLater(true); setWhen((w) => w || localInput(60)); }} className="accent-primary" /> সময় ঠিক করে
          </label>
          {later && (
            <input
              type="datetime-local"
              value={when}
              min={localInput(5)}
              max={localInput(60 * 24 * 30)}
              onChange={(e) => setWhen(e.target.value)}
              className="rounded-xl border border-line px-3 py-2 text-sm outline-none focus:border-primary"
            />
          )}
        </fieldset>

        <div className="flex flex-wrap items-center gap-4 border-t border-line pt-5">
          <button
            type="button"
            disabled={!!problem || pending}
            onClick={() => {
              if (later && new Date(when).getTime() <= Date.now()) {
                setMsg({ ok: false, text: "ভবিষ্যতের একটা সময় দিন" });
                return;
              }
              setMsg(null);
              dialog.current?.showModal();
            }}
            className="rounded-xl bg-primary px-5 py-2.5 text-sm font-semibold text-white hover:bg-primary-dark disabled:opacity-50"
          >
            {later ? "Schedule করুন" : "পাঠান"}
          </button>
          <span className="text-sm text-muted">{problem ?? (count === null ? "…" : `${bnNum(count)} জনের কাছে যাবে`)}</span>
          {msg && <span className={`text-sm ${msg.ok ? "text-primary" : "text-due"}`}>{msg.text}</span>}
        </div>
      </div>

      {/* how it will look on a phone */}
      <div>
        <p className="mb-2 text-sm font-medium text-muted">Phone-এ যেমন দেখাবে</p>
        <div className="rounded-[2rem] bg-ink p-3 shadow-lg">
          <div className="rounded-[1.5rem] bg-gradient-to-b from-primary to-primary-dark p-3 pb-24">
            <p className="mb-3 text-center text-xs text-white/70">১০:৩০</p>
            <div className="rounded-2xl bg-white/95 p-3 text-ink">
              <p className="flex items-center gap-1.5 text-[11px] text-muted">
                <Image src="/logo.svg" alt="" width={16} height={16} unoptimized className="size-4 rounded" />
                মেস ম্যানেজার · এখন
              </p>
              <p className="mt-1 text-sm font-semibold">{title || "শিরোনাম"}</p>
              <p className="line-clamp-3 text-xs text-muted">{body || "Message এখানে দেখাবে"}</p>
            </div>
          </div>
        </div>
      </div>

      <dialog ref={dialog} className="m-auto w-full max-w-md rounded-2xl p-0 backdrop:bg-black/30">
        <div className="p-6">
          <h2 className="text-lg font-bold">{later ? "Schedule করবেন?" : "এখনই পাঠাবেন?"}</h2>
          <p className="mt-2 text-sm text-muted">
            <b className="text-ink">{bnNum(count ?? 0)} জনের</b> কাছে notification যাবে
            {later && `, ${new Date(when).toLocaleString("bn-BD", { dateStyle: "medium", timeStyle: "short" })}-এ`}।{" "}
            {later ? "সময়ের আগে বাতিল করা যাবে।" : "পাঠানোর পর আর ফেরানো যাবে না।"}
          </p>
          <div className="mt-4 rounded-xl bg-ground p-3 text-sm">
            <p className="font-semibold">{title}</p>
            <p className="whitespace-pre-wrap text-muted">{body}</p>
          </div>
          {msg && !msg.ok && <p className="mt-3 text-sm text-due">{msg.text}</p>}
          <div className="mt-6 flex justify-end gap-2">
            <button type="button" onClick={() => dialog.current?.close()} className="rounded-xl border border-line px-4 py-2 text-sm font-semibold hover:bg-ground">
              বাতিল
            </button>
            <button
              type="button"
              disabled={pending}
              onClick={send}
              className="rounded-xl bg-primary px-4 py-2 text-sm font-semibold text-white hover:bg-primary-dark disabled:opacity-60"
            >
              {pending ? "হচ্ছে…" : later ? "Schedule করুন" : "পাঠান"}
            </button>
          </div>
        </div>
      </dialog>
    </div>
  );
}
