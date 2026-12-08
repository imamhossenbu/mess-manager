import type { Metadata } from "next";
import { Suspense } from "react";
import { LoginForm } from "./login-form";
import Image from "next/image";

export const metadata: Metadata = { title: "Login" };

async function Form({ searchParams }: { searchParams: Promise<{ e?: string }> }) {
  const { e } = await searchParams;
  return <LoginForm notice={e === "not_admin" ? "এই account-এর admin panel-এ ঢোকার অনুমতি নেই।" : undefined} />;
}

export default function LoginPage({ searchParams }: PageProps<"/login">) {
  return (
    <main className="flex min-h-screen items-center justify-center px-4">
      <div className="w-full max-w-sm rounded-3xl border border-line bg-white p-8 shadow-sm">
        <div className="mb-6 flex items-center gap-3">
          <Image src="/logo.svg" alt="" width={44} height={44} unoptimized priority className="size-11 rounded-2xl" />
          <div>
            <h1 className="text-xl font-bold leading-tight">মেস ম্যানেজার</h1>
            <p className="text-sm text-muted">Admin panel</p>
          </div>
        </div>
        <Suspense fallback={<div className="h-64" />}>
          <Form searchParams={searchParams as Promise<{ e?: string }>} />
        </Suspense>
        <p className="mt-6 text-center text-xs text-muted">শুধু admin account দিয়ে ঢোকা যাবে</p>
      </div>
    </main>
  );
}
