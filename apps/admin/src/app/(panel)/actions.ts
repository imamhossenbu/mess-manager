"use server";

import { revalidatePath } from "next/cache";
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
