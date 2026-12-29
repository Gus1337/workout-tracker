# Workout Tracker

A personal, offline-first iPhone app for logging gym sessions. SwiftUI, with Supabase (Postgres and
sign-in) as the backend.

- **Today**: what is up, this week's progress, logging from a routine or freestyle, rest timer, "beat last time",
  body weight from Apple Health
- **Plan**: your own routines, and a schedule: a fixed week or a rotation
- **Exercises**: one list of your exercises and a catalogue of 1,216, by gym, muscle or equipment, with pictures
  and how-to steps
- **Stats**: sets per muscle against the schedule, top weight per week, every logged workout
- **Settings**: light or dark theme, default rest, gyms, sync status, sign out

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

To try it without an account, launch with the argument `-demo` for sample data. Its weights are made up; add
`-health` to use the real Apple Health there too, for example to test permissions in the simulator.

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

**Routines.** A routine is a template: exercises in order, with sets and a rep range. Logging the first
set of a workout copies them into it, so changing the routine later leaves past workouts as they were.
Routines are archived, not deleted.

**Schedule.** One of two kinds; both keep their setup when you switch.

- *Fixed week*: each weekday has a routine or is a rest day. A missed one can still be done later that
  week. A workout ticks off its own day first, then the earliest open day with the same routine.
- *Rotation*: a loop of routines, with repeats and rest days, done on whichever days you train. The next
  one waits until you do it. Training another one in the loop ticks off its place. When all are done, the
  next round starts. A rest day is one day off after the workout before it.

Anything else, freestyle workouts included, counts as extra. Only the setup is stored: what is done,
missed or next follows from the logged workouts, so correcting one also corrects the schedule.

**Weeks** run Monday to Sunday and follow from the date of a workout. Before routines, the app had
mesocycles. Their tables and columns are still in the database, but nothing reads or writes them.

**Exercises.** Name + variant is unique, and each variant has its own history. Exercises can't be
deleted, because sets point at them. They are archived instead: hidden from the list, with their
history kept.

An exercise has a home gym, or is for any gym. Choosing a gym in the list shows your exercises there and those
for any gym. Catalogue exercises you haven't added are then hidden, because the app can't know which gym has
them. When you pick an exercise of another gym during a workout, the app offers to set one up for this gym, so
each machine keeps its own weights.

**Catalogue.** A read-only list shipped with the app. It is listed together with your own exercises; one you
have shows as yours only. Adding an entry, on its page or by picking it for a workout or routine, makes an
exercise of your own that points back to it with `catalogue_id`; the name and muscles are then yours to
change. Several exercises can point at the same entry, for example the same lift on machines in two gyms.
The app downloads the pictures of your own exercises after a sync, so they show offline. Other pictures
download the first time you see them, and stay on the phone.

The list comes from [exercises-dataset](https://github.com/hasaneyldrm/exercises-dataset) (MIT, see
`catalogue-LICENSE.txt` next to the data), with names and muscles cleaned up. The pictures are
[© Gym visual](https://gymvisual.com/) and not covered by that licence: keep them private, unmodified
and credited.

**Body weight.** Kept in Apple Health and nowhere else, so there is no copy in Supabase. The app shows weights
from every source and adds the ones you log. It can only delete its own; delete others in the Health app.
The graph has a dot per day (the average of that day's readings) and a line with the 7-day average. Changes
are measured on the line, so one heavy day hardly counts.

When you connect, allow both reading and writing, and choose all recorded data if iOS asks, or the graph
starts 30 days ago. iOS doesn't tell an app that reading was refused: it just finds no weights. Change it later
under *Settings → Apps → Health → Data Access & Devices → Workout*.

## Tests

```bash
swift test --package-path ios/WorkoutCore
```
