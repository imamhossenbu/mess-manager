"use client";

import { useActionState } from "react";
import { signIn, type LoginState } from "./actions";

export function LoginForm({ notice }: { notice?: string }) {
  const [state, action, pending] = useActionState<LoginState, FormData>(signIn, {});
  const error = state.error ?? notice;
  return (
    <form action={action} className="space-y-4">
      {error && (
        <p role="alert" className="rounded-xl bg-due-soft px-4 py-3 text-sm text-due">
          {error}
        </p>
      )}
      <label className="block">
        <span className="mb-1.5 block text-sm font-medium">Email</span>
        <input
          name="email"
          type="email"
          autoComplete="username"
          required
          defaultValue={state.email}
          placeholder="admin@example.com"
          className="w-full rounded-xl border border-line bg-white px-4 py-3 outline-none focus:border-primary focus:ring-2 focus:ring-primary-soft placeholder:text-muted/60"
        />
      </label>
      <label className="block">
        <span className="mb-1.5 block text-sm font-medium">Password</span>
        <input
          name="password"
          type="password"
          autoComplete="current-password"
          required
          placeholder="আপনার password"
          className="w-full rounded-xl border border-line bg-white px-4 py-3 outline-none focus:border-primary focus:ring-2 focus:ring-primary-soft placeholder:text-muted/60"
        />
      </label>
      <button
        disabled={pending}
        className="w-full rounded-xl bg-primary px-4 py-3 font-semibold text-white transition hover:bg-primary-dark disabled:opacity-60"
      >
        {pending ? "ঢুকছি…" : "Login করুন"}
      </button>
    </form>
  );
}
