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
