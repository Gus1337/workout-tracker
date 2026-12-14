-- Freestyle workouts, gyms and exercise variants.
-- Run AFTER 20261103000001_init.sql and BEFORE deploying the app version that uses it
-- (otherwise the server rejects freestyle sessions and they stay stuck in the outbox).

-- ───────────────────────── Gyms ─────────────────────────
create table public.gyms (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  name       text not null check (length(trim(name)) > 0),
  created_at timestamptz not null default now(),
  unique (user_id, name)
);

-- ───────────────────────── Exercise variants ─────────────────────────
-- "Chest press · Hammer Strength" and "Chest press · PureGym" are separate exercises with
-- separate history. variant is '' when there is none (not null, so the unique key works
-- and the import script's upsert can target it). gym_id is the exercise's home gym.
alter table public.exercises
  add column variant text not null default '',
  add column gym_id  uuid references public.gyms on delete set null,
  drop constraint exercises_user_id_name_key,
  add constraint exercises_user_id_name_variant_key unique (user_id, name, variant);

-- ───────────────────────── Sessions ─────────────────────────
-- Three shapes are allowed:
--   planned                       mesocycle + week + day
--   freestyle, counted in a meso  mesocycle + week, no day
--   freestyle, unattached         nothing
-- unique(workout_day_id, week) stays: NULLs are distinct, so any number of freestyle rows fit.
alter table public.sessions
  alter column mesocycle_id   drop not null,
  alter column workout_day_id drop not null,
  alter column week           drop not null,
  add column gym_id uuid references public.gyms on delete set null,
  add constraint sessions_shape check (
    (mesocycle_id is null) = (week is null)
    and (workout_day_id is null or mesocycle_id is not null)
  );

-- The exercises of a freestyle session, in order, before any set is logged.
-- No unique(session_id, exercise_id): two offline devices adding the same exercise must not
-- leave a rejected write in the outbox. The app de-duplicates instead.
create table public.session_exercises (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  session_id  uuid not null references public.sessions on delete cascade,
  exercise_id uuid not null references public.exercises on delete restrict,
  position    int  not null check (position >= 1)
);

create index on public.session_exercises (session_id);
create index on public.session_exercises (exercise_id);
create index on public.sessions (gym_id);
create index on public.exercises (gym_id);

-- ───────────────────────── Row Level Security ─────────────────────────
do $$
declare t text;
begin
  foreach t in array array['gyms', 'session_exercises'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format(
      'create policy "own rows" on public.%I for all to authenticated
         using (user_id = (select auth.uid()))
         with check (user_id = (select auth.uid()))', t);
  end loop;
end $$;
