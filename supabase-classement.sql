-- Classement commun du jeu « Le Chemin de la Promesse »
-- À coller dans Supabase > SQL Editor (projet de la retraite JEV), puis « Run ».
create table if not exists public.classement (
  id bigint generated always as identity primary key,
  nom text not null check (char_length(btrim(nom)) between 1 and 20),
  score int not null check (score between 0 and 4800),
  etapes int not null check (etapes between 0 and 12),
  cree_le timestamptz not null default now()
);
alter table public.classement enable row level security;
drop policy if exists "classement lecture" on public.classement;
create policy "classement lecture" on public.classement for select to anon, authenticated using (true);
drop policy if exists "classement ajout" on public.classement;
create policy "classement ajout" on public.classement for insert to anon, authenticated with check (true);
grant select, insert on public.classement to anon, authenticated;
