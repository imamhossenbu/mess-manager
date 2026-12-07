import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { ActionButton } from "@/components/action-button";
import { Badge, Card, initial, NoAccess, Skeleton } from "@/components/ui";
import { can, requireAdmin } from "@/lib/admin";
import { bnAgo, bnDate, bnDateTime } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";
import { ticketCategory, ticketNo, ticketStatus, type TicketStatus } from "@/lib/tickets";
import { setTicketStatus } from "../../actions";
import { AssignSelect, ReplyForm } from "./ticket-tools";

export const metadata: Metadata = { title: "Ticket" };

type Message = {
  id: string;
  body: string | null;
  image_url: string | null;
  is_admin: boolean;
  is_internal: boolean;
  created_at: string;
  sender_name: string | null;
};
type Ticket = {
  id: string;
  number: number;
  subject: string;
  category: string;
  status: TicketStatus;
  app_version: string | null;
  device: string | null;
  created_at: string;
  closed_at: string | null;
  user_id: string;
  user_name: string;
  user_email: string | null;
  user_phone: string | null;
  mess_id: string | null;
  mess_name: string | null;
  assigned_to: string | null;
  messages: Message[];
  other_tickets: { id: string; number: number; subject: string; status: TicketStatus; created_at: string }[];
};

function Bubble({ m, userName }: { m: Message; userName: string }) {
  if (m.is_internal) {
    return (
      <div className="mx-auto w-full max-w-xl rounded-xl border border-dashed border-amber/40 bg-amber-soft px-4 py-3 text-sm">
        <p className="mb-1 text-xs font-semibold text-amber">
          Team note · {m.sender_name ?? "Admin"} · {bnDateTime(m.created_at)}
        </p>
        <p className="whitespace-pre-wrap">{m.body}</p>
      </div>
    );
  }
  return (
    <div className={`flex ${m.is_admin ? "justify-end" : "justify-start"}`}>
      <div className={`max-w-[75%] rounded-2xl px-4 py-3 text-sm ${m.is_admin ? "rounded-br-md bg-primary text-white" : "rounded-bl-md bg-white ring-1 ring-line"}`}>
        <p className={`mb-1 text-xs ${m.is_admin ? "text-white/75" : "text-muted"}`}>
          {m.is_admin ? `${m.sender_name ?? "Admin"} (Support)` : userName} · {bnDateTime(m.created_at)}
        </p>
        {m.body && <p className="whitespace-pre-wrap">{m.body}</p>}
        {m.image_url && (
          <a href={m.image_url} target="_blank" rel="noreferrer" className="mt-2 block underline">
            ছবি দেখুন
          </a>
        )}
      </div>
    </div>
  );
}

async function Content({ params }: { params: Promise<{ id: string }> }) {
  const admin = await requireAdmin();
  if (!can(admin, "tickets")) return <NoAccess />;
  const { id } = await params;
  if (!/^[0-9a-f-]{36}$/i.test(id)) notFound();
  const sb = await supabase();
  const [{ data }, { data: admins }] = await Promise.all([
    sb.rpc("admin_ticket", { p_ticket: id }),
    sb.rpc("admin_ticket_admins"),
  ]);
  const t = data as Ticket | null;
  if (!t) notFound();
  const st = ticketStatus[t.status];

  return (
    <>
      <Link href="/tickets" className="text-sm font-medium text-primary">
        ← সব ticket
      </Link>
      <div className="mb-6 mt-2 flex flex-wrap items-center gap-3">
        <h1 className="text-2xl font-bold">
          <span className="text-muted">{ticketNo(t.number)}</span> {t.subject}
        </h1>
        <Badge tone={st.tone}>{st.text}</Badge>
        <Badge>{ticketCategory[t.category]}</Badge>
      </div>

      <div className="grid gap-6 xl:grid-cols-[1fr_320px]">
        <div className="space-y-4">
          <Card className="space-y-3 bg-ground/60 p-5">
            {t.messages.map((m) => (
              <Bubble key={m.id} m={m} userName={t.user_name} />
            ))}
          </Card>
          <ReplyForm ticket={t.id} closed={t.status === "closed"} />
        </div>

        <div className="space-y-4">
          <Card className="p-5">
            <div className="flex items-center gap-3">
              <div className="grid size-11 place-items-center rounded-full bg-primary text-lg font-semibold text-white">
                {initial(t.user_name || "?")}
              </div>
              <div className="min-w-0">
                <Link href={`/users?q=${encodeURIComponent(t.user_email ?? t.user_name)}&u=${t.user_id}`} className="block truncate font-bold hover:text-primary">
                  {t.user_name}
                </Link>
                <p className="truncate text-sm text-muted">{t.user_email}</p>
              </div>
            </div>
            <dl className="mt-4 space-y-2.5 text-sm">
              {[
                ["Phone", t.user_phone ?? "—"],
                ["Mess", t.mess_id ? <Link key="m" href={`/messes/${t.mess_id}`} className="text-primary">{t.mess_name}</Link> : "—"],
                ["App", t.app_version ?? "—"],
                ["Device", t.device ?? "—"],
                ["খোলা হয়েছে", bnDate(t.created_at)],
                ...(t.closed_at ? [["বন্ধ হয়েছে", bnAgo(t.closed_at)]] : []),
              ].map(([k, v]) => (
                <div key={String(k)} className="flex justify-between gap-4">
                  <dt className="text-muted">{k}</dt>
                  <dd className="text-right font-medium">{v}</dd>
                </div>
              ))}
            </dl>
          </Card>

          <Card className="space-y-3 p-5">
            <p className="text-sm font-semibold">কার দায়িত্বে</p>
            <AssignSelect ticket={t.id} current={t.assigned_to} admins={(admins ?? []) as { user_id: string; name: string }[]} />
            <div className="border-t border-line pt-3">
              {t.status === "closed" ? (
                <ActionButton label="আবার খুলুন" action={setTicketStatus.bind(null, t.id, "open")} />
              ) : (
                <ActionButton
                  label="Ticket বন্ধ করুন"
                  confirm="Ticket বন্ধ করবেন?"
                  detail="User এই ticket-এ আর লিখতে পারবে না। দরকার হলে পরে আবার খোলা যাবে।"
                  action={setTicketStatus.bind(null, t.id, "closed")}
                />
              )}
            </div>
          </Card>

          {t.other_tickets.length > 0 && (
            <Card className="p-5">
              <p className="mb-2 text-sm font-semibold">এই user-এর আরও ticket</p>
              <ul className="space-y-2 text-sm">
                {t.other_tickets.map((o) => (
                  <li key={o.id}>
                    <Link href={`/tickets/${o.id}`} className="flex justify-between gap-2 hover:text-primary">
                      <span className="truncate">
                        {ticketNo(o.number)} {o.subject}
                      </span>
                      <span className="shrink-0 text-xs text-muted">{ticketStatus[o.status].text}</span>
                    </Link>
                  </li>
                ))}
              </ul>
            </Card>
          )}
        </div>
      </div>
    </>
  );
}

export default function TicketPage({ params }: PageProps<"/tickets/[id]">) {
  return (
    <Suspense fallback={<Skeleton />}>
      <Content params={params} />
    </Suspense>
  );
}
