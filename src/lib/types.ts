// Row shapes as stored locally and in Supabase (user_id omitted: the DB fills it in).

export type Exercise = {
  id: string;
  name: string;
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

export type Session = {
  id: string;
  mesocycle_id: string;
  workout_day_id: string;
  week: number;
  started_at: string | null;
  finished_at: string | null;
};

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
};
export type Table = keyof Tables;

export type Snapshot = { [T in Table]: Tables[T][] } & {
  settings: Settings | null;
  fetchedAt: number;
};
