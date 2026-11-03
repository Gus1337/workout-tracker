"use client";

import { signOut } from "@/app/login/actions";
import { clearLocal } from "@/lib/local/store";

/** Clears this phone's local copy first, and refuses while sets are still unsynced. */
export function SignOutButton() {
  async function onClick() {
    try {
      await clearLocal();
    } catch (e) {
      alert(`Not signing out: ${(e as Error).message}. Connect to the internet and try again.`);
      return;
    }
    await signOut();
  }
  return (
    <button type="button" onClick={onClick} className="h-12 w-full rounded-2xl border border-lavender text-prussian">
      Sign out
    </button>
  );
}
