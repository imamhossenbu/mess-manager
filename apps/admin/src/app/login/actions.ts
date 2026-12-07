"use server";

import { redirect } from "next/navigation";
import { friendlyError } from "@/lib/errors";
import { supabase } from "@/lib/supabase/server";

export type LoginState = { error?: string; email?: string };

export async function signIn(_prev: LoginState, form: FormData): Promise<LoginState> {
  const email = String(form.get("email") ?? "").trim().toLowerCase();
  const password = String(form.get("password") ?? "");
  if (!email || !password) return { error: "Email আর password দুটোই লিখুন।", email };

  const sb = await supabase();
  const { error } = await sb.auth.signInWithPassword({ email, password });
  if (error) return { error: friendlyError(error), email };

  let { data: me } = await sb.rpc("admin_me");
  if (!me) {
    // invited by email before the account existed: the invite becomes access now
    const { data: accepted } = await sb.rpc("accept_admin_invite");
    if (accepted) ({ data: me } = await sb.rpc("admin_me"));
  }
  if (!me) {
    await sb.auth.signOut();
    return { error: "এই account-এর admin panel-এ ঢোকার অনুমতি নেই।", email };
  }
  redirect("/");
}

export async function signOut() {
  const sb = await supabase();
  await sb.auth.signOut();
  redirect("/login");
}
