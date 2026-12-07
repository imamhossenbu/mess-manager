const tz = "Asia/Dhaka";

export const bnNum = (n: number | string | null | undefined) =>
  n == null || n === "" ? "০" : Number(n).toLocaleString("bn-BD");

const dateFmt = new Intl.DateTimeFormat("bn-BD", { timeZone: tz, day: "numeric", month: "short", year: "numeric" });
const dateTimeFmt = new Intl.DateTimeFormat("bn-BD", {
  timeZone: tz,
  day: "numeric",
  month: "short",
  year: "numeric",
  hour: "numeric",
  minute: "2-digit",
});
const monthFmt = new Intl.DateTimeFormat("bn-BD", { timeZone: tz, month: "short" });

export const bnDate = (d: string | Date | null | undefined) => (d ? dateFmt.format(new Date(d)) : "—");
export const bnDateTime = (d: string | Date | null | undefined) => (d ? dateTimeFmt.format(new Date(d)) : "—");
/** "2026-07" -> "জুল" */
export const bnMonthShort = (ym: string) => monthFmt.format(new Date(`${ym}-15T00:00:00Z`));

/** "৩ দিন আগে" style, for last-seen columns. */
export function bnAgo(d: string | null | undefined, now = Date.now()) {
  if (!d) return "কখনো না";
  const s = Math.max(0, Math.round((now - new Date(d).getTime()) / 1000));
  if (s < 60) return "এইমাত্র";
  if (s < 3600) return `${bnNum(Math.floor(s / 60))} মিনিট আগে`;
  if (s < 86400) return `${bnNum(Math.floor(s / 3600))} ঘণ্টা আগে`;
  if (s < 86400 * 30) return `${bnNum(Math.floor(s / 86400))} দিন আগে`;
  return bnDate(d);
}

export const messStatusLabel: Record<string, string> = { active: "চালু", blocked: "Blocked", closed: "বন্ধ" };
export const roleLabel: Record<string, string> = { manager: "Manager", member: "Member" };
