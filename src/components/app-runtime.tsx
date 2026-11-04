"use client";

import { useEffect } from "react";
import { useStore } from "@/lib/local/use-store";

/**
 * Mounted once for all signed-in screens:
 *  - registers the service worker (production only; it would fight dev hot reload)
 *  - sends you to /login if the session is really gone (not merely offline).
 *    Unsynced sets survive this: they stay in IndexedDB and sync after signing in.
 */
export function AppRuntime() {
  const { signedOut } = useStore();

  useEffect(() => {
    if (process.env.NODE_ENV !== "production" || !("serviceWorker" in navigator)) return;
    navigator.serviceWorker.register("/sw.js", { scope: "/" }).catch(() => {});
  }, []);

  useEffect(() => {
    if (signedOut) window.location.replace("/login");
  }, [signedOut]);

  return null;
}
