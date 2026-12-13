-- Niveaux de difficulté : à exécuter après supabase-classement.sql
alter table public.classement add column if not exists niveau text not null default 'moyen';
alter table public.classement drop constraint if exists classement_niveau_check;
alter table public.classement add constraint classement_niveau_check check (niveau in ('facile','moyen','difficile'));
alter table public.classement drop constraint if exists classement_score_check;
alter table public.classement add constraint classement_score_check check (score between 0 and 7200);
