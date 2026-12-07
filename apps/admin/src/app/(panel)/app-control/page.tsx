import type { Metadata } from "next";
import { Suspense } from "react";
import { NoAccess, PageHeader, Skeleton } from "@/components/ui";
import { can, requireAdmin } from "@/lib/admin";
import { bnAgo } from "@/lib/format";
import { supabase } from "@/lib/supabase/server";
import { ConfigForm } from "./config-form";

export const metadata: Metadata = { title: "App control" };

type Config = {
  latest_version: string;
  min_version: string;
  soft_update: boolean;
  maintenance: boolean;
  maintenance_message: string | null;
  maintenance_until: string | null;
  feature_flags: Record<string, boolean>;
  privacy_url: string | null;
  terms_url: string | null;
  support_email: string | null;
  updated_at: string;
  updated_by_name: string | null;
};

async function Content() {
  const admin = await requireAdmin();
  if (!can(admin, "app_control")) return <NoAccess />;
  const sb = await supabase();
  const { data } = await sb.rpc("admin_app_config");
  const c = data as Config | null;
  if (!c) return <p className="text-muted">App setting আনা যায়নি। Page reload করুন।</p>;
  return (
    <>
      <p className="mb-4 text-xs text-muted">
        শেষ বদলেছেন {c.updated_by_name ?? "—"} · {bnAgo(c.updated_at)}
      </p>
      <ConfigForm
        initial={{
          latest_version: c.latest_version,
          min_version: c.min_version,
          soft_update: c.soft_update,
          maintenance: c.maintenance,
          maintenance_message: c.maintenance_message ?? "",
          maintenance_until: c.maintenance_until,
          feature_flags: c.feature_flags ?? {},
          privacy_url: c.privacy_url ?? "",
          terms_url: c.terms_url ?? "",
          support_email: c.support_email ?? "",
        }}
      />
    </>
  );
}

export default function AppControlPage() {
  return (
    <>
      <PageHeader title="App control" sub="Maintenance, app version, feature চালু/বন্ধ। App খোলা বা সামনে আনার সময় নতুন setting পায়।" />
      <Suspense fallback={<Skeleton />}>
        <Content />
      </Suspense>
    </>
  );
}
