-- Exercise library: archive instead of delete.
-- An archived exercise is hidden from the library and the exercise pickers, but its logged
-- sets, plan entries and progress stay (sets reference it with on delete restrict anyway).
-- Run BEFORE deploying the app version that writes this column.
alter table public.exercises
  add column archived boolean not null default false;
