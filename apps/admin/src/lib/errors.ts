type PgError = { message?: string; hint?: string | null; code?: string } | null | undefined;

const byHint: Record<string, string> = {
  NO_PERMISSION: "এই কাজের অনুমতি আপনার নেই।",
  LAST_MANAGER: "Mess-এ অন্তত একজন Manager থাকতে হবে।",
  SELF_BLOCK: "নিজেকে block করা যায় না।",
  BLOCK_SUPER_ADMIN: "Super Admin-কে block করা যায় না।",
  ROLE_LOCKED: "Super Admin role বদলানো বা মোছা যায় না।",
  NOT_MANAGER: "উনি এখন কোনো mess-এর Manager নন।",
  NO_MESSES: "অন্তত একটা mess বেছে নিন।",
  TOO_FAR: "৩০ দিনের বেশি পরে পাঠানো যায় না।",
  ALREADY_SENT: "এটা আগেই পাঠানো হয়ে গেছে।",
  BAD_VERSION: "Version এভাবে লিখুন: ১.২.৩ (যেমন 1.2.0)।",
  MIN_ABOVE_LATEST: "সর্বনিম্ন version নতুন version-এর চেয়ে বড় হতে পারে না।",
  UNTIL_PAST: "শেষ হওয়ার সময় ভবিষ্যতের হতে হবে।",
  BAD_FLAGS: "Feature-এর মান শুধু চালু বা বন্ধ হতে পারে।",
  BAD_URL: "Link https:// দিয়ে শুরু হতে হবে।",
  BAD_EMAIL: "Email ঠিক নেই।",
  SUPER_ONLY: "এটা শুধু Super Admin করতে পারেন।",
  ESCALATION: "নিজের নেই এমন অনুমতি অন্যকে দেওয়া যায় না।",
  SELF: "নিজের admin access নিজে বদলানো যায় না।",
  ROLE_IN_USE: "এই role-এ এখনো admin আছে। আগে তাদের অন্য role দিন।",
  ROLE_NAME_TAKEN: "এই নামে আরেকটা role আছে।",
  ALREADY_ADMIN: "উনি আগে থেকেই admin।",
  EMPTY: "কিছু লিখুন।",
  BAD_TARGET: "এটা মোছা যায় না।",
  NOT_TICKET_ADMIN: "এই admin ticket দেখার অনুমতি পাননি।",
  LAST_SUPER_ADMIN: "অন্তত একজন সক্রিয় Super Admin থাকতে হবে।",
};

/** A Bangla message for a Supabase/Postgres error. */
export function friendlyError(e: PgError): string {
  if (!e) return "কিছু একটা ভুল হয়েছে। আবার চেষ্টা করুন।";
  if (e.hint && byHint[e.hint]) return byHint[e.hint];
  if (e.code === "P0002") return "খুঁজে পাওয়া যায়নি, হয়তো মুছে ফেলা হয়েছে।";
  if (/invalid login credentials/i.test(e.message ?? "")) return "Email বা password ভুল।";
  if (/rate limit|too many/i.test(e.message ?? "")) return "অনেকবার চেষ্টা হয়েছে। একটু পরে আবার চেষ্টা করুন।";
  if (/fetch failed|network/i.test(e.message ?? "")) return "Server-এ পৌঁছানো যাচ্ছে না। Internet দেখুন।";
  return "কিছু একটা ভুল হয়েছে। আবার চেষ্টা করুন।";
}

export type ActionResult = { ok: true; message?: string } | { ok: false; error: string };
