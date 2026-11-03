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
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | local + Vercel | Public anon key (safe in the browser; RLS protects data) |
| `ALLOWED_EMAIL` | local + Vercel | The only email allowed to sign in |
| `SUPABASE_SERVICE_ROLE_KEY` | local only | Used by the import script. **Never** add it to Vercel or commit it |

## Supabase project setup

_TODO (step 2)_

## Importing Mesocycle 35 from Excel

_TODO (step 3)_

## Deploying to Vercel

_TODO (step 6)_
