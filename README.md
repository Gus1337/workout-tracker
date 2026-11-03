# Workout Tracker

A personal, mobile-first PWA for logging gym sessions. It replaces the Excel tracker.
Built with Next.js (App Router), TypeScript, Tailwind and Supabase, and deployed on Vercel.

> Status: **step 1 of 6** (scaffold). Later steps fill in the sections marked _TODO_.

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
2. **Run the schema.** Open *SQL Editor → New query*, paste
   `supabase/migrations/20261103000001_init.sql`, and run it. This creates the tables, indexes,
   RLS policies, and a sign-up allowlist trigger.
   (With the Supabase CLI you can run `supabase link` and then `supabase db push`.)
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

_TODO (step 3)_

## Deploying to Vercel

_TODO (step 6)_
