import Link from "next/link";
import { bnNum } from "@/lib/format";

export function PageHeader({ title, sub, children }: { title: string; sub?: string; children?: React.ReactNode }) {
  return (
    <div className="mb-6 flex flex-wrap items-end justify-between gap-4">
      <div>
        <h1 className="text-2xl font-bold">{title}</h1>
        {sub && <p className="mt-1 text-sm text-muted">{sub}</p>}
      </div>
      {children}
    </div>
  );
}

export function Card({ className = "", children }: { className?: string; children: React.ReactNode }) {
  return <div className={`fade-in rounded-2xl border border-line bg-white ${className}`}>{children}</div>;
}

const tones = {
  green: "bg-primary-soft text-primary",
  blue: "bg-shared-soft text-shared",
  amber: "bg-amber-soft text-amber",
  red: "bg-due-soft text-due",
  gray: "bg-ground text-muted",
} as const;
export type Tone = keyof typeof tones;

export function Badge({ tone = "gray", children }: { tone?: Tone; children: React.ReactNode }) {
  return (
    <span className={`inline-flex items-center rounded-full px-2.5 py-0.5 text-xs font-semibold ${tones[tone]}`}>
      {children}
    </span>
  );
}

export const messStatusTone: Record<string, Tone> = { active: "green", blocked: "red", closed: "gray" };

export function Stat({ label, value, hint, tone = "green" }: { label: string; value: number; hint?: string; tone?: Tone }) {
  return (
    <Card className="p-5">
      <p className="text-sm text-muted">{label}</p>
      <p className="mt-1 text-3xl font-bold">{bnNum(value)}</p>
      {hint && (
        <p className="mt-2">
          <Badge tone={tone}>{hint}</Badge>
        </p>
      )}
    </Card>
  );
}

export function Empty({ children }: { children: React.ReactNode }) {
  return <div className="px-6 py-14 text-center text-muted">{children}</div>;
}

/** GET search box that keeps other query params. */
export function SearchBox({ q, placeholder, hidden = {} }: { q?: string; placeholder: string; hidden?: Record<string, string | undefined> }) {
  return (
    <form className="flex gap-2" role="search">
      {Object.entries(hidden).map(([k, v]) => (v ? <input key={k} type="hidden" name={k} value={v} /> : null))}
      <input
        name="q"
        defaultValue={q}
        placeholder={placeholder}
        className="w-72 rounded-xl border border-line bg-white px-4 py-2.5 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary-soft"
      />
      <button className="rounded-xl bg-primary px-4 py-2.5 text-sm font-semibold text-white hover:bg-primary-dark">খুঁজুন</button>
    </form>
  );
}

/** Pill tabs that are links (filters live in the URL). */
export { Tabs } from "./tabs";

export function Pagination({ page, pages, href }: { page: number; pages: number; href: (p: number) => string }) {
  if (pages <= 1) return null;
  return (
    <div className="flex items-center justify-between border-t border-line px-5 py-3 text-sm">
      <span className="text-muted">
        পাতা {bnNum(page)} / {bnNum(pages)}
      </span>
      <div className="flex gap-2">
        {page > 1 && (
          <Link href={href(page - 1)} className="rounded-lg border border-line px-3 py-1.5 hover:bg-ground">
            ← আগের
          </Link>
        )}
        {page < pages && (
          <Link href={href(page + 1)} className="rounded-lg border border-line px-3 py-1.5 hover:bg-ground">
            পরের →
          </Link>
        )}
      </div>
    </div>
  );
}

export function Skeleton({ rows = 4 }: { rows?: number }) {
  return (
    <div className="space-y-3" aria-busy="true">
      {Array.from({ length: rows }, (_, i) => (
        <div key={i} className="shimmer h-16 rounded-2xl ring-1 ring-line" style={{ animationDelay: `${i * 80}ms` }} />
      ))}
    </div>
  );
}

export function NoAccess() {
  return (
    <Card className="p-10 text-center">
      <p className="text-lg font-semibold">এই পাতা দেখার অনুমতি আপনার নেই</p>
      <p className="mt-1 text-sm text-muted">দরকার হলে Super Admin-কে বলুন আপনার role-এ অনুমতি দিতে।</p>
    </Card>
  );
}

export function initial(name: string) {
  return [...(name.trim() || "?")][0];
}
