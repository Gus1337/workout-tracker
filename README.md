# Workout Tracker

A personal, mobile-first PWA for logging gym sessions. It replaces the Excel tracker.
Built with Next.js (App Router), TypeScript, Tailwind and Supabase, and deployed on Vercel.

Screens: **Today** (next session, week progress), **Log** (one exercise at a time, steppers,
rest timer, "beat last time"), **Plan** (weeks × days grid, plan editor, start next mesocycle),
**Stats** (sets per muscle, logged vs planned) and **Progress** (top weight per week).
Everything works offline; see "How offline logging works".

## Local setup

```bash
npm install
cp .env.example .env.local   # then fill in values (see below)
npm run dev                  # http://localhost:3000
```

Personal files live in `data/`, which is gitignored:

- `data/Workout_Tracker.xlsx`: the source workbook for the one-time import
- `data/Workout Tracker App.pdf`: the design reference (prototype screens)

## Environment variables

| Variable | Where | Purpose |
|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | local + Vercel | Supabase project URL |
| `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` | local + Vercel | `sb_publishable_…` key (safe in the browser; RLS protects data) |
| `ALLOWED_EMAIL` | local + Vercel | The only email the app will send a sign-in code to |
| `SUPABASE_SECRET_KEY` | local only | `sb_secret_…` key, used by the import script. It bypasses RLS: **never** add it to Vercel or commit it |

## Supabase project setup

1. **Create a project** at [supabase.com](https://supabase.com). Copy the URL and keys from
   *Project Settings → API Keys* into `.env.local`.
2. **Run the schema.** Open *SQL Editor → New query*, then paste and run each file in
   `supabase/migrations/` in name order:
   - `20261103000001_init.sql`: tables, indexes, RLS policies and a sign-up allowlist trigger
   - `20261215000001_freestyle.sql`: freestyle workouts, gyms and exercise variants
   - `20261216000001_exercise_archive.sql`: archiving exercises in the library

   (With the Supabase CLI you can run `supabase link` and then `supabase db push`.)
   **Run a new migration before deploying the app version that needs it.** Otherwise Supabase
   rejects the new kind of write and it stays (red) in the outbox.
3. **Allow your email.** In the SQL Editor, run:
   ```sql
   insert into private.allowed_emails (email) values ('you@example.com');
   ```
   Sign-ups from any other address are rejected by the database, even if someone calls the
   Supabase API directly. Your address isn't in the migration, so it stays out of git.
4. **Set the auth URLs.** Under *Authentication → URL Configuration*:
   - Site URL: `http://localhost:3000` for now (switch it to the Vercel URL in step 6)
   - Redirect URLs: `http://localhost:3000/**` (plus the Vercel URL later)
5. **Edit the email templates.** Under *Authentication → Emails*, edit both **Magic Link** and
   **Confirm signup** so the email contains a code as well as a link:
   ```html
   <h2>Sign in to Workout</h2>
   <p>Your code: <strong style="font-size:24px;letter-spacing:4px">{{ .Token }}</strong></p>
   <p><a href="{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=email">Or tap here to sign in</a></p>
   ```
   **Why a code?** On iPhone, an app added to the home screen has its own cookie storage, separate
   from Safari. A magic link from Mail always opens in Safari, so it would sign in Safari, not the
   home-screen app. Typing the code into the app signs in the app itself.

### How auth works

- `/login` sends a one-time code, but only if the email matches `ALLOWED_EMAIL`.
- `src/proxy.ts` (Next 16's renamed middleware) refreshes the session cookie on every request and
  redirects signed-out users to `/login`.
- Every table has `user_id default auth.uid()` and an RLS policy `user_id = auth.uid()`, so the
  browser can only ever read and write your rows.
- Supabase's built-in email sender is rate-limited to a few emails per hour. That's fine for one
  user, but don't spam "Send code".

## Importing Mesocycle 35 from Excel

One-time setup that makes Mesocycle 35 the app's starting point. Only the sheet
**"Mesocycle 35"** is read; older history stays in Excel.

**Prerequisites:** sign in to the app once, so your user exists, and put the workbook at
`data/Workout_Tracker.xlsx`.

```bash
npm run import -- --dry-run   # parse and print the report, write nothing
npm run import                # write to Supabase (uses SUPABASE_SECRET_KEY)
```

**What it creates:**
- Mesocycle 35, status `active`, 5 weeks
- 4 days: Upper / Lower / Upper / Lower
- The exercise library (unique by name)
- Each day's plan: order, target sets, rep range
- One session per day/week that has logged values. Empty day/weeks are skipped, so no session.
  Session timestamps are null because the sheet has no dates.

**How it reads the sheet:**
- Columns are found from the header labels (`EXERCISE`, `SETS`, `WEEK n`, `kg`, `reps`), not hard-coded.
- Merged header cells count once, and the first matching header label wins.
- Weights such as `"31,25"` are read as 31.25. The rep range that Excel stored as a date
  (5 Oct) is read as 5–10.
- If fewer cells are filled than the target sets, only those sets are imported.
  A kg cell without reps (or the reverse) is skipped and listed as a warning.

**Safe to re-run:** every write is an upsert on a natural key, so nothing is duplicated.
Re-running resets Mesocycle 35's *plan* to match the sheet, but never touches sessions logged in the app.

## Freestyle workouts, gyms and variants

- **Freestyle workout** (Today): start a workout with no plan, add exercises as you go (search
  the library or create one inline), and log sets as usual. It is created at Start, can be
  resumed from Today until you finish it, and finishing with nothing logged discards it.
  It lives at `/log?session=<id>`, so the offline shell already covers it.
- **Counting:** with an active mesocycle, a freestyle workout counts toward its current week:
  its sets show in Stats volume, Today's "sets logged" and the Mesocycle progress view. It never
  moves "Next" or marks days skipped. With no active mesocycle it is stored on its own and shows
  in Lifetime progress by date.
- **Date and gym:** every workout (planned or freestyle) has an editable date and a gym. The
  gym defaults to the last one used. Manage gyms in Settings, or add one from any gym picker.
- **Variants:** an exercise can have a variant (e.g. `Chest press · Hammer Strength`) and a
  home gym. Name + variant is unique, and each variant has its own history. The picker lists
  the current gym's machines first.
- **Exercise library** (Stats → All exercises, at `/exercise`): every exercise, searchable and
  filterable by muscle, with its best set. Create exercises there; open one for its progress
  and tap **Edit** to change it. Exercises can't be deleted (sets point at them), so they are
  **archived** instead: hidden from the library and pickers, history kept, restorable.
- **"Last time"** is the most recently started session with that exercise, planned or freestyle.
- Not supported yet: supersets, targets for freestyle exercises, saving a freestyle workout as
  a plan day, and adding extra exercises to a planned day's session.

## How offline logging works

The phone keeps a full local copy of your data in IndexedDB (`src/lib/local/store.ts`):

- **snapshot**: everything pulled from Supabase, refreshed every minute while online
- **outbox**: writes not yet confirmed by Supabase, kept in order
- **view**: the snapshot with the outbox applied on top. Every screen renders from this,
  so "last time" and "beat last time" work offline and include sets you just logged.

Tapping ✓ writes the set to the outbox on the phone *before* it shows as saved. The outbox drains
to Supabase whenever the app is open with a connection (on launch, when it regains focus, on the
`online` event, and every 15 s while anything is pending). Every write is an upsert or delete by a
phone-generated id, so retries never create duplicates. If Supabase rejects a write outright, it
stays in the outbox and shows in red, so it is never silently dropped. Sign-out is blocked while
anything is unsynced.

## Offline / PWA

- `src/app/manifest.ts` sets standalone display, theme colours and icons. The icons are
  generated by `node scripts/make-icons.mjs` into `public/icons/`.
- `public/sw.js` is a hand-written service worker, registered in production only:
  - app pages are served from cache and refreshed in the background
  - hashed `/_next/static` files are cache-first
  - `/login` and `/auth/*` always go to the network
  - Supabase requests are never intercepted
- On install it precaches every app page plus the JS, CSS and fonts each one needs, so the
  app opens with no signal from the very first offline launch.
- To test locally: `npm run build && npm start`, sign in, then go offline in DevTools and
  reload. (`npm run dev` deliberately skips the service worker.)
- `npm test` runs the selector unit tests (Vitest): progress, volume, "Next" and freestyle ordering.

## iOS app

A native SwiftUI app in `ios/`, using the same Supabase data and with the same features as the web app:
planned and freestyle logging, plan, exercise library, stats and settings. The rest timer also sends a
notification when the phone is locked.

1. Run `ios/configure.sh` once. It copies the Supabase URL and publishable key from `.env.local`.
2. Open `ios/Workout.xcodeproj` in Xcode. Under *Workout target → Signing & Capabilities*, choose your
   Apple ID as the team (add it first under *Xcode → Settings → Accounts*).
3. Connect the iPhone, turn on *Settings → Privacy & Security → Developer Mode*, select the phone in
   Xcode and press **Run**. If iOS blocks the app the first time, trust your Apple ID under
   *Settings → General → VPN & Device Management*.

4. In Supabase, add `com.gustavhillmann.workout://auth` under *Authentication → URL Configuration →
   Redirect URLs*. The app signs in with the emailed link, which this lets open the app. Request the
   link in the app and open it on the same iPhone.

With a free Apple account the app stops opening after 7 days: press **Run** again. Don't delete the
app first, or sets that haven't synced are lost.

## Deploying to Vercel

1. **Push to GitHub** (private repo):
   ```bash
   gh repo create workout-tracker --private --source . --push
   ```
2. **Import in Vercel:** *Add New → Project →* pick the repo. The framework is detected as Next.js.
3. **Add environment variables** (*Settings → Environment Variables*, Production + Preview):
   - `NEXT_PUBLIC_SUPABASE_URL`
   - `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`
   - `ALLOWED_EMAIL`

   **Do not** add `SUPABASE_SECRET_KEY`. Only the local import script uses it.
4. **Deploy**, then point Supabase at the live URL under *Authentication → URL Configuration*:
   - Site URL: `https://<your-app>.vercel.app`
   - Redirect URLs: add `https://<your-app>.vercel.app/**` (keep the localhost entry for development)
5. **Set up the iPhone:**
   1. Open the Vercel URL in **Safari**.
   2. Tap *Share → Add to Home Screen*.
   3. Open the app **from the home screen** and sign in there with the emailed **code**. The
      home-screen app has its own cookies, separate from Safari, so a Safari sign-in doesn't carry over.
   4. Wait a few seconds on Today so the service worker can cache the app.
   5. To test: turn on Airplane Mode, force-quit the app, reopen it, and log a set. Turn
      Airplane Mode off and the "saved on phone" line should disappear.

Every push to `main` redeploys. Installed phones pick up the new version on the next launch
after the update downloads in the background.
