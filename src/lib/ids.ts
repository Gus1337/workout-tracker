/**
 * A planned session and its sets get the same id on every device, so logging the same slot
 * twice while offline merges instead of breaking a unique constraint.
 * MUST match ios/WorkoutCore/Sources/WorkoutCore/RowID.swift; both test suites check the same
 * example values.
 */
const NAMESPACE = "6f1d3c52-8a0b-4e57-9c1e-2b7a54d0e913";

export const plannedSessionId = (dayId: string, week: number) => uuidV5(`session:${dayId}:${week}`);

export const setId = (sessionId: string, exerciseId: string, setNumber: number) =>
  uuidV5(`set:${sessionId}:${exerciseId}:${setNumber}`);

/** Name-based UUID (RFC 9562, version 5). */
async function uuidV5(name: string) {
  const namespace = NAMESPACE.replaceAll("-", "").match(/../g)!.map((h) => parseInt(h, 16));
  const data = new Uint8Array([...namespace, ...new TextEncoder().encode(name)]);
  const b = new Uint8Array(await crypto.subtle.digest("SHA-1", data)).slice(0, 16);
  b[6] = (b[6] & 0x0f) | 0x50;
  b[8] = (b[8] & 0x3f) | 0x80;
  const hex = [...b].map((x) => x.toString(16).padStart(2, "0")).join("");
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join("-");
}
