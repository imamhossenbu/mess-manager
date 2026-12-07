"use client";

import { useRouter } from "next/navigation";
import { useEffect, useLayoutEffect, useRef, useState, useTransition } from "react";
import { markConversationRead, sendManagerMessage, startConversation } from "../actions";

/** Re-fetches the page every few seconds so new messages show up. */
export function AutoRefresh({ seconds = 10 }: { seconds?: number }) {
  const router = useRouter();
  useEffect(() => {
    const t = setInterval(() => {
      if (document.visibilityState === "visible") router.refresh();
    }, seconds * 1000);
    return () => clearInterval(t);
  }, [router, seconds]);
  return null;
}

/** Clears the unread count once the admin has the conversation open. */
export function MarkRead({ conversation, unread }: { conversation: string; unread: number }) {
  useEffect(() => {
    if (unread > 0) void markConversationRead(conversation);
  }, [conversation, unread]);
  return null;
}

/** Scroll box that starts (and stays) at the newest message. */
export function ThreadScroller({ count, children }: { count: number; children: React.ReactNode }) {
  const box = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    box.current?.scrollTo({ top: box.current.scrollHeight });
  }, [count]);
  return (
    <div ref={box} className="flex-1 space-y-3 overflow-y-auto bg-ground/60 px-5 py-4">
      {children}
    </div>
  );
}

export function Composer({ conversation, disabledNote }: { conversation: string; disabledNote?: string }) {
  const [body, setBody] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [pending, start] = useTransition();
  const send = () => {
    if (!body.trim() || pending) return;
    start(async () => {
      const r = await sendManagerMessage(conversation, body);
      if (r.ok) {
        setBody("");
        setErr(null);
      } else setErr(r.error);
    });
  };
  return (
    <div className="border-t border-line bg-white p-3">
      {disabledNote && <p className="mb-2 text-xs text-amber">{disabledNote}</p>}
      <div className="flex items-end gap-2">
        <textarea
          value={body}
          onChange={(e) => setBody(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter" && !e.shiftKey && !e.nativeEvent.isComposing) {
              e.preventDefault();
              send();
            }
          }}
          rows={2}
          maxLength={4000}
          placeholder="Message লিখুন… (Enter চাপলে যাবে, নতুন লাইনের জন্য Shift+Enter)"
          className="flex-1 resize-none rounded-xl border border-line px-3 py-2 text-sm outline-none focus:border-primary"
        />
        <button
          type="button"
          onClick={send}
          disabled={pending || !body.trim()}
          className="rounded-xl bg-primary px-5 py-2.5 text-sm font-semibold text-white hover:bg-primary-dark disabled:opacity-50"
        >
          {pending ? "যাচ্ছে…" : "পাঠান"}
        </button>
      </div>
      {err && <p className="mt-1 text-xs text-due">{err}</p>}
    </div>
  );
}

export function StartButton({ manager, existing }: { manager: string; existing: boolean }) {
  const [pending, start] = useTransition();
  const [err, setErr] = useState<string | null>(null);
  return (
    <span className="flex flex-col items-end">
      <button
        type="button"
        disabled={pending}
        onClick={() =>
          start(async () => {
            const r = await startConversation(manager);
            if (r && !r.ok) setErr(r.error);
          })
        }
        className="rounded-lg border border-line px-3 py-1.5 text-xs font-semibold hover:bg-ground disabled:opacity-60"
      >
        {pending ? "খুলছে…" : existing ? "কথোপকথন খুলুন" : "Message লিখুন"}
      </button>
      {err && <span className="mt-1 text-xs text-due">{err}</span>}
    </span>
  );
}
