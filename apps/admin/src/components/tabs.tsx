"use client";

import Link, { useLinkStatus } from "next/link";
import { motion } from "motion/react";
import { useId, useState } from "react";

type Tab = { key: string; label: string; href: string };

function Label({ children }: { children: React.ReactNode }) {
  const { pending } = useLinkStatus();
  return (
    <motion.span className="relative block" animate={{ opacity: pending ? 0.6 : 1 }} transition={{ duration: 0.2 }}>
      {children}
    </motion.span>
  );
}

/** Segmented tabs whose highlight slides to the tab you click, before the new data arrives. */
export function Tabs({ items, active }: { items: Tab[]; active: string }) {
  const pill = useId();
  // Tied to the tab that was active when clicked: once the server sends the new page, `active`
  // changes and the real value takes over.
  const [clicked, setClicked] = useState<{ key: string; from: string } | null>(null);
  const current = clicked && clicked.from === active ? clicked.key : active;

  return (
    <nav className="flex flex-wrap gap-1 rounded-xl bg-white p-1 ring-1 ring-line">
      {items.map((t) => {
        const on = t.key === current;
        return (
          <Link
            key={t.key}
            href={t.href}
            onClick={() => !on && setClicked({ key: t.key, from: active })}
            aria-current={on ? "page" : undefined}
            className={`relative rounded-lg px-3.5 py-1.5 text-sm font-medium transition-colors duration-200 ${
              on ? "text-white" : "text-muted hover:bg-ground hover:text-ink"
            }`}
          >
            {on && (
              <motion.span
                layoutId={pill}
                className="absolute inset-0 rounded-lg bg-primary shadow-sm"
                transition={{ type: "spring", stiffness: 520, damping: 40, mass: 0.8 }}
              />
            )}
            <Label>{t.label}</Label>
          </Link>
        );
      })}
    </nav>
  );
}
