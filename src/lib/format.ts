import type { Exercise, SetLog } from "./types";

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

/** "Chest press · Hammer Strength", or just the name when there is no variant. */
export const exerciseLabel = (e: Pick<Exercise, "name" | "variant">) => (e.variant ? `${e.name} · ${e.variant}` : e.name);

/** ISO timestamp → "Mon 14 Dec" in the phone's locale and time zone. */
export const shortDate = (iso: string) =>
  new Date(iso).toLocaleDateString(undefined, { weekday: "short", day: "numeric", month: "short" });

/** ISO timestamp → "2026-12-14" in local time, for <input type="date">. */
export function localDate(iso: string) {
  const d = new Date(iso);
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

/** Move an ISO timestamp to another local date ("2026-12-13"), keeping its time of day. */
export function withLocalDate(iso: string, date: string) {
  const [y, m, d] = date.split("-").map(Number);
  const t = new Date(iso);
  t.setFullYear(y, m - 1, d);
  return t.toISOString();
}
