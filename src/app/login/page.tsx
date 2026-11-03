import { Suspense } from "react";
import { LoginForm } from "./login-form";

export default function LoginPage({ searchParams }: PageProps<"/login">) {
  return (
    <main className="mx-auto w-full max-w-md px-6 pt-24">
      <p className="text-sm uppercase tracking-widest text-dusk">Workout</p>
      <h1 className="mt-2 mb-10 text-5xl font-bold tracking-tight">Sign in</h1>
      <Suspense fallback={<LoginForm linkFailed={false} />}>
        <LinkAwareForm searchParams={searchParams} />
      </Suspense>
    </main>
  );
}

async function LinkAwareForm({ searchParams }: Pick<PageProps<"/login">, "searchParams">) {
  const { error } = await searchParams;
  return <LoginForm linkFailed={error === "link"} />;
}
