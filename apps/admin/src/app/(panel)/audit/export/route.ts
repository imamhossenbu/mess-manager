import type { NextRequest } from "next/server";
import { getAdmin } from "@/lib/admin";
import { auditArgs, describeAction, describeDetail, targetText, type AuditFilter, type AuditRow } from "@/lib/audit";
import { supabase } from "@/lib/supabase/server";

const BATCH = 1000;
const MAX_ROWS = 50_000;

const cell = (v: unknown) => {
  const s = v == null ? "" : String(v);
  // keep spreadsheets from treating text as a formula
  const safe = /^[=+\-@\t\r]/.test(s) ? `'${s}` : s;
  return `"${safe.replace(/"/g, '""')}"`;
};

const dhaka = new Intl.DateTimeFormat("sv-SE", {
  timeZone: "Asia/Dhaka",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
  hour: "2-digit",
  minute: "2-digit",
  second: "2-digit",
});

/** The activity log as CSV (UTF-8 with BOM so Excel shows Bangla), same filters as the page. */
export async function GET(req: NextRequest) {
  const admin = await getAdmin();
  if (!admin) return new Response("আবার login করুন", { status: 401 });
  if (!admin.is_super && !admin.permissions.includes("audit_log")) {
    return new Response("অনুমতি নেই", { status: 403 });
  }
  const sp = req.nextUrl.searchParams;
  const filter: AuditFilter = {
    admin: sp.get("admin") ?? undefined,
    kind: sp.get("kind") ?? undefined,
    from: sp.get("from") ?? undefined,
    to: sp.get("to") ?? undefined,
    q: sp.get("q") ?? undefined,
  };
  const sb = await supabase();
  const lines = [
    ["সময় (ঢাকা)", "Admin", "কাজ", "action", "target_type", "target_id", "কোথায় / কাকে", "বিস্তারিত", "detail_json"]
      .map(cell)
      .join(","),
  ];
  for (let offset = 0; offset < MAX_ROWS; offset += BATCH) {
    const { data, error } = await sb.rpc("admin_list_audit", { ...auditArgs(filter), p_limit: BATCH, p_offset: offset });
    if (error) return new Response("Log আনা যায়নি", { status: 500 });
    const rows = (data ?? []) as AuditRow[];
    for (const r of rows) {
      lines.push(
        [
          dhaka.format(new Date(r.created_at)),
          r.admin_name,
          describeAction(r.action),
          r.action,
          r.target_type,
          r.target_id,
          targetText(r),
          describeDetail(r),
          JSON.stringify(r.detail ?? {}),
        ]
          .map(cell)
          .join(","),
      );
    }
    if (rows.length < BATCH) break;
  }
  await sb.rpc("admin_note_action", {
    p_action: "audit.export",
    p_target_type: null,
    p_target_id: null,
    p_detail: { rows: lines.length - 1, filter: auditArgs(filter) },
  });
  const day = dhaka.format(new Date()).slice(0, 10);
  return new Response("﻿" + lines.join("\r\n") + "\r\n", {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": `attachment; filename="activity-log-${day}.csv"`,
      "Cache-Control": "no-store",
    },
  });
}
