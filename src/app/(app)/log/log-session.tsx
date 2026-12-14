"use client";

import { useSearchParams } from "next/navigation";
import { useStore } from "@/lib/local/use-store";
import { index } from "@/lib/selectors";
import { FreestyleLogger } from "./freestyle-logger";
import { Message } from "./log-parts";
import { PlannedLogger } from "./planned-logger";

/**
 * /log?day=<id>&week=<n>  a planned day slot (the session is created with the first set)
 * /log?session=<id>       an existing session: freestyle, or planned (opens its slot)
 *
 * Both stay on /log so the offline shell covers them. Loggers are keyed by what they log:
 * a search-param change reuses this component, and hidden routes keep their state.
 */
export function LogSession() {
  const params = useSearchParams();
  const { loaded, view } = useStore();

  if (!loaded) return <Message>Loading…</Message>;
  if (!view) return <Message>No data on this phone yet. Open the app once with signal to download your plan.</Message>;
  const ix = index(view);

  const sessionId = params.get("session");
  if (sessionId) {
    const session = ix.session.get(sessionId);
    if (!session) return <Message>Workout not found.</Message>;
    if (!session.workout_day_id) return <FreestyleLogger key={session.id} view={view} session={session} />;
    const day = ix.day.get(session.workout_day_id);
    if (!day || !session.week) return <Message>Session not found.</Message>;
    return <PlannedLogger key={`${day.id}:${session.week}`} view={view} day={day} week={session.week} />;
  }

  const dayId = params.get("day") ?? "";
  const week = Number(params.get("week"));
  const day = ix.day.get(dayId);
  if (!day || !Number.isInteger(week) || week < 1) return <Message>Session not found.</Message>;
  return <PlannedLogger key={`${dayId}:${week}`} view={view} day={day} week={week} />;
}
