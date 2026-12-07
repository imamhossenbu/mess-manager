import { bnNum, messStatusLabel, roleLabel } from "@/lib/format";

export type AuditRow = {
  id: number;
  created_at: string;
  admin_id: string | null;
  admin_name: string | null;
  action: string;
  target_type: string | null;
  target_id: string | null;
  target_label: string | null;
  detail: Record<string, unknown>;
  total: number;
};

export type AuditFilter = { admin?: string; kind?: string; from?: string; to?: string; q?: string };

/** Kinds of action, by the prefix before the dot. */
export const auditKinds: Record<string, string> = {
  mess: "Mess",
  user: "User",
  report: "Report",
  ticket: "Support ticket",
  manager_message: "Manager message",
  broadcast: "Notification",
  app: "App control",
  admin: "Admin টিম",
  audit: "Activity log",
};

const actionLabel: Record<string, string> = {
  "mess.status": "Mess-এর অবস্থা বদলেছেন",
  "mess.invite_reset": "নতুন invite code দিয়েছেন",
  "mess.member_role": "Member-এর role বদলেছেন",
  "user.block": "User block করেছেন",
  "user.unblock": "User unblock করেছেন",
  "user.logout_all": "সব device থেকে logout করিয়েছেন",
  "user.password_reset": "Password reset code পাঠিয়েছেন",
  "report.resolved": "Report সমাধান করেছেন",
  "report.dismissed": "Report বাতিল করেছেন",
  "report.open": "Report আবার খুলেছেন",
  "ticket.reply": "Ticket-এ উত্তর দিয়েছেন",
  "ticket.note": "Ticket-এ team note রেখেছেন",
  "ticket.status": "Ticket-এর অবস্থা বদলেছেন",
  "ticket.assign": "Ticket-এর দায়িত্ব দিয়েছেন",
  "manager_message.send": "Manager-কে message পাঠিয়েছেন",
  "broadcast.send": "Notification পাঠিয়েছেন",
  "broadcast.schedule": "Notification schedule করেছেন",
  "broadcast.cancel": "Schedule করা notification বাতিল করেছেন",
  "app.config": "App setting বদলেছেন",
  "app.maintenance_on": "Maintenance চালু করেছেন",
  "app.maintenance_off": "Maintenance বন্ধ করেছেন",
  "admin.add": "Admin যোগ করেছেন",
  "admin.invite": "Admin হওয়ার invite পাঠিয়েছেন",
  "admin.invite_cancel": "Invite বাতিল করেছেন",
  "admin.invite_accept": "Invite গ্রহণ করে admin হয়েছেন",
  "admin.role_change": "Admin-এর role বদলেছেন",
  "admin.disable": "Admin access বন্ধ করেছেন",
  "admin.enable": "Admin access চালু করেছেন",
  "admin.remove": "Admin টিম থেকে সরিয়েছেন",
  "admin.role_create": "নতুন role বানিয়েছেন",
  "admin.role_update": "Role-এর অনুমতি বদলেছেন",
  "admin.role_delete": "Role মুছেছেন",
  "audit.export": "Activity log download করেছেন",
};

export const describeAction = (a: string) => actionLabel[a] ?? a;

const ticketStatusText: Record<string, string> = { open: "খোলা", answered: "উত্তর দেওয়া", closed: "বন্ধ" };
const audienceText: Record<string, string> = { all: "সবাই", managers: "সব Manager", messes: "নির্দিষ্ট mess" };

/** One line of extra facts from the detail json. */
export function describeDetail(r: AuditRow): string {
  const d = r.detail ?? {};
  const s = (k: string) => (d[k] == null || d[k] === "" ? null : String(d[k]));
  const parts: (string | null)[] = [];
  switch (r.action) {
    case "mess.status":
      parts.push(`${messStatusLabel[s("from") ?? ""] ?? s("from")} → ${messStatusLabel[s("to") ?? ""] ?? s("to")}`);
      break;
    case "mess.member_role":
      parts.push(`${roleLabel[s("from") ?? ""] ?? s("from")} → ${roleLabel[s("to") ?? ""] ?? s("to")}`);
      break;
    case "ticket.status":
      parts.push(`${ticketStatusText[s("from") ?? ""] ?? s("from")} → ${ticketStatusText[s("to") ?? ""] ?? s("to")}`);
      break;
    case "ticket.reply":
      if (d.closed) parts.push("উত্তর দিয়ে বন্ধ");
      break;
    case "report.resolved":
      if (d.removed_message) parts.push("message মুছে দেওয়া হয়েছে");
      break;
    case "broadcast.send":
    case "broadcast.schedule":
      parts.push(audienceText[s("target") ?? ""] ?? null);
      break;
  }
  if (r.action === "admin.role_change") parts.push(`${s("from")} → ${s("to")}`);
  if (["admin.add", "admin.invite"].includes(r.action)) parts.push([s("email"), s("role")].filter(Boolean).join(" · "));
  if (r.action.startsWith("admin.role_")) parts.push(s("name"));
  if (r.action.startsWith("app.")) {
    for (const [k, v] of Object.entries(d)) {
      if (Array.isArray(v)) parts.push(`${k.replace("flag:", "")}: ${String(v[0])} → ${String(v[1])}`);
      else if (k === "links") parts.push("link / email");
      else if (k === "maintenance_text") parts.push("maintenance-এর লেখা বা সময়");
    }
  }
  if (r.action === "audit.export") parts.push(`${bnNum(Number(d.rows ?? 0))}টি সারি`);
  if (s("reason")) parts.push(`কারণ: ${s("reason")}`);
  if (s("note")) parts.push(`Note: ${s("note")}`);
  return parts.filter(Boolean).join(" · ");
}

/** Where the target lives in the panel, if anywhere. */
export function targetHref(r: AuditRow): string | null {
  if (!r.target_id) return null;
  switch (r.target_type) {
    case "mess":
      return `/messes/${r.target_id}`;
    case "user":
      return `/users?u=${r.target_id}&q=${encodeURIComponent(r.target_label ?? "")}`;
    case "ticket":
      return `/tickets/${r.target_id}`;
    case "conversation":
      return `/messages?c=${r.target_id}`;
    case "broadcast":
      return "/broadcast";
    case "report":
      return "/reports?status=all";
    case "admin":
    case "role":
    case "invite":
      return "/team";
    default:
      return null;
  }
}

/** RPC arguments for a filter from the URL. */
export function auditArgs(f: AuditFilter) {
  const date = (v?: string) => (v && /^\d{4}-\d{2}-\d{2}$/.test(v) ? v : null);
  return {
    p_admin: f.admin && /^[0-9a-f-]{36}$/i.test(f.admin) ? f.admin : null,
    p_kind: f.kind && f.kind in auditKinds ? f.kind : null,
    p_from: date(f.from),
    p_to: date(f.to),
    p_q: f.q?.trim() || null,
  };
}

/** What was touched, in words (falls back to what the log row itself remembers). */
export function targetText(r: AuditRow): string | null {
  if (r.target_label) return r.target_label;
  if (r.target_type === "invite") return r.target_id;
  if (r.target_type === "role" && typeof r.detail?.name === "string") return r.detail.name;
  return null;
}
