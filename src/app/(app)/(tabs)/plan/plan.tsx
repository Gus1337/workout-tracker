"use client";

import Link from "next/link";
import { useState } from "react";
import { ChevronIcon } from "@/components/icons";
import { WithData } from "@/components/with-data";
import { startNextMesocycle } from "@/lib/plan-actions";
import { activeMesocycle, daysOf, planOf, sessionFor, setsIn, slotState } from "@/lib/selectors";
import type { Mesocycle, Snapshot } from "@/lib/types";

export function Plan() {
  return <WithData>{(v) => <PlanView v={v} />}</WithData>;
}

function PlanView({ v }: { v: Snapshot }) {
  const meso = activeMesocycle(v);
  if (!meso) return <main className="px-6 pt-16 text-dusk">No active mesocycle.</main>;
  const days = daysOf(v, meso.id);
  const weeks = Array.from({ length: meso.weeks }, (_, i) => i + 1);
  const doneCount = weeks.reduce((n, w) => n + days.filter((d) => slotState(v, meso, d, w) === "done").length, 0);

  return (
    <main className="mx-auto w-full max-w-md px-6 pt-[max(3.5rem,env(safe-area-inset-top))]">
      <p className="text-sm uppercase tracking-widest text-dusk">Mesocycle {meso.number} · {meso.weeks} weeks</p>
      <h1 className="mt-1 whitespace-nowrap text-[2.6rem] font-bold leading-tight tracking-tight">
        {doneCount} <span className="font-normal text-dusk">of {days.length * meso.weeks} sessions</span>
      </h1>

      {/* weeks × days grid: number = sets logged, dashed = skipped. Tap a cell to log or edit it. */}
      <div className="mt-8 grid gap-2" style={{ gridTemplateColumns: `2.5rem repeat(${days.length}, minmax(0,1fr))` }}>
        <span />
        {days.map((d) => (
          <span key={d.id} className="text-center text-xs uppercase tracking-widest text-dusk">{d.name}</span>
        ))}
        {weeks.map((w) => (
          <Week key={w} v={v} meso={meso} week={w} />
        ))}
      </div>
      <p className="mt-4 text-sm text-dusk">Number = sets logged. Dashed = skipped.</p>

      <ul className="mt-8 divide-y divide-line border-y border-line">
        {days.map((d) => (
          <li key={d.id}>
            <Link href={`/day?id=${d.id}`} className="flex h-14 items-center justify-between">
              <span>Day {d.position} · {d.name}</span>
              <span className="flex items-center gap-1 text-dusk">{planOf(v, d.id).length} exercises <ChevronIcon /></span>
            </Link>
          </li>
        ))}
      </ul>

      <NextMesocycleButton meso={meso} />
    </main>
  );
}

function Week({ v, meso, week }: { v: Snapshot; meso: Mesocycle; week: number }) {
  return (
    <>
      <span className="flex items-center font-mono text-dusk">W{week}</span>
      {daysOf(v, meso.id).map((d) => {
        const state = slotState(v, meso, d, week);
        const sets = setsIn(v, sessionFor(v, d.id, week)?.id).length;
        const style = {
          done: "bg-card font-mono text-ink",
          next: "border-2 border-prussian font-semibold text-prussian",
          skipped: "border border-dashed border-lavender",
          upcoming: "border border-line",
        }[state];
        return (
          <Link key={d.id} href={`/log?day=${d.id}&week=${week}`}
            aria-label={`Week ${week} day ${d.position}: ${state}${state === "done" ? `, ${sets} sets` : ""}`}
            className={`flex h-14 items-center justify-center rounded-2xl text-lg ${style}`}>
            {state === "done" ? sets : state === "next" ? "Next" : ""}
          </Link>
        );
      })}
    </>
  );
}

function NextMesocycleButton({ meso }: { meso: Mesocycle }) {
  const [busy, setBusy] = useState(false);
  async function onClick() {
    if (!confirm(`Start Mesocycle ${meso.number + 1} with this plan? Mesocycle ${meso.number} will be marked done.`)) return;
    setBusy(true);
    try {
      await startNextMesocycle(meso);
    } catch (e) {
      alert((e as Error).message);
    } finally {
      setBusy(false);
    }
  }
  return (
    <button type="button" onClick={onClick} disabled={busy}
      className="mb-8 mt-8 h-14 w-full rounded-2xl border border-lavender font-semibold text-prussian disabled:opacity-50">
      {busy ? "Starting…" : `Start Mesocycle ${meso.number + 1} from this plan`}
    </button>
  );
}
