"use client";

import { useActionState } from "react";
import { login, type LoginState } from "./actions";

const input =
  "h-14 w-full rounded-2xl bg-card px-4 text-lg text-ink outline-none placeholder:text-dusk/60 focus:ring-2 focus:ring-lavender";
const primary =
  "h-14 w-full rounded-2xl bg-prussian text-lg font-semibold text-white disabled:opacity-60";

export function LoginForm({ linkFailed }: { linkFailed: boolean }) {
  const [state, action, pending] = useActionState<LoginState, FormData>(login, {
    step: "email",
    email: "",
    error: linkFailed ? "That link expired or was opened elsewhere. Request a new code." : undefined,
  });

  return (
    <form action={action} className="space-y-4">
      {state.step === "email" ? (
        <>
          <input name="email" type="email" autoComplete="email" required placeholder="Email"
            defaultValue={state.email} className={input} />
          {state.error && <p className="text-sm text-red-700">{state.error}</p>}
          <button name="intent" value="send" className={primary} disabled={pending}>
            {pending ? "Sending…" : "Send code"}
          </button>
        </>
      ) : (
        <>
          <p className="text-dusk">{state.info}</p>
          <input type="hidden" name="email" value={state.email} />
          <input name="token" inputMode="numeric" autoComplete="one-time-code" required autoFocus
            placeholder="Code" className={`${input} font-mono tracking-[0.3em]`} />
          {state.error && <p className="text-sm text-red-700">{state.error}</p>}
          <button name="intent" value="verify" className={primary} disabled={pending}>
            {pending ? "Checking…" : "Sign in"}
          </button>
          <button name="intent" value="back" formNoValidate className="h-11 w-full text-dusk">
            Use a different email / resend
          </button>
        </>
      )}
    </form>
  );
}
