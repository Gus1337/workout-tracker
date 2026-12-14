import { describe, expect, it } from "vitest";
import {
  bestPerMesocycle, lastSets, lifetimeTops, nextSlot, openFreestyle, sessionExercises, statsExercises, volume,
  weekSessions, weeklyTops,
} from "./selectors";
import type { Exercise, Session, SessionExercise, SetLog, Snapshot } from "./types";

// ───────────────────────── Fixture ─────────────────────────
// Mesocycle 1 (active, 4 weeks) with two days. Bench is planned on day 1; curl is only ever
// trained freestyle. Sessions: planned day 1 week 1, a freestyle counted in week 1, and a
// freestyle outside any mesocycle, in that order in time.

const ex = (id: string, primary: string, variant = ""): Exercise => ({
  id, name: id, variant, gym_id: null, archived: false, primary_muscle: primary, secondary_muscle: null, weight_step: 2.5, rest_seconds: null,
});
const session = (id: string, p: Partial<Session>): Session => ({
  id, mesocycle_id: null, workout_day_id: null, week: null, gym_id: null, started_at: null, finished_at: null, ...p,
});
let n = 0;
const set = (session_id: string, exercise_id: string, weight_kg: number, reps: number, set_number = 1): SetLog => ({
  id: `set${n++}`, session_id, exercise_id, set_number, weight_kg, reps, logged_at: null,
});

function fixture(extra: { sessions?: Session[]; sets?: SetLog[]; rows?: SessionExercise[] } = {}): Snapshot {
  return {
    exercises: [ex("bench", "Chest"), ex("curl", "Biceps"), ex("press", "Chest", "Hammer Strength")],
    mesocycles: [{ id: "m1", number: 1, weeks: 4, started_at: null, status: "active" }],
    workout_days: [
      { id: "d1", mesocycle_id: "m1", position: 1, name: "Upper" },
      { id: "d2", mesocycle_id: "m1", position: 2, name: "Lower" },
    ],
    day_exercises: [{ id: "de1", workout_day_id: "d1", exercise_id: "bench", position: 1, target_sets: 3, rep_min: 5, rep_max: 8 }],
    sessions: [
      session("planned", { mesocycle_id: "m1", workout_day_id: "d1", week: 1, started_at: "2026-12-01T10:00:00Z", finished_at: "2026-12-01T11:00:00Z" }),
      session("freeMeso", { mesocycle_id: "m1", week: 1, started_at: "2026-12-03T10:00:00Z", finished_at: "2026-12-03T11:00:00Z" }),
      session("freeSolo", { started_at: "2026-12-05T10:00:00Z", finished_at: "2026-12-05T11:00:00Z" }),
      ...(extra.sessions ?? []),
    ],
    set_logs: [
      set("planned", "bench", 100, 5),
      set("freeMeso", "bench", 102.5, 5),
      set("freeMeso", "curl", 20, 10),
      set("freeSolo", "bench", 105, 3),
      ...(extra.sets ?? []),
    ],
    gyms: [],
    session_exercises: extra.rows ?? [],
    settings: null,
    fetchedAt: 0,
  };
}

// ───────────────────────── Tests ─────────────────────────

describe("nextSlot", () => {
  it("ignores freestyle sessions, even ones counted in a later week", () => {
    const v = fixture({
      sessions: [session("freeW3", { mesocycle_id: "m1", week: 3, started_at: "2026-12-06T10:00:00Z" })],
      sets: [set("freeW3", "curl", 22.5, 8)],
    });
    const next = nextSlot(v);
    expect(next?.day.id).toBe("d2");
    expect(next?.week).toBe(1);
  });
});

describe("lastSets", () => {
  it("is the most recently started session, planned or freestyle", () => {
    expect(lastSets(fixture(), "bench").map((s) => s.weight_kg)).toEqual([105]);
    expect(lastSets(fixture(), "bench", "freeSolo").map((s) => s.weight_kg)).toEqual([102.5]);
  });

  it("ranks imported sessions (no timestamp) before anything logged in the app", () => {
    const v = fixture({
      sessions: [session("imported", { mesocycle_id: "m1", workout_day_id: "d2", week: 4 })],
      sets: [set("imported", "bench", 80, 10)],
    });
    expect(lastSets(v, "bench")[0].weight_kg).toBe(105);
  });
});

describe("progress", () => {
  it("buckets attached freestyle into its week and unattached freestyle on its own, oldest first", () => {
    const tops = lifetimeTops(fixture(), "bench");
    expect(tops.map((t) => [t.meso?.id ?? null, t.week, t.top.weight_kg])).toEqual([
      ["m1", 1, 102.5], // planned 100 and freestyle 102.5 share week 1
      [null, null, 105],
    ]);
    expect(tops[1].at).toBe("2026-12-05T10:00:00Z");
  });

  it("charts only the mesocycle's weeks in mesocycle mode", () => {
    expect(weeklyTops(fixture(), "bench", "m1").map((t) => t.week)).toEqual([1]);
  });

  it("leaves unattached sessions out of best-per-mesocycle", () => {
    expect(bestPerMesocycle(fixture(), "bench")).toEqual([{ meso: expect.objectContaining({ id: "m1" }), kg: 102.5 }]);
  });

  it("shows a freestyle-only exercise for a value (not '–') in lifetime", () => {
    expect(lifetimeTops(fixture(), "curl").map((t) => t.top.weight_kg)).toEqual([20]);
  });
});

describe("volume and week sessions", () => {
  it("counts freestyle sets toward the week they're attached to", () => {
    const v = fixture();
    expect(weekSessions(v, "m1", 1).map((s) => s.id).sort()).toEqual(["freeMeso", "planned"]);
    const rows = Object.fromEntries(volume(v, v.mesocycles[0], 1).map((r) => [r.muscle, r]));
    expect(rows.Chest).toEqual({ muscle: "Chest", logged: 2, planned: 3 });
    expect(rows.Biceps).toEqual({ muscle: "Biceps", logged: 1, planned: 0 });
  });
});

describe("statsExercises", () => {
  it("lists the plan, then exercises trained freestyle in this mesocycle", () => {
    const v = fixture();
    expect(statsExercises(v, v.mesocycles[0], "meso").map((e) => e.id)).toEqual(["bench", "curl"]);
    expect(statsExercises(v, v.mesocycles[0], "lifetime").map((e) => e.id)).toEqual(["bench", "curl"]);
  });
});

describe("sessionExercises", () => {
  it("orders by position, collapses duplicates and appends exercises that only have sets", () => {
    const v = fixture({
      rows: [
        { id: "r1", session_id: "freeMeso", exercise_id: "press", position: 2 },
        { id: "r2", session_id: "freeMeso", exercise_id: "curl", position: 1 },
        { id: "r3", session_id: "freeMeso", exercise_id: "curl", position: 3 }, // added on another device
      ],
    });
    expect(sessionExercises(v, "freeMeso").map((x) => x.exercise_id)).toEqual(["curl", "press", "bench"]);
  });
});

describe("openFreestyle", () => {
  it("is the latest unfinished freestyle session, never a planned one", () => {
    const v = fixture({
      sessions: [
        session("openOld", { started_at: "2026-12-06T10:00:00Z" }),
        session("openNew", { started_at: "2026-12-07T10:00:00Z" }),
        session("plannedOpen", { mesocycle_id: "m1", workout_day_id: "d2", week: 1, started_at: "2026-12-08T10:00:00Z" }),
      ],
    });
    expect(openFreestyle(v)?.id).toBe("openNew");
    expect(openFreestyle(fixture())).toBeNull();
  });
});
