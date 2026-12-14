"use client";

import Link from "next/link";
import { BackIcon } from "@/components/icons";
import { SignOutButton } from "@/components/sign-out-button";
import { Stepper } from "@/components/stepper";
import { SyncBadge } from "@/components/sync-badge";
import { WithData } from "@/components/with-data";
import { setDefaultRest } from "@/lib/plan-actions";
import { addGym, deleteGym, saveGym } from "@/lib/session-actions";
import type { Gym, Snapshot } from "@/lib/types";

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
            <Gyms v={v} />
          </section>
        )}
      </WithData>
      <div className="mt-12"><SignOutButton /></div>
    </main>
  );
}

/** The gyms you train at: picked per workout, and as an exercise's home gym. */
function Gyms({ v }: { v: Snapshot }) {
  const gyms = [...v.gyms].sort((a, b) => a.name.localeCompare(b.name));
  const tryTo = async (f: () => Promise<unknown>) => {
    try {
      await f();
    } catch (err) {
      alert((err as Error).message);
    }
  };
  const rename = (g: Gym) => {
    const name = prompt("Gym name", g.name)?.trim();
    if (name && name !== g.name) void tryTo(() => saveGym({ ...g, name }));
  };
  const add = () => {
    const name = prompt("Gym name")?.trim();
    if (name) void tryTo(() => addGym(name));
  };
  const remove = (g: Gym) => {
    if (confirm(`Delete ${g.name}? Workouts and exercises at it are kept, without a gym.`)) void tryTo(() => deleteGym(g));
  };

  return (
    <div className="mt-10">
      <p className="font-semibold">Gyms</p>
      <p className="mt-1 text-sm text-dusk">Pick one per workout. Give a machine a home gym to list it first there.</p>
      <ul className="mt-3 divide-y divide-line border-y border-line">
        {gyms.map((g) => (
          <li key={g.id} className="flex h-14 items-center justify-between">
            <button type="button" className="min-w-0 flex-1 truncate text-left" onClick={() => rename(g)}>{g.name}</button>
            <button type="button" aria-label={`Delete ${g.name}`} className="h-11 w-11 text-dusk" onClick={() => remove(g)}>✕</button>
          </li>
        ))}
      </ul>
      <button type="button" className="mt-3 h-11 px-1 font-semibold text-prussian" onClick={add}>+ Add gym</button>
    </div>
  );
}
