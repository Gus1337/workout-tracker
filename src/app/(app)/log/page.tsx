import { Suspense } from "react";
import { LogSession } from "./log-session";

// Static shell; everything inside is rendered on the phone from local data,
// so the screen works with no signal.
export default function LogPage() {
  return (
    <Suspense>
      <LogSession />
    </Suspense>
  );
}
