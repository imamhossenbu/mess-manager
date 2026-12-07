"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

export type NavItem = { href: string; label: string; icon: string; soon?: boolean };

export function Nav({ items }: { items: NavItem[] }) {
  const path = usePathname();
  return (
    <nav className="space-y-0.5">
      {items.map((it) => {
        const active = it.href === "/" ? path === "/" : path.startsWith(it.href);
        if (it.soon) {
          return (
            <span key={it.href} className="flex cursor-default items-center gap-3 rounded-xl px-3 py-2 text-sm text-white/45">
              <span className="w-5 text-center">{it.icon}</span>
              <span className="flex-1">{it.label}</span>
              <span className="rounded-full bg-white/10 px-2 py-0.5 text-[10px]">শীঘ্রই</span>
            </span>
          );
        }
        return (
          <Link
            key={it.href}
            href={it.href}
            className={`flex items-center gap-3 rounded-xl px-3 py-2 text-sm font-medium transition ${
              active ? "bg-white text-primary-dark" : "text-white/85 hover:bg-white/10"
            }`}
          >
            <span className="w-5 text-center">{it.icon}</span>
            {it.label}
          </Link>
        );
      })}
    </nav>
  );
}
