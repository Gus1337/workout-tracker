"use client";

import { sync } from "@/lib/local/store";
import { useStore } from "@/lib/local/use-store";

/** Small status line: nothing when all is synced, otherwise how many writes are waiting. */
export function SyncBadge() {
  const { outbox, status, signedOut } = useStore();
  const failed = outbox.filter((o) => o.error);
  const waiting = outbox.length - failed.length;

  if (failed.length) {
    return (
      <button type="button" className="text-xs text-red-700" onClick={() => alert(failed.map((f) => f.error).join("\n"))}>
        ● {failed.length} not accepted by server · tap for details
      </button>
    );
  }
  if (!waiting) return null;
  const label = `${waiting} change${waiting === 1 ? "" : "s"} saved on phone`;
  if (signedOut) return <p className="text-xs text-red-700">● {label} · sign in to sync</p>;
  return (
    <button type="button" className="text-xs text-dusk" onClick={() => void sync()}>
      ● {label}{status === "offline" ? " · offline, will sync" : status === "syncing" ? " · syncing…" : ""}
    </button>
  );
}
