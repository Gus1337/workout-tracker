/**
 * One-time import of the "Mesocycle 35" sheet into Supabase.
 *
 *   npm run import -- --dry-run   # parse + print the report, write nothing
 *   npm run import                # write to Supabase
 *
 * Safe to re-run: every write is an upsert on a natural key, so nothing is duplicated.
 * Re-running resets Mesocycle 35's *plan* (day_exercises) to match the sheet, but
 * never deletes sessions or sets logged in the app.
 */
import ExcelJS from "exceljs";
import { createClient } from "@supabase/supabase-js";

const FILE = "data/Workout_Tracker.xlsx";
const SHEET = "Mesocycle 35";
const MESOCYCLE_NUMBER = 35;
const DRY_RUN = process.argv.includes("--dry-run");

// ───────────────────────── Types ─────────────────────────
type ParsedSet = { setNumber: number; weightKg: number; reps: number };
type ParsedExercise = {
  letter: string;
  name: string;
  primaryMuscle: string;
  secondaryMuscle: string | null;
  targetSets: number;
  repMin: number;
  repMax: number;
  weeks: Map<number, ParsedSet[]>; // week → sets actually done
};
type ParsedDay = { position: number; name: string; exercises: ParsedExercise[] };
type Warning = { cell: string; message: string };

// ───────────────────────── Cell helpers ─────────────────────────
/** Unwraps exceljs cell values (formulas, rich text) to a primitive. */
function raw(cell: ExcelJS.Cell): string | number | Date | null {
  const v = cell.value;
  if (v === null || v === undefined || v === "") return null;
  if (v instanceof Date || typeof v === "number" || typeof v === "string") return v;
  if (typeof v === "object" && "result" in v) return (v.result as number | string) ?? null;
  if (typeof v === "object" && "richText" in v) return v.richText.map((r) => r.text).join("");
  return String(v);
}

/** For merged ranges exceljs repeats the value in every cell; only the top-left one counts. */
function isMergeSlave(cell: ExcelJS.Cell): boolean {
  return cell.isMerged && cell.master.address !== cell.address;
}

function text(cell: ExcelJS.Cell): string | null {
  const v = raw(cell);
  return v === null ? null : String(v).trim() || null;
}

/** "31,25" → 31.25, 45 → 45. Returns NaN for anything that isn't a plain number. */
function toNumber(v: string | number | Date | null): number {
  if (typeof v === "number") return v;
  if (typeof v === "string" && /^\s*\d+([.,]\d+)?\s*$/.test(v)) return Number(v.trim().replace(",", "."));
  return NaN;
}

/**
 * Rep range. Excel auto-converted "5-10" into the date 5 October, so a Date means
 * day = rep_min, month = rep_max. Also accepts "5-10" text or a single number.
 */
function toRepRange(v: string | number | Date | null): [number, number] | null {
  if (v instanceof Date) return [v.getUTCDate(), v.getUTCMonth() + 1];
  if (typeof v === "number") return [v, v];
  const m = typeof v === "string" ? v.match(/^(\d+)\s*[-–]\s*(\d+)$/) : null;
  return m ? [Number(m[1]), Number(m[2])] : null;
}

// ───────────────────────── Parsing ─────────────────────────
const HEADER_KEYS: Record<string, string> = {
  "#": "letter", EXERCISE: "name", "PRIMARY MG": "primary",
  "SECONDARY MG": "secondary", SETS: "sets", REPS: "reps",
};

function parseSheet(ws: ExcelJS.Worksheet, warnings: Warning[]): { days: ParsedDay[]; weekCount: number } {
  const days: ParsedDay[] = [];
  let weekCount = 0;
  const warn = (cell: string, message: string) => warnings.push({ cell, message });

  for (let r = 1; r <= ws.rowCount; r++) {
    const title = text(ws.getCell(r, 1));
    const dayMatch = title?.match(/^DAY\s+(\d+)\s*-\s*(UPPER|LOWER)/i);
    if (!dayMatch) continue;

    // Header row (r+1): find columns by label, never by position.
    const header = ws.getRow(r + 1);
    const sub = ws.getRow(r + 2);
    const col: Record<string, number> = {};
    const weekStarts: { week: number; col: number }[] = [];
    header.eachCell((cell, c) => {
      if (isMergeSlave(cell)) return;
      const label = text(cell)?.toUpperCase() ?? "";
      // First match wins: Day 1's header row also holds side panels further right
      // (e.g. "Exercise" in the progress-chart helper at AO2).
      const key = HEADER_KEYS[label];
      if (key && !col[key]) col[key] = c;
      const wk = label.match(/^WEEK\s+(\d+)$/);
      if (wk) weekStarts.push({ week: Number(wk[1]), col: c });
    });
    for (const k of ["letter", "name", "primary", "sets", "reps"]) {
      if (!col[k]) throw new Error(`Row ${r + 1}: header "${k}" not found`);
    }

    // Under each WEEK header, the sub-header row marks where "kg" and "reps" start.
    const weekCols = weekStarts.map(({ week, col: start }, i) => {
      const end = (weekStarts[i + 1]?.col ?? start + 6) - 1;
      let kgCol = 0, repsCol = 0;
      for (let c = start; c <= end; c++) {
        if (isMergeSlave(sub.getCell(c))) continue;
        const s = text(sub.getCell(c))?.toLowerCase();
        if (s === "kg") kgCol = c;
        if (s === "reps") repsCol = c;
      }
      if (!kgCol || !repsCol) throw new Error(`Row ${r + 2}: kg/reps sub-header missing for WEEK ${week}`);
      return { week, kgCol, repsCol, width: repsCol - kgCol };
    });
    weekCount = Math.max(weekCount, ...weekCols.map((w) => w.week));

    const day: ParsedDay = {
      position: Number(dayMatch[1]),
      name: dayMatch[2][0] + dayMatch[2].slice(1).toLowerCase(), // "Upper" / "Lower"
      exercises: [],
    };

    // Exercise rows: lettered A, B, C… until the letter column stops matching.
    for (let er = r + 3; er <= ws.rowCount; er++) {
      const letter = text(ws.getCell(er, col.letter));
      if (!letter || !/^[A-Z]$/.test(letter)) break;
      const name = text(ws.getCell(er, col.name));
      if (!name) break;

      const ref = (c: number) => ws.getCell(er, c).address;
      const targetSets = toNumber(raw(ws.getCell(er, col.sets)));
      const range = toRepRange(raw(ws.getCell(er, col.reps)));
      if (!Number.isInteger(targetSets)) throw new Error(`${ref(col.sets)}: bad sets value`);
      if (!range) throw new Error(`${ref(col.reps)}: bad rep range`);

      const ex: ParsedExercise = {
        letter,
        name,
        primaryMuscle: text(ws.getCell(er, col.primary)) ?? "Other",
        secondaryMuscle: col.secondary ? text(ws.getCell(er, col.secondary)) : null,
        targetSets,
        repMin: range[0],
        repMax: range[1],
        weeks: new Map(),
      };

      for (const { week, kgCol, repsCol, width } of weekCols) {
        const sets: ParsedSet[] = [];
        for (let i = 0; i < width; i++) {
          const kgRaw = raw(ws.getCell(er, kgCol + i));
          const repsRaw = raw(ws.getCell(er, repsCol + i));
          if (kgRaw === null && repsRaw === null) continue; // set not done
          const kg = toNumber(kgRaw);
          const reps = toNumber(repsRaw);
          if (kgRaw === null || repsRaw === null || Number.isNaN(kg) || !Number.isInteger(reps)) {
            warn(ref(kgCol + i), `W${week} set ${i + 1}: skipped (kg=${String(kgRaw)}, reps=${String(repsRaw)})`);
            continue;
          }
          sets.push({ setNumber: sets.length + 1, weightKg: kg, reps });
        }
        if (sets.length) ex.weeks.set(week, sets);
      }
      day.exercises.push(ex);
    }
    days.push(day);
  }
  return { days, weekCount };
}

// ───────────────────────── Report ─────────────────────────
function printReport(days: ParsedDay[], weekCount: number, warnings: Warning[]) {
  const pad = (s: string | number, n: number) => String(s).padStart(n);
  console.log(`\n${SHEET}: ${days.length} days, ${weekCount} weeks\n`);
  console.log("            " + Array.from({ length: weekCount }, (_, i) => pad(`W${i + 1}`, 6)).join("") + "   total");
  let sessions = 0, sets = 0;
  for (const d of days) {
    let row = 0;
    const cells = Array.from({ length: weekCount }, (_, i) => {
      const n = d.exercises.reduce((s, e) => s + (e.weeks.get(i + 1)?.length ?? 0), 0);
      if (n) sessions++;
      row += n;
      return pad(n || "–", 6);
    });
    sets += row;
    console.log(`Day ${d.position} ${d.name.padEnd(6)}${cells.join("")}   ${pad(row, 5)}`);
  }
  console.log(`\nSessions: ${sessions} of ${days.length * weekCount}   Sets: ${sets}   (– = skipped, no session)`);
  for (const d of days) {
    console.log(`\nDay ${d.position} · ${d.name}`);
    for (const e of d.exercises) {
      const muscles = e.secondaryMuscle ? `${e.primaryMuscle} / ${e.secondaryMuscle}` : e.primaryMuscle;
      console.log(`  ${e.letter}  ${e.name.padEnd(42)} ${muscles.padEnd(20)} ${e.targetSets} × ${e.repMin}–${e.repMax}`);
    }
  }
  if (warnings.length) {
    console.log(`\n⚠ ${warnings.length} warning(s):`);
    warnings.forEach((w) => console.log(`  ${w.cell}: ${w.message}`));
  } else {
    console.log("\nNo warnings.");
  }
}

// ───────────────────────── Writing ─────────────────────────
async function write(days: ParsedDay[], weekCount: number) {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.SUPABASE_SECRET_KEY;
  const email = process.env.ALLOWED_EMAIL?.toLowerCase();
  if (!url || !key || !email) throw new Error("Need NEXT_PUBLIC_SUPABASE_URL, SUPABASE_SECRET_KEY, ALLOWED_EMAIL in .env.local");

  // The secret key bypasses RLS, so we must set user_id ourselves.
  const db = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: users, error: uErr } = await db.auth.admin.listUsers();
  if (uErr) throw uErr;
  const user = users.users.find((u) => u.email?.toLowerCase() === email);
  if (!user) throw new Error(`No user for ${email}. Sign in to the app once first.`);
  const user_id = user.id;
  const must = <T>(res: { data: T | null; error: unknown }, what: string): T => {
    if (res.error) throw new Error(`${what}: ${JSON.stringify(res.error)}`);
    return res.data as T;
  };

  // 1. Exercise library (one row per unique name). weight_step and rest_seconds are left alone.
  const library = new Map<string, ParsedExercise>();
  for (const d of days) for (const e of d.exercises) {
    const prev = library.get(e.name);
    if (prev && (prev.primaryMuscle !== e.primaryMuscle || prev.secondaryMuscle !== e.secondaryMuscle)) {
      console.warn(`⚠ "${e.name}" has different muscles on different days; using the first.`);
    }
    if (!prev) library.set(e.name, e);
  }
  const exRows = must(
    await db.from("exercises").upsert(
      [...library.values()].map((e) => ({
        user_id, name: e.name, primary_muscle: e.primaryMuscle, secondary_muscle: e.secondaryMuscle,
      })),
      { onConflict: "user_id,name,variant" }, // variant defaults to '' (no variant)
    ).select("id,name"),
    "exercises",
  );
  const exId = new Map(exRows.map((r: { id: string; name: string }) => [r.name, r.id]));

  // 2. Mesocycle. Only new rows become active; an existing row keeps its status.
  const existing = must(
    await db.from("mesocycles").select("id,status").eq("user_id", user_id).eq("number", MESOCYCLE_NUMBER).maybeSingle(),
    "mesocycles select",
  ) as { id: string; status: string } | null;
  let mesoId: string;
  if (existing) {
    mesoId = existing.id;
    must(await db.from("mesocycles").update({ weeks: weekCount }).eq("id", mesoId), "mesocycles update");
  } else {
    const other = must(
      await db.from("mesocycles").select("number").eq("user_id", user_id).eq("status", "active").maybeSingle(),
      "active check",
    ) as { number: number } | null;
    if (other) console.warn(`⚠ Mesocycle ${other.number} is already active; importing ${MESOCYCLE_NUMBER} as done.`);
    const row = must(
      await db.from("mesocycles").insert({
        user_id, number: MESOCYCLE_NUMBER, weeks: weekCount, status: other ? "done" : "active",
      }).select("id").single(),
      "mesocycles insert",
    ) as { id: string };
    mesoId = row.id;
  }

  // 3. Workout days.
  const dayRows = must(
    await db.from("workout_days").upsert(
      days.map((d) => ({ user_id, mesocycle_id: mesoId, position: d.position, name: d.name })),
      { onConflict: "mesocycle_id,position" },
    ).select("id,position"),
    "workout_days",
  );
  const dayId = new Map(dayRows.map((r: { id: string; position: number }) => [r.position, r.id]));

  // 4. Day exercises: replace the plan for these days with the sheet's.
  must(await db.from("day_exercises").delete().in("workout_day_id", [...dayId.values()]), "day_exercises delete");
  must(
    await db.from("day_exercises").insert(
      days.flatMap((d) => d.exercises.map((e, i) => ({
        user_id, workout_day_id: dayId.get(d.position)!, exercise_id: exId.get(e.name)!,
        position: i + 1, target_sets: e.targetSets, rep_min: e.repMin, rep_max: e.repMax,
      }))),
    ),
    "day_exercises insert",
  );

  // 5. Sessions: one per day/week that has at least one logged set. Timestamps stay null.
  const sessionKeys = days.flatMap((d) =>
    Array.from({ length: weekCount }, (_, i) => i + 1)
      .filter((w) => d.exercises.some((e) => e.weeks.has(w)))
      .map((week) => ({ day: d, week })),
  );
  const sessRows = must(
    await db.from("sessions").upsert(
      sessionKeys.map(({ day, week }) => ({
        user_id, mesocycle_id: mesoId, workout_day_id: dayId.get(day.position)!, week,
      })),
      { onConflict: "workout_day_id,week" },
    ).select("id,workout_day_id,week"),
    "sessions",
  );
  const sessId = new Map(sessRows.map((r: { id: string; workout_day_id: string; week: number }) => [`${r.workout_day_id}:${r.week}`, r.id]));

  // 6. Set logs.
  const setRows = sessionKeys.flatMap(({ day, week }) => {
    const session_id = sessId.get(`${dayId.get(day.position)}:${week}`)!;
    return day.exercises.flatMap((e) => (e.weeks.get(week) ?? []).map((s) => ({
      user_id, session_id, exercise_id: exId.get(e.name)!,
      set_number: s.setNumber, weight_kg: s.weightKg, reps: s.reps,
    })));
  });
  must(await db.from("set_logs").upsert(setRows, { onConflict: "session_id,exercise_id,set_number" }), "set_logs");

  console.log(`\n✓ Wrote ${library.size} exercises, ${days.length} days, ${sessionKeys.length} sessions, ${setRows.length} sets for ${email}.`);
}

// ───────────────────────── Main ─────────────────────────
async function main() {
  try { process.loadEnvFile(".env.local"); } catch { /* env may come from the shell */ }
  const wb = new ExcelJS.Workbook();
  await wb.xlsx.readFile(FILE);
  const ws = wb.getWorksheet(SHEET);
  if (!ws) throw new Error(`Sheet "${SHEET}" not found in ${FILE}`);

  const warnings: Warning[] = [];
  const { days, weekCount } = parseSheet(ws, warnings);
  printReport(days, weekCount, warnings);

  if (DRY_RUN) console.log("\nDry run: nothing written.");
  else await write(days, weekCount);
}

main().catch((e) => { console.error(`\n✗ ${e instanceof Error ? e.message : e}`); process.exit(1); });
