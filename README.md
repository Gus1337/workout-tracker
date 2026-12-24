# Workout Tracker

A personal, offline-first iPhone app for logging gym sessions. SwiftUI, with Supabase (Postgres and
sign-in) as the backend.

- **Today**: next session, week progress, planned and freestyle logging, rest timer, "beat last time"
- **Plan**: weeks × days grid, day editor, start the next mesocycle
- **Exercises**: your exercises, and a catalogue of 1,216 to add from, with pictures and how-to steps
- **Stats**: sets per muscle, top weight per week
- **Settings**: default rest, gyms, sync status, sign out

It replaced a Next.js web app, last present in commit `a8a7ebc`.

## Install on an iPhone

1. `cp .env.example .env.local`, fill in the Supabase URL and publishable key, then run
   `ios/configure.sh`. It writes them to `ios/Config.local.xcconfig`, which is not in git.
2. Open `ios/Workout.xcodeproj` in Xcode. Under *Workout target → Signing & Capabilities*, choose your
   Apple ID as the team (add it first under *Xcode → Settings → Accounts*).
3. Connect the iPhone, turn on *Settings → Privacy & Security → Developer Mode*, select the phone in
   Xcode and press **Run**. If iOS blocks the app the first time, trust your Apple ID under
   *Settings → General → VPN & Device Management*.

With a free Apple account the app stops opening after 7 days: press **Run** again. Don't delete the
app first, or sets that haven't synced are lost.

To try it without an account, launch with the argument `-demo` for sample data.

## Supabase setup

Only needed for a new project.

1. **Run the schema.** In *SQL Editor*, run each file in `supabase/migrations/` in name order.
   Run a new migration **before** installing an app version that needs it. Otherwise Supabase
   rejects the new kind of write and it stays in the outbox.
2. **Allow your email.** Sign-ups from any other address are rejected by the database:
   ```sql
   insert into private.allowed_emails (email) values ('you@example.com');
   ```
3. **Create your user** under *Authentication → Users*. The app only signs in existing users.
4. **Allow the sign-in link.** Under *Authentication → URL Configuration → Redirect URLs*, add
   `com.gustavhillmann.workout://auth`. Request the link in the app and open it on the same iPhone.

The exercise pictures are in the private storage bucket `exercise-media`, which a migration creates:
`still/<id>.jpg` and `clip/<id>.gif`, where `<id>` is the catalogue id. They were uploaded once and are
not in git. Without them the app shows the exercise's initial instead.

Every table has `user_id default auth.uid()` and an RLS policy, so you can only read and write your
own rows. Supabase's built-in email sender allows only a few emails per hour.

## How it works

**Offline logging.** The phone keeps a full copy of your data:

- **snapshot**: everything pulled from Supabase
- **outbox**: writes not yet confirmed by Supabase, kept in order
- **view**: the snapshot with the outbox applied on top. Every screen renders from this.

Tapping ✓ saves the set to the outbox on the phone before it shows as saved, and it is sent when there
is a connection. Writes are upserts or deletes by a phone-generated id, so retries never create
duplicates. A write Supabase rejects stays in the outbox and is shown, never silently dropped.
Sign-out is blocked while anything is unsynced.

**Freestyle workouts.** With an active mesocycle they count toward its current week, but never move
"Next" or mark days skipped. Without one they show in Lifetime progress by date.

**Exercises.** Name + variant is unique, and each variant has its own history. Exercises can't be
deleted, because sets point at them. They are archived instead: hidden from the library and pickers,
with their history kept.

**Catalogue.** A read-only list shipped with the app, separate from your own exercises. Adding an entry
makes an exercise of your own that points back to it with `catalogue_id`; the name and muscles are then
yours to change. Several exercises can point at the same entry, for example the same lift on machines in
two gyms. The app downloads the pictures of your own exercises after a sync, so they show offline. Other
pictures download the first time you see them, and stay on the phone.

The list comes from [exercises-dataset](https://github.com/hasaneyldrm/exercises-dataset) (MIT, see
`catalogue-LICENSE.txt` next to the data), with names and muscles cleaned up. The pictures are
[© Gym visual](https://gymvisual.com/) and not covered by that licence: keep them private, unmodified
and credited.

## Tests

```bash
swift test --package-path ios/WorkoutCore
```
