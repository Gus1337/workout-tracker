"use client";

import { useEffect, useSyncExternalStore } from "react";
import { getServerState, getState, start, subscribe } from "./store";

/** Subscribe to the local store. Starts loading + syncing on first use. */
export function useStore() {
  useEffect(() => void start(), []);
  return useSyncExternalStore(subscribe, getState, getServerState);
}
