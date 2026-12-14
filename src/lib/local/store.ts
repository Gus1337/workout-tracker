/**
 * Local-first data store.
 *
 *  snapshot  – last full copy of the user's data pulled from Supabase (IndexedDB)
 *  outbox    – writes not yet confirmed by Supabase, in order (IndexedDB)
 *  view      – snapshot with the outbox applied on top; what the UI renders
 *
 * Writes are persisted to the outbox *before* the UI shows them as saved, then
 * flushed in order whenever the network allows. Every write is an upsert/delete
 * by a client-generated id, so retrying a write is always safe.
 */
import { createStore, get, set, del, type UseStore } from "idb-keyval";
import { createClient } from "@/lib/supabase/client";
import type { Exercise, Session, Settings, Snapshot, Table, Tables } from "@/lib/types";

/** user_settings is a single row keyed by user_id (filled in by the DB), not by id. */
type OpTable = Table | "user_settings";
type OpRow<T extends OpTable> = T extends Table ? Tables[T] : Settings & { id: "settings" };

export type Op<T extends OpTable = OpTable> = {
  seq: number;
  table: T;
  kind: "upsert" | "delete";
  row: OpRow<T>;
  attempts: number;
  /** Set when Supabase rejected the write for a non-transient reason. Kept, never dropped. */
  error?: string;
};

export type SyncStatus = "idle" | "syncing" | "offline";

export type State = {
  loaded: boolean;
  snapshot: Snapshot | null;
  outbox: Op[];
  view: Snapshot | null;
  status: SyncStatus;
  lastPullAt: number | null;
  signedOut: boolean;
};

const TABLES: Table[] = [
  "exercises", "mesocycles", "workout_days", "day_exercises", "sessions", "set_logs", "gyms", "session_exercises",
];
const PULL_EVERY_MS = 60_000;
const RETRY_EVERY_MS = 15_000;

const INITIAL: State = {
  loaded: false, snapshot: null, outbox: [], view: null, status: "idle", lastPullAt: null, signedOut: false,
};
let state: State = INITIAL;
const listeners = new Set<() => void>();

// ───────────────────────── State plumbing ─────────────────────────
function applyOp(snap: Snapshot, op: Op): Snapshot {
  if (op.table === "user_settings") {
    const { rest_seconds } = op.row as Settings;
    return { ...snap, settings: { rest_seconds } };
  }
  const rows = snap[op.table] as { id: string }[];
  const rest = rows.filter((r) => r.id !== op.row.id);
  return { ...snap, [op.table]: op.kind === "upsert" ? [...rest, op.row] : rest };
}

function setState(patch: Partial<State>) {
  state = { ...state, ...patch };
  if ("snapshot" in patch || "outbox" in patch) {
    state.view = state.snapshot ? state.outbox.reduce(applyOp, state.snapshot) : null;
  }
  listeners.forEach((l) => l());
}

export function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}
export const getState = () => state;
export const getServerState = () => INITIAL;

// ───────────────────────── Persistence ─────────────────────────
let kv: UseStore | null = null;
const store = () => (kv ??= createStore("workout-tracker", "kv"));
// idb-keyval serialises transactions per store, so writes land in call order.
const persistOutbox = () => set("outbox", state.outbox, store());
const persistSnapshot = () => set("snapshot", state.snapshot, store());

/**
 * A snapshot saved by an older app version lacks newer tables and columns. Fill them in so
 * the app works offline before its first pull (which replaces the snapshot entirely).
 */
function normalize(snap: Snapshot): Snapshot {
  const out = { ...snap };
  const tables = out as Record<Table, unknown[] | undefined>;
  for (const t of TABLES) tables[t] ??= [];
  out.exercises = out.exercises.map(withExerciseDefaults);
  out.sessions = out.sessions.map(withSessionDefaults);
  return out;
}

const withExerciseDefaults = (e: Exercise): Exercise => ({
  ...e, variant: e.variant ?? "", gym_id: e.gym_id ?? null, archived: e.archived ?? false,
});
const withSessionDefaults = (s: Session): Session => ({ ...s, gym_id: s.gym_id ?? null });

/** The same defaults for rows still queued by an older app version. */
function normalizeOp(op: Op): Op {
  if (op.kind !== "upsert") return op;
  if (op.table === "exercises") return { ...op, row: withExerciseDefaults(op.row as Exercise) };
  if (op.table === "sessions") return { ...op, row: withSessionDefaults(op.row as Session) };
  return op;
}

// ───────────────────────── Public API ─────────────────────────
let started = false;

/** Load local data and start background sync. Idempotent; call once on app mount. */
export async function start() {
  if (started) return;
  started = true;
  const [snapshot, outbox] = await Promise.all([
    get<Snapshot>("snapshot", store()),
    get<Op[]>("outbox", store()),
  ]);
  setState({ loaded: true, snapshot: snapshot ? normalize(snapshot) : null, outbox: (outbox ?? []).map(normalizeOp) });

  // Ask the browser not to evict our data under storage pressure.
  navigator.storage?.persist?.().catch(() => {});

  window.addEventListener("online", () => void sync());
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible") void sync();
  });
  setInterval(() => {
    if (state.outbox.length || Date.now() - (state.lastPullAt ?? 0) > PULL_EVERY_MS) void sync();
  }, RETRY_EVERY_MS);
  void sync({ pull: true });
}

/** Queue a write. Resolves once it is durable on the device (not when it reaches Supabase). */
export async function enqueue<T extends OpTable>(table: T, kind: Op["kind"], row: OpRow<T>) {
  const op: Op = { seq: nextSeq(), table, kind, row, attempts: 0 };
  // Collapse repeated writes to the same row, keeping the original queue position
  // so a set is never sent before the session it belongs to.
  const i = state.outbox.findIndex((o) => o.table === table && o.row.id === row.id);
  const outbox = i === -1 ? [...state.outbox, op] : state.outbox.map((o, j) => (j === i ? op : o));
  setState({ outbox });
  await persistOutbox();
  void sync();
}

/** Wipe local data (on sign-out). Refuses while writes are unsynced. */
export async function clearLocal() {
  if (state.outbox.length) throw new Error(`${state.outbox.length} change(s) not synced yet`);
  await Promise.all([del("snapshot", store()), del("outbox", store())]);
  setState({ snapshot: null, outbox: [], lastPullAt: null });
}

let seqCounter = 0;
function nextSeq() {
  return Date.now() * 1000 + (seqCounter++ % 1000);
}

export const newId = () => crypto.randomUUID();

// ───────────────────────── Sync engine ─────────────────────────
let syncing = false;
let again = false;

export async function sync(opts: { pull?: boolean } = {}) {
  if (!state.loaded) return;
  if (syncing) {
    again = true;
    return;
  }
  syncing = true;
  setState({ status: "syncing" });
  try {
    const supabase = createClient();
    // An auth *error* (e.g. token refresh failed with no signal) means offline, not signed out.
    const { data, error } = await supabase.auth.getSession();
    if (error) {
      setState({ status: "offline" });
      return;
    }
    if (!data.session) {
      setState({ status: "offline", signedOut: true });
      return;
    }
    if (state.signedOut) setState({ signedOut: false });

    const flushed = await flush(supabase);
    if (flushed === "offline") {
      setState({ status: "offline" });
      return;
    }
    const due = opts.pull || !state.snapshot || Date.now() - (state.lastPullAt ?? 0) > PULL_EVERY_MS;
    if (due) {
      const ok = await pull(supabase);
      if (!ok) {
        setState({ status: "offline" });
        return;
      }
    }
    setState({ status: "idle" });
  } finally {
    syncing = false;
    if (again) {
      again = false;
      void sync();
    }
  }
}

type Client = ReturnType<typeof createClient>;

/** A failed request is transient (retry later) unless the server clearly rejected the data. */
function isTransient(status: number) {
  return !status || status >= 500 || status === 401 || status === 408 || status === 429;
}

/**
 * Send the outbox in order. A write can depend on one queued *after* it: e.g. a gym created
 * mid-workout, then set on the session whose upsert sits earlier in the queue (collapsing
 * keeps the original position). It fails the foreign key once, so while a pass both applies
 * and rejects writes, run another; a rejection that persists stays flagged.
 */
async function flush(supabase: Client): Promise<"ok" | "offline"> {
  for (let pass = 0; pass < 5; pass++) {
    const result = await flushOnce(supabase);
    if (result === "offline") return "offline";
    if (!result.applied || !result.rejected) break;
  }
  return "ok";
}

async function flushOnce(supabase: Client): Promise<"offline" | { applied: number; rejected: number }> {
  let applied = 0;
  let rejected = 0;
  for (const op of [...state.outbox]) {
    const query = supabase.from(op.table);
    const res =
      op.table === "user_settings"
        ? await query.upsert({ rest_seconds: (op.row as Settings).rest_seconds } as never, { onConflict: "user_id" })
        : op.kind === "upsert"
          ? await query.upsert(op.row as never, { onConflict: "id" })
          : await query.delete().eq("id", op.row.id);

    if (!res.error) {
      // Applied on the server: fold it into the snapshot and drop it from the outbox.
      const snapshot = state.snapshot ? applyOp(state.snapshot, op) : state.snapshot;
      setState({ snapshot, outbox: state.outbox.filter((o) => o.seq !== op.seq) });
      await Promise.all([persistOutbox(), persistSnapshot()]);
      applied++;
      continue;
    }
    if (isTransient(res.status)) return "offline";

    // Rejected (e.g. constraint violation). Keep it visible; never silently drop a set.
    rejected++;
    setState({
      outbox: state.outbox.map((o) =>
        o.seq === op.seq ? { ...o, attempts: o.attempts + 1, error: res.error.message } : o,
      ),
    });
    await persistOutbox();
  }
  return { applied, rejected };
}

async function fetchAll<T extends Table>(supabase: Client, table: T): Promise<Tables[T][] | null> {
  const PAGE = 1000; // PostgREST's default max rows per request
  const rows: Tables[T][] = [];
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await supabase.from(table).select("*").order("id").range(from, from + PAGE - 1);
    if (error) return null;
    rows.push(...(data as Tables[T][]));
    if (data.length < PAGE) return rows;
  }
}

async function pull(supabase: Client): Promise<boolean> {
  const [tables, settings] = await Promise.all([
    Promise.all(TABLES.map((t) => fetchAll(supabase, t))),
    supabase.from("user_settings").select("rest_seconds").maybeSingle(),
  ]);
  if (tables.some((t) => t === null)) return false;
  const snapshot = Object.fromEntries(TABLES.map((t, i) => [t, tables[i]])) as unknown as Snapshot;
  snapshot.settings = settings.data ?? null;
  snapshot.fetchedAt = Date.now();
  setState({ snapshot, lastPullAt: Date.now() });
  await persistSnapshot();
  return true;
}
