"use client";

import { addGym } from "@/lib/session-actions";
import type { Snapshot } from "@/lib/types";

const NEW = "__new";

/** Pick a gym, or add one by name right here. */
export function GymSelect({
  v, value, onChange, noneLabel = "No gym", className = "", label = "Gym",
}: {
  v: Snapshot;
  value: string | null;
  onChange: (gymId: string | null) => void;
  noneLabel?: string;
  className?: string;
  label?: string;
}) {
  const gyms = [...v.gyms].sort((a, b) => a.name.localeCompare(b.name));
  // A gym deleted on another device: show "none" instead of a blank select.
  const current = value && gyms.some((g) => g.id === value) ? value : "";

  async function pick(id: string) {
    if (id !== NEW) return onChange(id || null);
    const name = prompt("Gym name")?.trim();
    if (!name) return;
    try {
      onChange((await addGym(name)).id);
    } catch (err) {
      alert((err as Error).message);
    }
  }

  return (
    <select aria-label={label} className={className} value={current} onChange={(e) => void pick(e.target.value)}>
      <option value="">{noneLabel}</option>
      {gyms.map((g) => <option key={g.id} value={g.id}>{g.name}</option>)}
      <option value={NEW}>+ New gym…</option>
    </select>
  );
}
