import { redirect } from "next/navigation";
import { cache } from "react";
import { supabase } from "./supabase/server";

export type Permission =
  | "view_data"
  | "tickets"
  | "reports"
  | "suspend"
  | "broadcast"
  | "app_control"
  | "approve_deletion"
  | "audit_log"
  | "manage_admins"
  | "manager_messages";

export type Admin = {
  user_id: string;
  name: string;
  email: string;
  role: string;
  is_super: boolean;
  permissions: Permission[];
};

/** The signed-in admin, or null (not signed in, not an admin, or disabled). One lookup per request. */
export const getAdmin = cache(async (): Promise<Admin | null> => {
  const sb = await supabase();
  const { data, error } = await sb.rpc("admin_me");
  if (error || !data) return null;
  return data as Admin;
});

/** For pages: the admin, or a redirect to the login page. */
export async function requireAdmin(): Promise<Admin> {
  const admin = await getAdmin();
  if (!admin) redirect("/login?e=not_admin");
  return admin;
}

export const can = (admin: Admin | null, p: Permission) => Boolean(admin?.permissions.includes(p));

/** What each permission lets a role do (same keys as public.admin_permission_keys()). */
export const permissionInfo: Record<Permission, { label: string; hint: string }> = {
  view_data: { label: "দেখা", hint: "Dashboard, সব mess, user আর তাদের হিসাব" },
  tickets: { label: "Support ticket", hint: "Ticket পড়া ও উত্তর দেওয়া" },
  reports: { label: "Report", hint: "Report দেখা, সমাধান, message মোছা" },
  suspend: { label: "Block করা", hint: "User / mess block, logout, password reset" },
  broadcast: { label: "Notification পাঠানো", hint: "সবাইকে বা বাছাই করা mess-এ push" },
  app_control: { label: "App control", hint: "Maintenance, version, feature চালু/বন্ধ" },
  approve_deletion: { label: "Account মোছা অনুমোদন", hint: "মোছার request দেখা (screen পরে আসবে)" },
  audit_log: { label: "Activity log", hint: "Admin-দের কাজের তালিকা ও CSV" },
  manage_admins: { label: "Admin টিম সামলানো", hint: "Admin যোগ/বাদ, role তৈরি (নিজের চেয়ে বেশি দেওয়া যায় না)" },
  manager_messages: { label: "Manager message", hint: "Manager-দের সাথে সরাসরি কথা" },
};
export const allPermissions = Object.keys(permissionInfo) as Permission[];
