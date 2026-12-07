"use client";

import { useRef, useState, useTransition } from "react";
import type { ActionResult } from "@/lib/errors";

type Props = {
  label: string;
  /** Dialog title; when set, the action asks first. */
  confirm?: string;
  detail?: string;
  /** Show a reason box in the dialog (saved in the audit log). */
  reason?: boolean;
  /** Label for the reason box. */
  reasonLabel?: string;
  tone?: "primary" | "danger" | "plain";
  action: (reason?: string) => Promise<ActionResult>;
};

const styles = {
  primary: "bg-primary text-white hover:bg-primary-dark",
  danger: "bg-danger text-white hover:opacity-90",
  plain: "border border-line bg-white hover:bg-ground",
};

/** A button that runs a server action, optionally after a confirm dialog, and shows the outcome. */
export function ActionButton({ label, confirm, detail, reason, reasonLabel = "কারণ (log-এ থাকবে)", tone = "plain", action }: Props) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [pending, start] = useTransition();
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [why, setWhy] = useState("");

  const run = () =>
    start(async () => {
      const r = await action(reason ? why : undefined);
      setMsg(r.ok ? { ok: true, text: r.message ?? "হয়ে গেছে" } : { ok: false, text: r.error });
      if (r.ok) {
        dialog.current?.close();
        setWhy("");
      }
    });

  return (
    <span className="inline-flex flex-col items-start gap-1">
      <button
        type="button"
        disabled={pending}
        onClick={() => (confirm ? dialog.current?.showModal() : run())}
        className={`rounded-xl px-3.5 py-2 text-sm font-semibold transition disabled:opacity-60 ${styles[tone]}`}
      >
        {pending && !confirm ? "হচ্ছে…" : label}
      </button>
      {msg && <span className={`text-xs ${msg.ok ? "text-primary" : "text-due"}`}>{msg.text}</span>}
      {confirm && (
        <dialog ref={dialog} className="m-auto w-full max-w-md rounded-2xl p-0 backdrop:bg-black/30">
          <div className="p-6">
            <h2 className="text-lg font-bold">{confirm}</h2>
            {detail && <p className="mt-2 text-sm text-muted">{detail}</p>}
            {reason && (
              <label className="mt-4 block">
                <span className="mb-1 block text-sm font-medium">{reasonLabel}</span>
                <textarea
                  value={why}
                  onChange={(e) => setWhy(e.target.value)}
                  rows={3}
                  maxLength={300}
                  className="w-full rounded-xl border border-line px-3 py-2 text-sm outline-none focus:border-primary"
                />
              </label>
            )}
            {msg && !msg.ok && <p className="mt-3 text-sm text-due">{msg.text}</p>}
            <div className="mt-6 flex justify-end gap-2">
              <button
                type="button"
                onClick={() => dialog.current?.close()}
                className="rounded-xl border border-line px-4 py-2 text-sm font-semibold hover:bg-ground"
              >
                বাতিল
              </button>
              <button
                type="button"
                disabled={pending}
                onClick={run}
                className={`rounded-xl px-4 py-2 text-sm font-semibold disabled:opacity-60 ${
                  tone === "danger" ? styles.danger : styles.primary
                }`}
              >
                {pending ? "হচ্ছে…" : label}
              </button>
            </div>
          </div>
        </dialog>
      )}
    </span>
  );
}
