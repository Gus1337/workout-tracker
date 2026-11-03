"use server";

import { redirect } from "next/navigation";
import { headers } from "next/headers";
import { createClient } from "@/lib/supabase/server";

export type LoginState = { step: "email" | "code"; email: string; error?: string; info?: string };

function isAllowed(email: string) {
  const allowed = process.env.ALLOWED_EMAIL?.trim().toLowerCase();
  return Boolean(allowed) && email === allowed;
}

async function sendCode(_prev: LoginState, form: FormData): Promise<LoginState> {
  const email = String(form.get("email") ?? "").trim().toLowerCase();
  if (!isAllowed(email)) {
    return { step: "email", email, error: "This email isn't allowed to sign in." };
  }

  const h = await headers();
  const origin = h.get("origin") ?? `https://${h.get("host")}`;
  const supabase = await createClient();
  const { error } = await supabase.auth.signInWithOtp({
    email,
    options: { shouldCreateUser: true, emailRedirectTo: `${origin}/auth/confirm` },
  });
  if (error) return { step: "email", email, error: error.message };
  return { step: "code", email, info: "Check your email for the code (or tap the link)." };
}

async function verifyCode(_prev: LoginState, form: FormData): Promise<LoginState> {
  const email = String(form.get("email") ?? "").trim().toLowerCase();
  const token = String(form.get("token") ?? "").replace(/\s/g, "");
  if (!isAllowed(email)) return { step: "email", email, error: "This email isn't allowed to sign in." };

  const supabase = await createClient();
  const { error } = await supabase.auth.verifyOtp({ email, token, type: "email" });
  if (error) return { step: "code", email, error: "That code didn't work. Try again or request a new one." };
  redirect("/");
}

/** Single entry point for the login form: dispatches on the submit button's `intent`. */
export async function login(prev: LoginState, form: FormData): Promise<LoginState> {
  switch (form.get("intent")) {
    case "send":
      return sendCode(prev, form);
    case "verify":
      return verifyCode(prev, form);
    default:
      return { step: "email", email: prev.email };
  }
}

export async function signOut() {
  const supabase = await createClient();
  await supabase.auth.signOut();
  redirect("/login");
}
