-- Routines and a schedule replace mesocycles.
-- Run BEFORE installing the app version that uses them. Nothing is deleted: the mesocycle tables
-- and columns stay, but the app no longer reads or writes them.

-- ───────────────────────── Routines ─────────────────────────
create table public.routines (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  name       text not null check (length(trim(name)) > 0),
  position   int not null check (position >= 1),
  archived   boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.routine_exercises (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  routine_id  uuid not null references public.routines on delete cascade,
  exercise_id uuid not null references public.exercises on delete restrict,
  position    int not null check (position >= 1),
  target_sets int not null check (target_sets between 1 and 10),
  rep_min     int not null check (rep_min >= 1),
  rep_max     int not null,
  check (rep_max >= rep_min)
);

-- ───────────────────────── Schedule ─────────────────────────
-- week:     position is the weekday, 1 = Monday. A day without a row is a rest day.
-- rotation: position is the place in the loop. No routine = a rest day.
-- No unique(kind, position): reordering swaps positions in several statements, and two offline
-- devices filling the same day must not leave a rejected write in the outbox.
create table public.schedule_entries (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  kind       text not null check (kind in ('week', 'rotation')),
  position   int not null check (position >= 1),
  routine_id uuid references public.routines on delete cascade,
  check (kind = 'rotation' or (position <= 7 and routine_id is not null))
);

alter table public.user_settings
  add column schedule_mode     text not null default 'week' check (schedule_mode in ('week', 'rotation')),
  add column rotation_per_week int not null default 4 check (rotation_per_week between 1 and 14),
  add column rotation_since    timestamptz; -- workouts before this don't count toward the current round

-- ───────────────────────── Workouts ─────────────────────────
alter table public.sessions
  add column routine_id uuid references public.routines on delete set null;

-- Targets copied from the routine when the workout starts. Null for freestyle exercises.
alter table public.session_exercises
  add column target_sets int check (target_sets between 1 and 10),
  add column rep_min     int check (rep_min >= 1),
  add column rep_max     int check (rep_max >= rep_min);

create index on public.routine_exercises (routine_id);
create index on public.routine_exercises (exercise_id);
create index on public.schedule_entries (routine_id);
create index on public.sessions (routine_id);

-- ───────────────────────── Row Level Security ─────────────────────────
do $$
declare t text;
begin
  foreach t in array array['routines', 'routine_exercises', 'schedule_entries'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format(
      'create policy "own rows" on public.%I for all to authenticated
         using (user_id = (select auth.uid()))
         with check (user_id = (select auth.uid()))', t);
  end loop;
end $$;

-- ───────────────────────── Existing data ─────────────────────────
-- The current mesocycle's days become routines. They keep their ids (as do their exercises), so
-- changes still queued by the old app version keep pointing at the right rows. Days sharing a
-- name get a letter: Upper, Upper → Upper A, Upper B.
create temporary table current_meso as
  select distinct on (user_id) id, user_id
  from public.mesocycles
  order by user_id, (status = 'active') desc, number desc;

insert into public.routines (id, user_id, name, position)
select d.id, d.user_id,
  case when count(*) over same_name > 1
    then d.name || ' ' || chr(64 + (row_number() over (partition by d.user_id, d.name order by d.position))::int)
    else d.name end,
  d.position
from public.workout_days d
join current_meso m on m.id = d.mesocycle_id
window same_name as (partition by d.user_id, d.name);

insert into public.routine_exercises (id, user_id, routine_id, exercise_id, position, target_sets, rep_min, rep_max)
select x.id, x.user_id, x.workout_day_id, x.exercise_id, x.position, x.target_sets, x.rep_min, x.rep_max
from public.day_exercises x
join public.routines r on r.id = x.workout_day_id;

-- Earlier mesocycles had their own copies of the same days: match them by place and name.
update public.sessions s
set routine_id = now_day.id
from public.workout_days then_day
join current_meso m on m.user_id = then_day.user_id
join public.workout_days now_day on now_day.mesocycle_id = m.id and now_day.position = then_day.position and now_day.name = then_day.name
where then_day.id = s.workout_day_id;

-- Workouts imported from Excel have no dates. Estimate them: the mesocycle's weeks end right
-- before the next one started, with its days on Mon, Tue, Thu, Fri (then Sat, Sun, Wed).
update public.sessions s
set started_at = (date_trunc('week', following.started_at::timestamp)
    - make_interval(weeks => m.weeks - s.week + 1)
    + make_interval(days => (array[0, 1, 3, 4, 5, 6, 2])[least(d.position, 7)], hours => 12)) at time zone 'UTC'
from public.mesocycles m, public.workout_days d, public.mesocycles following
where s.started_at is null
  and m.id = s.mesocycle_id
  and d.id = s.workout_day_id
  and following.user_id = m.user_id and following.number = m.number + 1 and following.started_at is not null;

-- Start out as a rotation of those routines, with the latest week as the round in progress, so
-- what comes next stays the same.
insert into public.schedule_entries (user_id, kind, position, routine_id)
select user_id, 'rotation', position, id from public.routines;

insert into public.user_settings (user_id, schedule_mode, rotation_per_week, rotation_since)
select m.user_id, 'rotation', least(14, (select count(*) from public.routines r where r.user_id = m.user_id)),
  (select min(s.started_at) from public.sessions s
   where s.mesocycle_id = m.id and s.workout_day_id is not null
     and exists (select 1 from public.set_logs l where l.session_id = s.id)
     and s.week = (select max(z.week) from public.sessions z
                   where z.mesocycle_id = m.id and z.workout_day_id is not null
                     and exists (select 1 from public.set_logs l where l.session_id = z.id)))
from current_meso m
where exists (select 1 from public.routines r where r.user_id = m.user_id)
on conflict (user_id) do update
set schedule_mode = excluded.schedule_mode, rotation_per_week = excluded.rotation_per_week, rotation_since = excluded.rotation_since;

drop table current_meso;
