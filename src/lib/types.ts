// Row shapes as stored locally and in Supabase (user_id omitted: the DB fills it in).

export type Exercise = {
  id: string;
  name: string;
  /** Machine / brand / gym, e.g. "Hammer Strength". '' when none. Part of the unique key. */
  variant: string;
  /** Home gym: the picker lists these first when training there. */
  gym_id: string | null;
  /** Hidden from the library and pickers; history is kept. */
  archived: boolean;
  primary_muscle: string;
  secondary_muscle: string | null;
  weight_step: number;
  rest_seconds: number | null;
};

export type Mesocycle = {
  id: string;
  number: number;
  weeks: number;
  started_at: string | null;
  status: "active" | "done";
};

export type WorkoutDay = { id: string; mesocycle_id: string; position: number; name: string };

export type DayExercise = {
  id: string;
  workout_day_id: string;
  exercise_id: string;
  position: number;
  target_sets: number;
  rep_min: number;
  rep_max: number;
};

export type Gym = { id: string; name: string };

/**
 * planned:   mesocycle + week + day
 * freestyle: no day; mesocycle + week when it counts toward a mesocycle, else all null
 */
export type Session = {
  id: string;
  mesocycle_id: string | null;
  workout_day_id: string | null;
  week: number | null;
  gym_id: string | null;
  started_at: string | null;
  finished_at: string | null;
};

/** An exercise added to a freestyle session (its order before any set exists). */
export type SessionExercise = { id: string; session_id: string; exercise_id: string; position: number };

export type SetLog = {
  id: string;
  session_id: string;
  exercise_id: string;
  set_number: number;
  weight_kg: number;
  reps: number;
  logged_at: string | null;
};

export type Settings = { rest_seconds: number };

export type Tables = {
  exercises: Exercise;
  mesocycles: Mesocycle;
  workout_days: WorkoutDay;
  day_exercises: DayExercise;
  sessions: Session;
  set_logs: SetLog;
  gyms: Gym;
  session_exercises: SessionExercise;
};
export type Table = keyof Tables;

export type Snapshot = { [T in Table]: Tables[T][] } & {
  settings: Settings | null;
  fetchedAt: number;
};
