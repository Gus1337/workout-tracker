-- Workout tracker: initial schema.
-- Every table carries user_id and is protected by RLS (user_id = auth.uid()).
-- IDs are uuids with defaults, but clients may supply their own: the offline
-- queue generates ids on the phone so a retried save is an idempotent upsert.

-- ───────────────────────── Sign-up allowlist ─────────────────────────
-- Lives in a schema the API does not expose. Fill it once (see README):
--   insert into private.allowed_emails (email) values ('you@example.com');
-- An empty allowlist blocks all sign-ups (fail closed).
create schema if not exists private;

create table private.allowed_emails (
  email text primary key check (email = lower(email))
);

create or replace function private.enforce_email_allowlist()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from private.allowed_emails a where a.email = lower(new.email)
  ) then
    raise exception 'Sign-ups are restricted';
  end if;
  return new;
end;
$$;

create trigger enforce_email_allowlist
  before insert on auth.users
  for each row execute function private.enforce_email_allowlist();

-- ───────────────────────── Tables ─────────────────────────
create table public.exercises (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null default auth.uid() references auth.users on delete cascade,
  name             text not null check (length(trim(name)) > 0),
  primary_muscle   text not null,
  secondary_muscle text,
  weight_step      numeric(5,2) not null default 2.5 check (weight_step > 0),
  rest_seconds     int check (rest_seconds between 0 and 1800), -- null = use settings default
  created_at       timestamptz not null default now(),
  unique (user_id, name)
);

create table public.mesocycles (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  number     int not null,
  weeks      int not null default 5 check (weeks between 1 and 12),
  started_at date,
  status     text not null default 'active' check (status in ('active', 'done')),
  created_at timestamptz not null default now(),
  unique (user_id, number)
);
-- At most one active mesocycle per user.
create unique index mesocycles_one_active on public.mesocycles (user_id) where status = 'active';

create table public.workout_days (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users on delete cascade,
  mesocycle_id uuid not null references public.mesocycles on delete cascade,
  position     int not null check (position >= 1),
  name         text not null,
  unique (mesocycle_id, position)
);

create table public.day_exercises (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null default auth.uid() references auth.users on delete cascade,
  workout_day_id uuid not null references public.workout_days on delete cascade,
  exercise_id    uuid not null references public.exercises on delete restrict,
  position       int not null check (position >= 1), -- 1 = A, 2 = B, …
  target_sets    int not null check (target_sets between 1 and 10),
  rep_min        int not null check (rep_min >= 1),
  rep_max        int not null,
  check (rep_max >= rep_min)
  -- No unique(position): reordering swaps positions in several statements.
);

create table public.sessions (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null default auth.uid() references auth.users on delete cascade,
  mesocycle_id   uuid not null references public.mesocycles on delete cascade,
  workout_day_id uuid not null references public.workout_days on delete cascade,
  week           int not null check (week >= 1),
  started_at     timestamptz, -- null for imported history (the sheet has no dates)
  finished_at    timestamptz,
  -- One session per day slot per week: makes the grid unambiguous and
  -- lets both the import and the offline queue upsert safely.
  unique (workout_day_id, week)
);

create table public.set_logs (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  session_id  uuid not null references public.sessions on delete cascade,
  exercise_id uuid not null references public.exercises on delete restrict,
  set_number  int not null check (set_number >= 1),
  weight_kg   numeric(6,2) not null check (weight_kg >= 0 and weight_kg < 1000),
  reps        int not null check (reps between 0 and 100),
  logged_at   timestamptz, -- null for imported history
  unique (session_id, exercise_id, set_number)
);

create table public.user_settings (
  user_id      uuid primary key default auth.uid() references auth.users on delete cascade,
  rest_seconds int not null default 120 check (rest_seconds between 0 and 1800)
);

-- ───────────────────────── Indexes ─────────────────────────
create index on public.workout_days (mesocycle_id);
create index on public.day_exercises (workout_day_id);
create index on public.day_exercises (exercise_id);
create index on public.sessions (mesocycle_id);
create index on public.set_logs (session_id);
-- "Last values for this exercise, from any day or mesocycle".
create index on public.set_logs (user_id, exercise_id);

-- ───────────────────────── Row Level Security ─────────────────────────
-- (select auth.uid()) is evaluated once per statement instead of per row.
do $$
declare t text;
begin
  foreach t in array array[
    'exercises', 'mesocycles', 'workout_days', 'day_exercises',
    'sessions', 'set_logs', 'user_settings'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format(
      'create policy "own rows" on public.%I for all to authenticated
         using (user_id = (select auth.uid()))
         with check (user_id = (select auth.uid()))', t);
  end loop;
end $$;
