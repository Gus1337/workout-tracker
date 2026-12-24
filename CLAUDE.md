# Workout Tracker

Single-user, mobile-first, offline-first PWA for logging gym sessions. Setup, import and deploy steps are in `README.md`.

**Stack:** Next.js 16 (App Router), React 19, TypeScript, Tailwind 4, Supabase (Postgres + email-code auth), IndexedDB via `idb-keyval`, Vitest, Vercel.

**Commands:** `npm run dev`, `npm test`, `npm run lint`, `npx next typegen && npx tsc --noEmit` (typegen creates `PageProps`/`LayoutProps`; without it `tsc` fails).

## Architecture

The server only handles auth and serves static page shells. All data is read and written on the phone:

- `src/lib/local/store.ts`: `snapshot` (last pull) + `outbox` (unsynced writes) = `view`, which every screen renders.
- `src/lib/selectors.ts`: pure reads over the view.
- `src/lib/plan-actions.ts`, `src/lib/session-actions.ts`: writes, via `enqueue()`.
- `public/sw.js`: caches the app pages for offline use.
- `src/proxy.ts`: Next 16's middleware; refreshes the session and redirects to `/login`.

**Domain:** a mesocycle has weeks × days, and each day has planned exercises. A session is either planned (day + week) or freestyle (no day). A session counts as done once it has a logged set.

## iOS app

- `ios/WorkoutCore`: Swift package with models, selectors, store and sync, and no UI. Run its tests with `swift test` from that folder.
- `ios/Workout`: the SwiftUI app. Files added to this folder join the build automatically; don't list them in the project file. Launch with `-demo` for sample data without signing in.
- Screens read a `DataView` (via `WithData`) and write with `AppModel.perform { try $0.… }`, which saves, reports errors and syncs. Inside a sheet, show errors locally: the app-wide alert can't open over it.
- Rules a screen needs (set prefill, picker order) go in `WorkoutCore` with tests, not in the view.
- `ios/configure.sh` writes the Supabase URL and publishable key to `Config.local.xcconfig` (not in git) from `.env.local`.

Both apps share the same Supabase data, so keep these in step:

- `RowID.swift` ↔ `src/lib/ids.ts`: ids of planned sessions and sets must be identical in both.
- `Models.swift` ↔ `src/lib/types.ts` and the migrations. Rows with optional columns encode `nil` as `null` by hand; a new optional column must be added there too.
- Changes to selector rules (next slot, volume, progress) go in both `DataView.swift` and `selectors.ts`.

## Conventions

- Next.js 16 has breaking changes. Read the relevant guide in `node_modules/next/dist/docs/` before writing Next.js code.
- Never read or write app data in Supabase directly from a screen. Use selectors and `enqueue()`, so it works offline.
- Generate ids on the client with `newId()`, except planned sessions and sets, which use `src/lib/ids.ts`. Queue parents before children, and delete children explicitly before their parent.
- Derive state (next slot, skipped, current week) in selectors; don't store it.
- Keep pages as static shells: put ids in the query string (`/log?session=<id>`), not in dynamic routes, and wrap `useSearchParams` in `Suspense`. Add new pages to `PAGES` in `sw.js`.
- Exercises are archived, never deleted. Show their names with `exerciseLabel()`.
- Style with the colour tokens in `globals.css` (`bg-card`, `text-dusk`, `bg-prussian`, …). Light mode only.

## Database changes

- Add a new file in `supabase/migrations/`; don't edit old ones. New tables need `user_id default auth.uid()` and the "own rows" RLS policy.
- Update `types.ts`, `TABLES` in `store.ts` (new tables), and the `normalize` defaults there (new columns), so older local data still loads.
- Run the migration **before** deploying the code that needs it, or writes get stuck in the outbox.
- `SUPABASE_SECRET_KEY` bypasses RLS. It is for the local import script only: never commit it or add it to Vercel.
