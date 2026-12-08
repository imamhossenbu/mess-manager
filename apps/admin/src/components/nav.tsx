"use client";

import Link, { useLinkStatus } from "next/link";
import { usePathname } from "next/navigation";
import { motion } from "motion/react";
import { useState } from "react";

export type NavItem = { href: string; label: string; icon: string; soon?: boolean };

const spring = { type: "spring", stiffness: 520, damping: 40, mass: 0.8 } as const;

const matches = (href: string, path: string) => (href === "/" ? path === "/" : path.startsWith(href));

/** Small pulsing dot while the clicked page is still loading. */
function LoadingDot() {
  const { pending } = useLinkStatus();
  return (
    <motion.span
      aria-hidden
      className="ml-auto size-1.5 rounded-full bg-primary"
      initial={false}
      animate={pending ? { opacity: [0.3, 1, 0.3], scale: 1 } : { opacity: 0, scale: 0 }}
      transition={pending ? { duration: 0.9, repeat: Infinity } : { duration: 0.15 }}
    />
  );
}

export function Nav({ items }: { items: NavItem[] }) {
  const path = usePathname();
  // The highlight moves on click, not when the server answers. It is tied to the path it was
  // clicked from, so it falls back to the real route as soon as navigation lands.
  const [clicked, setClicked] = useState<{ href: string; from: string } | null>(null);
  const activeHref =
    clicked && clicked.from === path ? clicked.href : items.find((it) => !it.soon && matches(it.href, path))?.href;

  return (
    <nav className="space-y-0.5">
      {items.map((it) => {
        if (it.soon) {
          return (
            <span key={it.href} className="flex cursor-default items-center gap-3 rounded-xl px-3 py-2 text-sm text-white/45">
              <span className="w-5 text-center">{it.icon}</span>
              <span className="flex-1">{it.label}</span>
              <span className="rounded-full bg-white/10 px-2 py-0.5 text-[10px]">শীঘ্রই</span>
            </span>
          );
        }
        const active = it.href === activeHref;
        return (
          <Link
            key={it.href}
            href={it.href}
            onClick={() => !active && setClicked({ href: it.href, from: path })}
            aria-current={active ? "page" : undefined}
            className={`group relative flex items-center gap-3 rounded-xl px-3 py-2 text-sm font-medium transition-colors duration-200 ${
              active ? "text-primary-dark" : "text-white/80 hover:text-white"
            }`}
          >
            {active && (
              <motion.span
                layoutId="nav-pill"
                transition={spring}
                className="absolute inset-0 rounded-xl bg-white shadow-[0_6px_18px_-8px_rgba(0,0,0,0.45)]"
              />
            )}
            {!active && (
              <span className="absolute inset-0 rounded-xl bg-white/0 transition-colors duration-200 group-hover:bg-white/10" />
            )}
            <motion.span
              className="relative w-5 text-center"
              whileHover={{ scale: 1.15 }}
              transition={{ type: "spring", stiffness: 400, damping: 20 }}
            >
              {it.icon}
            </motion.span>
            <span className="relative">{it.label}</span>
            <span className="relative ml-auto flex">
              <LoadingDot />
            </span>
          </Link>
        );
      })}
    </nav>
  );
}
