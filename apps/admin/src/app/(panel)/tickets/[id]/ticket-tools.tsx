"use client";

import { useState, useTransition } from "react";
import { assignTicket, replyTicket } from "../../actions";

/** Reply box: a public answer (user gets a notification) or a note only the team sees. */
export function ReplyForm({ ticket, closed }: { ticket: string; closed: boolean }) {
  const [body, setBody] = useState("");
  const [internal, setInternal] = useState(false);
  const [pending, start] = useTransition();
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);

  const send = (close: boolean) =>
    start(async () => {
      const r = await replyTicket(ticket, body, internal, close);
      setMsg(r.ok ? { ok: true, text: r.message ?? "পাঠানো হয়েছে" } : { ok: false, text: r.error });
      if (r.ok) setBody("");
    });

  return (
    <div className={`rounded-2xl border p-4 ${internal ? "border-amber/30 bg-amber-soft" : "border-line bg-white"}`}>
      <textarea
        value={body}
        onChange={(e) => setBody(e.target.value)}
        rows={4}
        maxLength={4000}
        placeholder={internal ? "শুধু admin টিম দেখবে, user দেখবে না" : closed ? "Ticket বন্ধ আছে। উত্তর দিলে আবার চালু হবে" : "User-কে উত্তর লিখুন"}
        className="w-full resize-y rounded-xl border border-line bg-white px-3 py-2 text-sm outline-none focus:border-primary"
      />
      <div className="mt-3 flex flex-wrap items-center gap-3">
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" checked={internal} onChange={(e) => setInternal(e.target.checked)} className="size-4 accent-primary" />
          শুধু টিমের জন্য note
        </label>
        <div className="ml-auto flex gap-2">
          {!internal && !closed && (
            <button
              type="button"
              disabled={pending || !body.trim()}
              onClick={() => send(true)}
              className="rounded-xl border border-line bg-white px-4 py-2 text-sm font-semibold hover:bg-ground disabled:opacity-50"
            >
              উত্তর দিয়ে বন্ধ করুন
            </button>
          )}
          <button
            type="button"
            disabled={pending || !body.trim()}
            onClick={() => send(false)}
            className="rounded-xl bg-primary px-4 py-2 text-sm font-semibold text-white hover:bg-primary-dark disabled:opacity-50"
          >
            {pending ? "পাঠানো হচ্ছে…" : internal ? "Note রাখুন" : "উত্তর পাঠান"}
          </button>
        </div>
      </div>
      {msg && <p className={`mt-2 text-sm ${msg.ok ? "text-primary" : "text-due"}`}>{msg.text}</p>}
    </div>
  );
}

export function AssignSelect({ ticket, current, admins }: { ticket: string; current: string | null; admins: { user_id: string; name: string }[] }) {
  const [pending, start] = useTransition();
  const [err, setErr] = useState<string | null>(null);
  return (
    <div>
      <select
        aria-label="কার দায়িত্বে"
        defaultValue={current ?? ""}
        disabled={pending}
        onChange={(e) =>
          start(async () => {
            const r = await assignTicket(ticket, e.target.value || null);
            setErr(r.ok ? null : r.error);
          })
        }
        className="w-full rounded-xl border border-line bg-white px-3 py-2 text-sm outline-none focus:border-primary disabled:opacity-60"
      >
        <option value="">কারও দায়িত্বে নেই</option>
        {admins.map((a) => (
          <option key={a.user_id} value={a.user_id}>
            {a.name}
          </option>
        ))}
      </select>
      {err && <p className="mt-1 text-xs text-due">{err}</p>}
    </div>
  );
}
