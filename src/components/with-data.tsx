"use client";

import { useStore } from "@/lib/local/use-store";
import type { Snapshot } from "@/lib/types";

/** Renders children with the local data view, or a placeholder while there is none yet. */
export function WithData({ children }: { children: (v: Snapshot) => React.ReactNode }) {
  const { loaded, view, status, signedOut } = useStore();
  if (!loaded) return null;
  if (!view) {
    return (
      <p className="px-6 pt-24 text-dusk">
        {signedOut ? "Signed out." : status === "offline" ? "Offline, and this phone has no data yet. Open the app once with signal." : "Downloading your plan…"}
      </p>
    );
  }
  return <>{children(view)}</>;
}
