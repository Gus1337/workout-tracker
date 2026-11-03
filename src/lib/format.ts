import type { SetLog } from "./types";

/** 45 → "45", 31.25 → "31.25", 41.50 → "41.5" */
export const kg = (n: number) => String(Math.round(n * 100) / 100);

/** "77.5 kg × 8 · 7", or "45 × 6 · 40 × 7" when weights differ between sets. */
export function setsSummary(sets: Pick<SetLog, "weight_kg" | "reps">[], unit = true) {
  if (!sets.length) return "";
  const same = sets.every((s) => s.weight_kg === sets[0].weight_kg);
  if (same) return `${kg(sets[0].weight_kg)}${unit ? " kg" : ""} × ${sets.map((s) => s.reps).join(" · ")}`;
  return sets.map((s) => `${kg(s.weight_kg)} × ${s.reps}`).join(" · ");
}

/** Top set: heaviest weight, then most reps. */
export function topSet<T extends Pick<SetLog, "weight_kg" | "reps">>(sets: T[]): T | undefined {
  return sets.reduce<T | undefined>(
    (best, s) => (!best || s.weight_kg > best.weight_kg || (s.weight_kg === best.weight_kg && s.reps > best.reps) ? s : best),
    undefined,
  );
}
