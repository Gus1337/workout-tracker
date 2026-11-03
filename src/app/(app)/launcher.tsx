"use client";

import Link from "next/link";
import { SignOutButton } from "@/components/sign-out-button";
import { SyncBadge } from "@/components/sync-badge";
import { useStore } from "@/lib/local/use-store";
import { activeMesocycle, daysOf, isDone, nextSlot, sessionFor, setsIn } from "@/lib/selectors";

export function Launcher() {
  const { loaded, view, status } = useStore();
  if (!loaded) return null;
  if (!view) {
    return <p className="px-6 pt-24 text-dusk">{status === "offline" ? "Offline, and no local data yet." : "Downloading your plan…"}</p>;
  }
  const meso = activeMesocycle(view);
  const next = nextSlot(view);
  if (!meso) return <p className="px-6 pt-24 text-dusk">No active mesocycle.</p>;
  const week = next?.week ?? meso.weeks;

  return (
    <main className="mx-auto w-full max-w-md px-6 pt-16">
      <p className="text-sm uppercase tracking-widest text-dusk">Mesocycle {meso.number}</p>
      <h1 className="mt-2 text-5xl font-bold tracking-tight">
        Week {week} <span className="font-normal text-dusk">of {meso.weeks}</span>
      </h1>
      <div className="mt-2 h-5"><SyncBadge /></div>
      <ul className="mt-6 divide-y divide-line border-y border-line">
        {daysOf(view, meso.id).map((d) => {
          const s = sessionFor(view, d.id, week);
          const isNext = next?.day.id === d.id;
          return (
            <li key={d.id}>
              <Link href={`/log?day=${d.id}&week=${week}`} className="flex h-14 items-center justify-between">
                <span className={isNext ? "font-semibold" : ""}>Day {d.position} · {d.name}</span>
                <span className="font-mono text-dusk">
                  {isDone(view, s) ? `${setsIn(view, s!.id).length} sets` : isNext ? "Next →" : "–"}
                </span>
              </Link>
            </li>
          );
        })}
      </ul>
      <p className="mt-3 text-sm text-dusk">Temporary launcher for step 4. Today screen comes in step 5.</p>
      <div className="mt-10"><SignOutButton /></div>
    </main>
  );
}
