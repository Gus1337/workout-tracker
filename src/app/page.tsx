import { Suspense } from "react";
import { createClient } from "@/lib/supabase/server";
import { signOut } from "./login/actions";

const TABLES = ["exercises", "mesocycles", "workout_days", "day_exercises", "sessions", "set_logs"] as const;

export default function Home() {
  return (
    <main className="mx-auto w-full max-w-md px-6 pt-16">
      <p className="text-sm uppercase tracking-widest text-dusk">Step 2 check</p>
      <Suspense fallback={<p className="mt-4 text-dusk">Loading…</p>}>
        <AuthCheck />
      </Suspense>
    </main>
  );
}

async function AuthCheck() {
  const supabase = await createClient();
  const { data: claims } = await supabase.auth.getClaims();
  const counts = await Promise.all(
    TABLES.map(async (t) => {
      const { count, error } = await supabase.from(t).select("*", { count: "exact", head: true });
      return { t, count, error: error?.message };
    }),
  );

  return (
    <>
      <h1 className="mt-2 text-4xl font-bold tracking-tight">Signed in</h1>
      <p className="mt-2 text-dusk">{String(claims?.claims.email ?? "")}</p>
      <ul className="mt-8 divide-y divide-line border-y border-line font-mono">
        {counts.map(({ t, count, error }) => (
          <li key={t} className="flex justify-between py-3">
            <span>{t}</span>
            <span className={error ? "text-red-700" : "text-dusk"}>{error ?? count}</span>
          </li>
        ))}
      </ul>
      <form action={signOut} className="mt-8">
        <button className="h-12 w-full rounded-2xl border border-lavender text-prussian">Sign out</button>
      </form>
    </>
  );
}
