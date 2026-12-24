-- Exercise catalogue: link your exercises to its entries, and store their pictures.
-- Run BEFORE installing the app version that writes catalogue_id.

-- The catalogue itself ships with the app, so this is a plain id, not a foreign key. Not unique: "Chest press · Hammer Strength" and "Chest press · PureGym" may share
-- one entry. Existing exercises, their ids and their logged sets are untouched.
alter table public.exercises
  add column catalogue_id text check (catalogue_id ~ '^[0-9]{4}$');

-- Pictures (© Gym visual) live in a private bucket: readable only when signed in, and only the
-- secret key can write. Files are still/<catalogue_id>.jpg and clip/<catalogue_id>.gif.
insert into storage.buckets (id, name, public)
values ('exercise-media', 'exercise-media', false)
on conflict (id) do nothing;

create policy "signed-in users read exercise media" on storage.objects
  for select to authenticated
  using (bucket_id = 'exercise-media');
