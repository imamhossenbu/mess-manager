"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { getAdmin } from "@/lib/admin";
import { friendlyError, type ActionResult } from "@/lib/errors";
import { supabase } from "@/lib/supabase/server";

// Every action re-checks the caller: the database functions enforce permissions,
// and nothing here uses a secret key.

async function call(fn: string, args: Record<string, unknown>, paths: string[], message?: string): Promise<ActionResult> {
  if (!(await getAdmin())) return { ok: false, error: "আবার login করুন।" };
  const sb = await supabase();
  const { error } = await sb.rpc(fn, args);
  if (error) return { ok: false, error: friendlyError(error) };
  paths.forEach((p) => revalidatePath(p));
  return { ok: true, message };
}

export async function setMessStatus(mess: string, status: "active" | "blocked" | "closed", reason?: string) {
  const done = { active: "Mess আবার চালু হয়েছে", blocked: "Mess block করা হয়েছে", closed: "Mess বন্ধ করা হয়েছে" }[status];
  return call("admin_set_mess_status", { p_mess: mess, p_status: status, p_reason: reason ?? null },
    [`/messes/${mess}`, "/messes", "/"], done);
}

export async function resetInviteCode(mess: string) {
  return call("admin_reset_invite_code", { p_mess: mess }, [`/messes/${mess}`, "/messes"], "নতুন invite code তৈরি হয়েছে");
}

export async function setMemberRole(mess: string, user: string, role: "manager" | "member") {
  return call("admin_set_member_role", { p_mess: mess, p_user: user, p_role: role }, [`/messes/${mess}`],
    role === "manager" ? "Manager বানানো হয়েছে" : "Member করা হয়েছে");
}

export async function setUserBlocked(user: string, blocked: boolean, reason?: string) {
  return call("admin_set_user_blocked", { p_user: user, p_blocked: blocked, p_reason: reason ?? null }, ["/users"],
    blocked ? "User block করা হয়েছে, সব device থেকে বের করে দেওয়া হয়েছে" : "User আবার চালু হয়েছে");
}

export async function logoutEverywhere(user: string) {
  return call("admin_logout_everywhere", { p_user: user }, ["/users"], "সব device থেকে logout করানো হয়েছে");
}

/** Sends the normal "forgot password" code email to the user. */
export async function sendPasswordReset(user: string, email: string): Promise<ActionResult> {
  const admin = await getAdmin();
  if (!admin?.permissions.includes("suspend")) return { ok: false, error: "এই কাজের অনুমতি আপনার নেই।" };
  const sb = await supabase();
  const { error } = await sb.auth.resetPasswordForEmail(email);
  if (error) return { ok: false, error: friendlyError(error) };
  await sb.rpc("admin_note_action", { p_action: "user.password_reset", p_target_type: "user", p_target_id: user, p_detail: {} });
  return { ok: true, message: `${email}-এ password reset-এর code পাঠানো হয়েছে` };
}

// ---------- reports ----------
export async function handleReport(report: string, status: "open" | "resolved" | "dismissed", removeMessage: boolean, note?: string) {
  const done = removeMessage
    ? "Message মুছে দেওয়া হয়েছে, report সমাধান হয়েছে"
    : { open: "Report আবার খোলা হয়েছে", resolved: "সমাধান হয়েছে বলে রাখা হলো", dismissed: "Report বাতিল করা হয়েছে" }[status];
  return call("admin_handle_report", { p_report: report, p_status: status, p_note: note ?? null, p_remove_message: removeMessage },
    ["/reports", "/"], done);
}

// ---------- tickets ----------
export async function replyTicket(ticket: string, body: string, internal: boolean, close: boolean) {
  return call("admin_reply_ticket", { p_ticket: ticket, p_body: body, p_internal: internal, p_close: close },
    [`/tickets/${ticket}`, "/tickets", "/"],
    internal ? "Note রাখা হয়েছে" : close ? "উত্তর পাঠানো হয়েছে, ticket বন্ধ" : "উত্তর পাঠানো হয়েছে, user notification পাবে");
}

export async function setTicketStatus(ticket: string, status: "open" | "answered" | "closed") {
  return call("admin_set_ticket_status", { p_ticket: ticket, p_status: status }, [`/tickets/${ticket}`, "/tickets", "/"],
    status === "closed" ? "Ticket বন্ধ করা হয়েছে" : "Ticket আবার খোলা হয়েছে");
}

export async function assignTicket(ticket: string, admin: string | null) {
  return call("admin_assign_ticket", { p_ticket: ticket, p_admin: admin }, [`/tickets/${ticket}`, "/tickets"],
    admin ? "দায়িত্ব দেওয়া হয়েছে" : "কারও দায়িত্বে নেই এখন");
}

// ---------- manager messages ----------
export async function sendManagerMessage(conversation: string, body: string) {
  return call("admin_send_manager_message", { p_conversation: conversation, p_body: body }, ["/messages"]);
}

export async function markConversationRead(conversation: string) {
  return call("mark_admin_conversation_read", { p_conversation: conversation }, ["/messages"]);
}

/** Opens (or reuses) the conversation with a manager and goes to it. */
export async function startConversation(manager: string): Promise<ActionResult> {
  if (!(await getAdmin())) return { ok: false, error: "আবার login করুন।" };
  const sb = await supabase();
  const { data, error } = await sb.rpc("admin_start_conversation", { p_manager: manager });
  if (error) return { ok: false, error: friendlyError(error) };
  revalidatePath("/messages");
  redirect(`/messages?c=${data}`);
}

// ---------- broadcast ----------
export type Audience = "all" | "managers" | "messes";

export async function broadcastAudience(target: Audience, messIds: string[]): Promise<number | null> {
  if (!(await getAdmin())) return null;
  const sb = await supabase();
  const { data, error } = await sb.rpc("admin_broadcast_audience", { p_target: target, p_mess_ids: messIds });
  return error ? null : (data as number);
}

export async function pickMesses(q: string): Promise<{ id: string; name: string; members: number }[]> {
  if (!(await getAdmin())) return [];
  const sb = await supabase();
  const { data } = await sb.rpc("admin_pick_messes", { p_q: q.trim() || null });
  return (data ?? []) as { id: string; name: string; members: number }[];
}

export async function sendBroadcast(title: string, body: string, target: Audience, messIds: string[], scheduledAt: string | null) {
  return call("admin_send_broadcast",
    { p_title: title, p_body: body, p_target: target, p_mess_ids: messIds, p_scheduled_at: scheduledAt },
    ["/broadcast"], scheduledAt ? "সময়মতো পাঠানো হবে" : "পাঠানো হয়েছে");
}

export async function cancelBroadcast(id: string) {
  return call("admin_cancel_broadcast", { p_id: id }, ["/broadcast"], "বাতিল করা হয়েছে");
}

// ---------- app control ----------
export type AppConfigInput = {
  latest_version: string;
  min_version: string;
  soft_update: boolean;
  maintenance: boolean;
  maintenance_message: string;
  maintenance_until: string | null;
  feature_flags: Record<string, boolean>;
  privacy_url: string;
  terms_url: string;
  support_email: string;
};

export async function saveAppConfig(c: AppConfigInput) {
  return call("admin_update_app_config", {
    p_latest_version: c.latest_version.trim(),
    p_min_version: c.min_version.trim(),
    p_soft_update: c.soft_update,
    p_maintenance: c.maintenance,
    p_maintenance_message: c.maintenance_message,
    p_maintenance_until: c.maintenance_until,
    p_feature_flags: c.feature_flags,
    p_privacy_url: c.privacy_url,
    p_terms_url: c.terms_url,
    p_support_email: c.support_email,
  }, ["/app-control"], "Save হয়েছে। App খোলা বা সামনে আনার সময় নতুন setting পাবে।");
}

// ---------- admin team & roles ----------
export async function inviteAdmin(email: string, role: string): Promise<ActionResult> {
  if (!(await getAdmin())) return { ok: false, error: "আবার login করুন।" };
  const sb = await supabase();
  const { data, error } = await sb.rpc("admin_invite", { p_email: email, p_role: role });
  if (error) return { ok: false, error: friendlyError(error) };
  revalidatePath("/team");
  return {
    ok: true,
    message: data === "added"
      ? "Admin টিমে যোগ হয়েছে। এখনই admin panel-এ login করতে পারবেন।"
      : "Invite রাখা হয়েছে। ওই email দিয়ে app-এ account খুলে admin panel-এ login করলেই admin হবেন (৭ দিনের মধ্যে)।",
  };
}

export async function cancelInvite(id: string) {
  return call("admin_cancel_invite", { p_id: id }, ["/team"], "Invite বাতিল হয়েছে");
}

export async function setAdminRole(user: string, role: string) {
  return call("admin_set_admin_role", { p_user: user, p_role: role }, ["/team"], "Role বদলানো হয়েছে");
}

export async function setAdminDisabled(user: string, disabled: boolean) {
  return call("admin_set_admin_disabled", { p_user: user, p_disabled: disabled }, ["/team"],
    disabled ? "Admin access বন্ধ করা হয়েছে" : "Admin access আবার চালু হয়েছে");
}

export async function removeAdmin(user: string) {
  return call("admin_remove", { p_user: user }, ["/team"], "Admin টিম থেকে সরানো হয়েছে");
}

export async function saveRole(id: string | null, name: string, description: string, permissions: string[]) {
  return call("admin_save_role", { p_id: id, p_name: name, p_description: description, p_permissions: permissions },
    ["/team"], id ? "Role save হয়েছে" : "নতুন role তৈরি হয়েছে");
}

export async function deleteRole(id: string) {
  return call("admin_delete_role", { p_id: id }, ["/team"], "Role মুছে ফেলা হয়েছে");
}
