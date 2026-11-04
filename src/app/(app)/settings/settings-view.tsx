"use client";

import Link from "next/link";
import { BackIcon } from "@/components/icons";
import { SignOutButton } from "@/components/sign-out-button";
import { Stepper } from "@/components/stepper";
import { SyncBadge } from "@/components/sync-badge";
import { WithData } from "@/components/with-data";
import { setDefaultRest } from "@/lib/plan-actions";

export function SettingsView() {
  return (
    <main className="mx-auto w-full max-w-md px-6 pt-[max(1rem,env(safe-area-inset-top))]">
      <div className="flex h-12 items-center justify-between">
        <Link href="/" aria-label="Back" className="-ml-3 flex h-11 w-11 items-center justify-center text-dusk"><BackIcon /></Link>
        <SyncBadge />
      </div>
      <h1 className="mt-2 text-4xl font-bold tracking-tight">Settings</h1>
      <WithData>
        {(v) => (
          <section className="mt-8">
            <p className="font-semibold">Default rest timer</p>
            <p className="mt-1 text-sm text-dusk">Used unless an exercise has its own rest time (set it in Plan → day → exercise).</p>
            <div className="mt-3 w-48">
              <Stepper label="Default rest seconds" value={v.settings?.rest_seconds ?? 120} step={15}
                onChange={(n) => void setDefaultRest(Math.min(1800, n))} />
            </div>
            <p className="mt-1 text-sm text-dusk">seconds</p>
          </section>
        )}
      </WithData>
      <div className="mt-12"><SignOutButton /></div>
    </main>
  );
}
