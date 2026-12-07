import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Badge, Card, Empty, initial, messStatusTone, NoAccess, PageHeader, Skeleton, Tabs } from "@/components/ui";
import { can, requireAdmin } from "@/lib/admin";
import { bnAgo, bnDateTime, bnNum, messStatusLabel } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";
import { AutoRefresh, Composer, MarkRead, StartButton, ThreadScroller } from "./chat-tools";

export const metadata: Metadata = { title: "Manager-দের message" };

type Conv = {
  id: string;
  manager_name: string;
  manager_email: string | null;
  mess_name: string | null;
  still_manager: boolean;
  assigned_name: string | null;
  last_message_at: string | null;
  last_body: string | null;
  last_is_admin: boolean | null;
  unread_for_admin: number;
  unread_for_manager: number;
  total: number;
};
type Msg = {
  id: string;
  body: string | null;
  image_url: string | null;
  is_admin: boolean;
  seen_at: string | null;
  created_at: string;
  sender_name: string | null;
};
type Thread = {
  id: string;
  manager_id: string;
  manager_name: string;
  manager_email: string | null;
  manager_phone: string | null;
  mess_id: string | null;
  mess_name: string | null;
  mess_status: string | null;
  members: number;
  still_manager: boolean;
  assigned_name: string | null;
  messages: Msg[];
};
type Manager = { user_id: string; name: string; email: string | null; mess_name: string; conversation_id: string | null };
type Search = { c?: string; q?: string; filter?: string; new?: string; mq?: string };

function href(s: Search) {
  const p = new URLSearchParams(Object.entries(s).filter(([, v]) => v) as [string, string][]);
  const qs = p.toString();
  return qs ? `/messages?${qs}` : "/messages";
}

async function NewConversation({ mq, base }: { mq?: string; base: Search }) {
  const sb = await supabase();
  const { data } = await sb.rpc("admin_find_managers", { p_q: mq?.trim() || null });
  const rows = (data ?? []) as Manager[];
  return (
    <div className="border-b border-line bg-primary-soft/40 p-4">
      <div className="mb-2 flex items-center justify-between">
        <p className="text-sm font-semibold">কোন Manager-কে লিখবেন?</p>
        <Link href={href(base)} className="text-xs text-muted hover:text-ink">
          বন্ধ ✕
        </Link>
      </div>
      <form className="flex gap-2">
        {Object.entries({ ...base, new: "1" }).map(([k, v]) => (v ? <input key={k} type="hidden" name={k} value={v} /> : null))}
        <input
          name="mq"
          defaultValue={mq}
          placeholder="নাম, email বা mess"
          className="min-w-0 flex-1 rounded-lg border border-line bg-white px-3 py-2 text-sm outline-none focus:border-primary"
        />
        <button className="rounded-lg bg-primary px-3 py-2 text-sm font-semibold text-white">খুঁজুন</button>
      </form>
      <ul className="mt-2 max-h-64 divide-y divide-line overflow-y-auto">
        {rows.length === 0 && <li className="py-3 text-center text-sm text-muted">কোনো Manager পাওয়া যায়নি</li>}
        {rows.map((m) => (
          <li key={m.user_id} className="flex items-center justify-between gap-2 py-2">
            <div className="min-w-0">
              <p className="truncate text-sm font-medium">{m.name}</p>
              <p className="truncate text-xs text-muted">{m.mess_name}</p>
            </div>
            <StartButton manager={m.user_id} existing={!!m.conversation_id} />
          </li>
        ))}
      </ul>
    </div>
  );
}

function ThreadView({ t, unread }: { t: Thread; unread: number }) {
  const lastAdmin = [...t.messages].reverse().find((m) => m.is_admin);
  return (
    <>
      <MarkRead conversation={t.id} unread={unread} />
      <div className="flex items-center gap-3 border-b border-line px-5 py-3">
        <div className="grid size-10 place-items-center rounded-full bg-primary font-semibold text-white">{initial(t.manager_name || "?")}</div>
        <div className="min-w-0 flex-1">
          <p className="truncate font-bold">{t.manager_name}</p>
          <p className="truncate text-xs text-muted">
            {t.mess_id ? (
              <Link href={`/messes/${t.mess_id}`} className="text-primary">
                {t.mess_name}
              </Link>
            ) : (
              "Mess নেই"
            )}
            {` · ${bnNum(t.members)} জন member`}
            {t.manager_phone && ` · ${t.manager_phone}`}
            {t.manager_email && ` · ${t.manager_email}`}
          </p>
        </div>
        {t.mess_status && t.mess_status !== "active" && (
          <Badge tone={messStatusTone[t.mess_status]}>{messStatusLabel[t.mess_status]}</Badge>
        )}
        {t.assigned_name && <span className="hidden text-xs text-muted lg:inline">দায়িত্বে {t.assigned_name}</span>}
      </div>
      <ThreadScroller count={t.messages.length}>
        {t.messages.length === 0 && <p className="py-10 text-center text-sm text-muted">এখনো কোনো message নেই। প্রথম message লিখুন।</p>}
        {t.messages.map((m) => (
          <div key={m.id} className={`flex ${m.is_admin ? "justify-end" : "justify-start"}`}>
            <div
              className={`max-w-[70%] rounded-2xl px-4 py-2.5 text-sm ${
                m.is_admin ? "rounded-br-md bg-primary text-white" : "rounded-bl-md bg-white ring-1 ring-line"
              }`}
            >
              {m.is_admin && <p className="mb-0.5 text-xs text-white/75">{m.sender_name ?? "Admin"}</p>}
              {m.body && <p className="whitespace-pre-wrap">{m.body}</p>}
              {m.image_url && (
                <a href={m.image_url} target="_blank" rel="noreferrer" className="block underline">
                  ছবি দেখুন
                </a>
              )}
              <p className={`mt-1 text-right text-[11px] ${m.is_admin ? "text-white/70" : "text-muted"}`}>
                {bnDateTime(m.created_at)}
                {m.id === lastAdmin?.id && (m.seen_at ? " · দেখেছেন" : " · এখনো দেখেননি")}
              </p>
            </div>
          </div>
        ))}
      </ThreadScroller>
      <Composer
        conversation={t.id}
        disabledNote={t.still_manager ? undefined : "উনি এখন আর এই mess-এর Manager নন। Message গেলেও উনি app থেকে উত্তর দিতে পারবেন না।"}
      />
    </>
  );
}

async function Content({ searchParams }: { searchParams: Promise<Search> }) {
  const admin = await requireAdmin();
  if (!can(admin, "manager_messages")) return <NoAccess />;
  const s = await searchParams;
  const filter = ["unread", "mine"].includes(s.filter ?? "") ? s.filter : undefined;
  const sb = await supabase();
  const { data, error } = await sb.rpc("admin_list_conversations", {
    p_q: s.q?.trim() || null,
    p_filter: filter ?? null,
    p_limit: 100,
    p_offset: 0,
  });
  const convs = (data ?? []) as Conv[];
  const current = s.c && /^[0-9a-f-]{36}$/i.test(s.c) ? s.c : null;
  const thread = current ? ((await sb.rpc("admin_conversation", { p_conversation: current })).data as Thread | null) : null;
  const unread = convs.find((c) => c.id === current)?.unread_for_admin ?? 0;
  const base: Search = { q: s.q, filter, c: current ?? undefined };

  return (
    <>
      <AutoRefresh />
      <Card className="grid h-[calc(100vh-10rem)] min-h-[520px] overflow-hidden lg:grid-cols-[360px_1fr]">
        <div className="flex min-h-0 flex-col border-r border-line">
          <div className="space-y-3 border-b border-line p-4">
            <div className="flex items-center justify-between gap-2">
              <Tabs
                active={filter ?? "all"}
                items={[
                  { key: "all", label: "সব", href: href({ q: s.q, c: base.c }) },
                  { key: "unread", label: "না পড়া", href: href({ q: s.q, c: base.c, filter: "unread" }) },
                  { key: "mine", label: "আমার", href: href({ q: s.q, c: base.c, filter: "mine" }) },
                ]}
              />
              <Link href={href({ ...base, new: "1" })} className="rounded-lg bg-primary px-3 py-1.5 text-sm font-semibold text-white hover:bg-primary-dark">
                + নতুন
              </Link>
            </div>
            <form>
              {Object.entries({ filter, c: base.c }).map(([k, v]) => (v ? <input key={k} type="hidden" name={k} value={v} /> : null))}
              <input
                name="q"
                defaultValue={s.q}
                placeholder="Manager বা mess খুঁজুন"
                className="w-full rounded-lg border border-line px-3 py-2 text-sm outline-none focus:border-primary"
              />
            </form>
          </div>
          {s.new && <NewConversation mq={s.mq} base={base} />}
          <ul className="flex-1 divide-y divide-line overflow-y-auto">
            {error && <Empty>তালিকা আনা যায়নি</Empty>}
            {!error && convs.length === 0 && <Empty>{filter === "unread" ? "সব message পড়া হয়েছে 🎉" : "কোনো কথোপকথন নেই"}</Empty>}
            {convs.map((c) => (
              <li key={c.id}>
                <Link
                  href={href({ q: s.q, filter, c: c.id })}
                  scroll={false}
                  className={`flex gap-3 px-4 py-3 hover:bg-ground ${c.id === current ? "bg-primary-soft" : ""}`}
                >
                  <div className="grid size-10 shrink-0 place-items-center rounded-full bg-primary-soft font-semibold text-primary">
                    {initial(c.manager_name || "?")}
                  </div>
                  <div className="min-w-0 flex-1">
                    <div className="flex items-baseline justify-between gap-2">
                      <p className={`truncate ${c.unread_for_admin > 0 ? "font-bold" : "font-medium"}`}>{c.manager_name}</p>
                      <span className="shrink-0 text-[11px] text-muted">{c.last_message_at ? bnAgo(c.last_message_at) : ""}</span>
                    </div>
                    <p className="truncate text-xs text-muted">{c.mess_name ?? "Mess নেই"}</p>
                    <div className="mt-0.5 flex items-center gap-2">
                      <p className={`flex-1 truncate text-sm ${c.unread_for_admin > 0 ? "text-ink" : "text-muted"}`}>
                        {c.last_body ? `${c.last_is_admin ? "আপনারা: " : ""}${c.last_body}` : "এখনো message নেই"}
                      </p>
                      {c.unread_for_admin > 0 && (
                        <span className="grid min-w-5 place-items-center rounded-full bg-primary px-1.5 text-[11px] font-bold text-white">
                          {bnNum(c.unread_for_admin)}
                        </span>
                      )}
                    </div>
                  </div>
                </Link>
              </li>
            ))}
          </ul>
        </div>
        <div className="flex min-h-0 flex-col">
          {thread ? (
            <ThreadView t={thread} unread={unread} />
          ) : (
            <div className="grid flex-1 place-items-center p-10 text-center text-muted">
              <div>
                <p className="text-4xl">☏</p>
                <p className="mt-2">বাঁ দিক থেকে একটা কথোপকথন বেছে নিন</p>
                <p className="text-sm">অথবা “+ নতুন” দিয়ে যেকোনো Manager-কে লিখুন</p>
              </div>
            </div>
          )}
        </div>
      </Card>
    </>
  );
}

export default function MessagesPage({ searchParams }: PageProps<"/messages">) {
  return (
    <>
      <PageHeader title="Manager-দের message" sub="Mess manager-দের সাথে সরাসরি কথা। Message পাঠালে manager app-এ notification পায়।" />
      <Suspense fallback={<Skeleton />}>
        <Content searchParams={searchParams as Promise<Search>} />
      </Suspense>
    </>
  );
}
