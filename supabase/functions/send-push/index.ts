// send-push: turns new `notifications` rows and chat messages into FCM pushes.
//
// Called only by the database (public._push via pg_net) with header x-push-secret.
// Deploy with JWT verification off; the shared secret is the guard:
//   supabase functions deploy send-push --no-verify-jwt
//   supabase secrets set PUSH_SECRET=<same as vault push_secret> \
//     FIREBASE_SERVICE_ACCOUNT_B64="$(base64 < service-account.json)"
//
// Body: {"kind":"notifications","ids":[uuid...]} | {"kind":"chat","id":uuid}
import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

type Push = {
  userId: string;
  title: string;
  body: string;
  data: Record<string, string>;
  tag?: string; // same tag replaces the earlier notification on Android
};

// notification type -> preference category (null = always sent)
const CATEGORY: Record<string, string | null> = {
  mention: "mention",
  notice: "notice",
  bazar: "bazar",
  deposit: "deposit",
  objection: "objection",
  comment: "comment",
  objection_resolved: "comment",
  duty: "duty",
  duty_swap: "duty",
  poll: "poll",
  ticket_reply: null,
  admin_message: null,
  broadcast: null,
};

const db = (): SupabaseClient =>
  createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_SECRET");
  if (!secret || req.headers.get("x-push-secret") !== secret) {
    return new Response("forbidden", { status: 403 });
  }
  let payload: { kind?: string; ids?: string[]; id?: string };
  try {
    payload = await req.json();
  } catch {
    return new Response("bad json", { status: 400 });
  }
  const sb = db();
  let stage = "load";
  try {
    const pushes = payload.kind === "chat" && payload.id
      ? await chatPushes(sb, payload.id)
      : payload.kind === "notifications" && Array.isArray(payload.ids)
      ? await notificationPushes(sb, payload.ids.slice(0, 500))
      : [];
    stage = "deliver";
    const sent = await deliver(sb, pushes);
    stage = "stamp";
    if (payload.kind === "notifications" && payload.ids?.length) {
      await sb.from("notifications").update({ pushed_at: new Date().toISOString() }).in("id", payload.ids);
    }
    return Response.json({ pushes: pushes.length, sent });
  } catch (e) {
    // the reply lands in net._http_response: name the stage, never echo key material
    console.error("send-push failed at", stage, e);
    return Response.json({ error: stage, name: (e as Error)?.name ?? "Error" }, { status: 500 });
  }
});

/** The service account JSON, from FIREBASE_SERVICE_ACCOUNT_B64 (preferred) or FIREBASE_SERVICE_ACCOUNT. */
function serviceAccount(): { project_id: string; client_email: string; private_key: string } | null {
  const b64 = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_B64");
  const raw = b64 ? new TextDecoder().decode(Uint8Array.from(atob(b64.replace(/\s+/g, "")), (c) => c.charCodeAt(0)))
    : Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!raw) return null;
  try {
    return JSON.parse(raw);
  } catch {
    throw new Error("service account is not valid JSON");
  }
}

async function muted(sb: SupabaseClient, users: string[]): Promise<Map<string, Set<string>>> {
  const out = new Map<string, Set<string>>();
  if (!users.length) return out;
  const { data } = await sb.from("notification_prefs").select("user_id, muted").in("user_id", users);
  for (const r of data ?? []) out.set(r.user_id, new Set(r.muted as string[]));
  return out;
}

type TextRow = { title: string; body: string | null; title_en: string | null; body_en: string | null };

/** English pair only for locale 'en' with an English title; otherwise (or for broadcasts / old rows) Bangla. */
function pickText(row: TextRow, locale: string): { title: string; body: string } {
  if (locale === "en" && row.title_en != null) {
    return { title: row.title_en, body: row.body_en ?? row.body ?? "" };
  }
  return { title: row.title, body: row.body ?? "" };
}

/** user id -> 'bn' | 'en' in one query; missing profiles count as 'bn'. */
async function locales(sb: SupabaseClient, users: string[]): Promise<Map<string, string>> {
  const out = new Map<string, string>();
  if (!users.length) return out;
  const { data, error } = await sb.from("profiles").select("id, locale").in("id", users);
  if (error) console.error("locales lookup failed; falling back to bn", error.message);
  for (const r of data ?? []) out.set(r.id as string, r.locale === "en" ? "en" : "bn");
  return out;
}

async function notificationPushes(sb: SupabaseClient, ids: string[]): Promise<Push[]> {
  const { data, error } = await sb.from("notifications")
    .select("id, user_id, mess_id, type, title, body, title_en, body_en, data, read_at")
    .in("id", ids);
  if (error) throw new Error(`notifications select failed: ${error.message}`);
  const rows = (data ?? []).filter((r) => !r.read_at);
  const recipients = [...new Set(rows.map((r) => r.user_id as string))];
  const prefs = await muted(sb, recipients);
  const loc = await locales(sb, recipients);
  return rows
    .filter((r) => {
      const cat = CATEGORY[r.type] ?? null;
      return !cat || !prefs.get(r.user_id)?.has(cat);
    })
    .map((r) => ({
      userId: r.user_id,
      ...pickText(r, loc.get(r.user_id) ?? "bn"),
      data: {
        notification_id: r.id,
        type: r.type,
        mess_id: r.mess_id ?? "",
        ...Object.fromEntries(Object.entries(r.data ?? {}).map(([k, v]) => [k, String(v)])),
      },
    }));
}

async function chatPushes(sb: SupabaseClient, id: string): Promise<Push[]> {
  const { data: m } = await sb.from("chat_messages")
    .select("id, mess_id, sender_id, type, body, mention_all, deleted_at")
    .eq("id", id).maybeSingle();
  if (!m || m.type === "system" || m.mention_all || m.deleted_at) return [];

  const [{ data: members }, { data: mentions }, { data: sender }, { data: mess }] = await Promise.all([
    sb.from("mess_members").select("user_id").eq("mess_id", m.mess_id).is("left_at", null),
    sb.from("chat_mentions").select("user_id").eq("message_id", id),
    sb.from("profiles").select("full_name").eq("id", m.sender_id).maybeSingle(),
    sb.from("messes").select("name").eq("id", m.mess_id).maybeSingle(),
  ]);
  // mentioned people already get a "mention" notification
  const skip = new Set<string>([m.sender_id, ...(mentions ?? []).map((r) => r.user_id as string)]);
  const users = (members ?? []).map((r) => r.user_id as string).filter((u) => !skip.has(u));
  const prefs = await muted(sb, users);
  const loc = await locales(sb, users);
  const previewFor = (u: string) =>
    m.type === "voice"
      ? "🎤 Voice message"
      : m.type === "image"
      ? (loc.get(u) === "en" ? "📷 Photo" : "📷 ছবি")
      : (m.body ?? "");
  const whoFor = (u: string) => sender?.full_name ?? (loc.get(u) === "en" ? "Someone" : "কেউ");
  return users
    .filter((u) => !prefs.get(u)?.has("chat"))
    .map((u) => ({
      userId: u,
      title: mess?.name ?? "Chat",
      body: `${whoFor(u)}: ${previewFor(u)}`.slice(0, 200),
      data: { type: "chat", mess_id: m.mess_id, message_id: m.id },
      tag: `chat-${m.mess_id}`,
    }));
}

async function deliver(sb: SupabaseClient, pushes: Push[]): Promise<number> {
  if (!pushes.length) return 0;
  const sa = serviceAccount();
  if (!sa?.private_key) {
    console.warn("service account not set; skipping", pushes.length, "pushes");
    return 0;
  }
  const users = [...new Set(pushes.map((p) => p.userId))];
  const { data: tokens } = await sb.from("device_tokens").select("token, user_id, platform").in("user_id", users);
  if (!tokens?.length) return 0;

  const access = await googleToken(sa);
  const url = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;
  const dead: string[] = [];
  let sent = 0;
  const jobs = pushes.flatMap((p) =>
    tokens.filter((t) => t.user_id === p.userId).map((t) => ({ p, t }))
  );
  // small batches keep us well inside FCM rate limits
  for (let i = 0; i < jobs.length; i += 20) {
    await Promise.all(jobs.slice(i, i + 20).map(async ({ p, t }) => {
      const res = await fetch(url, {
        method: "POST",
        headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          message: {
            token: t.token,
            notification: { title: p.title, body: p.body },
            data: p.data,
            android: {
              priority: "high",
              notification: { tag: p.tag, channel_id: p.data.type === "chat" ? "chat" : "general" },
            },
            apns: { payload: { aps: { sound: "default", "thread-id": p.tag ?? p.data.type } } },
          },
        }),
      });
      if (res.ok) {
        sent++;
        return;
      }
      const err = await res.text();
      // only drop the token when FCM says the token itself is bad, not the payload
      if (res.status === 404 || err.includes("UNREGISTERED") || /registration token/i.test(err)) {
        dead.push(t.token);
      } else {
        console.error("fcm", res.status, err.slice(0, 300));
      }
    }));
  }
  if (dead.length) await sb.from("device_tokens").delete().in("token", dead);
  return sent;
}

// ---------- Google OAuth for the service account (cached per instance) ----------
let cached: { token: string; exp: number } | null = null;

async function googleToken(sa: { client_email: string; private_key: string }): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.exp - 60 > now) return cached.token;
  const enc = (o: unknown) => b64url(new TextEncoder().encode(JSON.stringify(o)));
  const unsigned = `${enc({ alg: "RS256", typ: "JWT" })}.${
    enc({
      iss: sa.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    })
  }`;
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned)));
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${unsigned}.${b64url(sig)}`,
    }),
  });
  const j = await res.json();
  if (!j.access_token) throw new Error(`google oauth failed: ${JSON.stringify(j).slice(0, 200)}`);
  cached = { token: j.access_token, exp: now + (j.expires_in ?? 3600) };
  return cached.token;
}

function b64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
