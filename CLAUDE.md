# Workout Tracker

Single-user, offline-first iPhone app for logging gym sessions. SwiftUI, with Supabase (Postgres + email-link auth). Setup steps are in `README.md`.

**Tests:** `swift test --package-path ios/WorkoutCore`

## Architecture

- `ios/WorkoutCore`: Swift package with models, selectors, store and sync, and no UI.
  - `Store.swift`: `snapshot` (last pull) + `outbox` (unsynced writes) = `view`, which every screen renders.
  - `DataView.swift`: pure reads over the view. `Schedule.swift`: what is done, missed or next, and `weekOverview`: what Today's week card shows for each day. `Stats.swift`: totals, streak and activity.
  - `Actions.swift`: writes, queued in the outbox.
  - `Catalogue.swift`: the read-only exercise catalogue in `Resources/`. `Search.swift` ranks it and the user's own exercises.
  - `Library.swift`: the one list both are shown in, with its filters.
  - `MediaStore.swift`: exercise pictures, from the private `exercise-media` bucket, kept on the phone.
  - `BodyWeight.swift`: daily weights and their 7-day average.
- `ios/Workout`: the SwiftUI app. Files added to this folder join the build automatically; don't list them in the project file. Launch with `-demo` for sample data without signing in, or `-demo -health` to use the real Apple Health with it.
  - `Health.swift`: the only file that talks to Apple Health. `AppModel.weight` is what screens use.
- `ios/configure.sh` writes the Supabase URL and publishable key to `Config.local.xcconfig` (not in git) from `.env.local`.

**Domain:** a routine is a template of exercises with targets. The schedule says when to do which: a fixed week (a routine per weekday) or a rotation (a loop). A session comes from a routine or is freestyle (no routine), and counts as done once it has a logged set. Starting one from a routine copies its exercises into `session_exercises`, so editing a routine never changes past workouts.

## Conventions

- Screens read a `DataView` (via `WithData`) and write with `AppModel.perform { try $0.… }`, which saves, reports errors and syncs. Never call Supabase from a screen, so it works offline.
- Body weight lives only in Apple Health: never in the store, the outbox or Supabase. The app can delete only weights it added, and can't tell a refused read permission from having no weights.
- Inside a sheet, show errors locally: the app-wide alert can't open over it.
- Use the named colours in `Assets.xcassets`, e.g. `.textSecondary`, not `.secondary`. Blue means "you can act on this"; green means "done" or "improved", always with an arrow or check.
- Build lists from the shared pieces in `Components.swift`: `CardList` with a `CardTitle` per card, `ValueRow` for text with a value (it stacks at large text sizes), `Footnote`, and `.segmentedRow()` for a segmented picker.
- Exercise names wrap, never truncate. Don't put one in a navigation bar, which has room for one line only.
- Rules a screen needs (set prefill, what the exercise list shows) go in `WorkoutCore` with tests, not in the view.
- Derive state (next, missed, the round in progress, the week of a workout) in `DataView`; don't store it. Weeks start on Monday: use `DataView.calendar`, not `Calendar.current`.
- Only `settings.rotationSince` anchors the rotation. Call `keepRound()` before any edit of the loop, or workouts of earlier rounds count again.
- Generate ids on the phone with `RowID.new()`, except sets, which get ids derived from their session, exercise and number. Never change how those are derived: saved rows use them.
- Queue parents before children, and delete children explicitly before their parent.
- Exercises and routines are archived, never deleted. Show exercise names with `label`.
- An exercise and the entry it is linked to are one row, with the user's name and muscles. Join by `catalogue_id` or an equal name only, never by similar names.
- A gym filter shows the user's exercises for that gym or any gym, never catalogue entries they don't have, also in a search. Adding an entry never sets a gym.
- Never change or reuse a catalogue id: `exercises.catalogue_id` and the picture file names use them. Linking must not change an exercise's name or muscles.
- A catalogue entry's `secondary` counts half a set in Stats, so isolation lifts have none; `also` is only shown.
- Pictures are © Gym visual: never commit, crop or recolour them, and keep the credit on the catalogue screen.

## Database changes

- Add a new file in `supabase/migrations/`; don't edit old ones. New tables need `user_id default auth.uid()` and the "own rows" RLS policy.
- Update `Models.swift`. Rows with optional columns encode `nil` as `null` by hand; a new optional column must be added there too. Older local data must still load.
- Run the migration **before** installing the app version that needs it, or writes get stuck in the outbox.
- The mesocycle tables, and the columns for them in `sessions`, are unused leftovers. `SavedOp` in `Op.swift` still reads writes queued by app versions that used them.
- Never put the Supabase secret key in the app or in git: it bypasses RLS.
