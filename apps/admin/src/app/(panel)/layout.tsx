import { Suspense } from "react";
import { Nav, type NavItem } from "@/components/nav";
import { initial } from "@/components/ui";
import { can, getAdmin, type Permission } from "@/lib/admin";
import { signOut } from "../login/actions";

const items: (NavItem & { need?: Permission })[] = [
  { href: "/", label: "Dashboard", icon: "◧", need: "view_data" },
  { href: "/messes", label: "সব Mess", icon: "⌂", need: "view_data" },
  { href: "/users", label: "সব User", icon: "◉", need: "view_data" },
  { href: "/reports", label: "Report ও অভিযোগ", icon: "⚑", need: "reports", soon: true },
  { href: "/tickets", label: "Support ticket", icon: "✉", need: "tickets", soon: true },
  { href: "/messages", label: "Manager-দের message", icon: "☏", need: "manager_messages", soon: true },
  { href: "/broadcast", label: "Notification পাঠান", icon: "📣", need: "broadcast", soon: true },
  { href: "/audit", label: "Activity log", icon: "☰", need: "audit_log", soon: true },
  { href: "/app-control", label: "App control", icon: "⚙", need: "app_control", soon: true },
  { href: "/team", label: "Admin টিম ও Role", icon: "★", need: "manage_admins", soon: true },
];

async function Sidebar() {
  const admin = await getAdmin();
  const visible = items.filter((i) => !i.need || can(admin, i.need));
  return (
    <>
      <div className="flex-1 overflow-y-auto">
        <Nav items={visible} />
      </div>
      {admin && (
        <div className="mt-4 rounded-2xl bg-white/10 p-3">
          <div className="flex items-center gap-3">
            <div className="grid size-9 place-items-center rounded-full bg-mint font-semibold text-primary-dark">
              {initial(admin.name || admin.email)}
            </div>
            <div className="min-w-0 flex-1">
              <p className="truncate text-sm font-semibold">{admin.name || admin.email}</p>
              <p className="truncate text-xs text-white/60">{admin.role}</p>
            </div>
          </div>
          <form action={signOut}>
            <button className="mt-3 w-full rounded-lg bg-white/10 py-1.5 text-xs font-medium hover:bg-white/20">Logout</button>
          </form>
        </div>
      )}
    </>
  );
}

export default function PanelLayout({ children }: LayoutProps<"/">) {
  return (
    <div className="flex min-h-screen">
      <aside className="sticky top-0 flex h-screen w-64 shrink-0 flex-col bg-primary-dark p-4 text-white">
        <div className="mb-6 flex items-center gap-3 px-2 pt-2">
          <div className="grid size-9 place-items-center rounded-xl bg-mint font-bold text-primary-dark">ম</div>
          <div>
            <p className="font-bold leading-tight">মেস ম্যানেজার</p>
            <p className="text-xs text-white/60">Admin panel</p>
          </div>
        </div>
        <Suspense fallback={<div className="flex-1" />}>
          <Sidebar />
        </Suspense>
      </aside>
      <main className="min-w-0 flex-1 px-8 py-8">{children}</main>
    </div>
  );
}
