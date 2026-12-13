-- Partie de 30 questions : 10 faciles, 10 moyennes, 10 difficiles.
-- À coller dans Supabase > SQL Editor (projet de la retraite JEV), puis « Run ».
-- À exécuter après les autres fichiers supabase-*.sql.

-- 1. Mode en groupe : autoriser 30 questions.
alter table public.parties drop constraint if exists parties_total_check;
alter table public.parties add constraint parties_total_check check (total in (12, 24, 30, 36));

create or replace function public.creer_partie(p_niveau text, p_total int default 12)
returns json language plpgsql security definer set search_path = public as $$
declare v_code text; v parties;
begin
  if p_niveau not in ('facile','moyen','difficile','progressif') then raise exception 'Niveau inconnu'; end if;
  if p_total not in (12, 24, 30, 36) then raise exception 'Nombre de questions invalide'; end if;
  delete from parties where cree_le < now() - interval '2 days';
  loop
    v_code := lpad(floor(random() * 1000000)::int::text, 6, '0');
    exit when not exists (select 1 from parties where code = v_code);
  end loop;
  insert into parties (code, niveau, duree, total)
  values (v_code, p_niveau, case p_niveau when 'facile' then 30 when 'moyen' then 25 when 'difficile' then 15 else 30 end, p_total)
  returning * into v;
  return json_build_object('code', v.code, 'token', v.token);
end $$;
grant execute on function public.creer_partie(text, int) to anon, authenticated;

-- 2. Classement du jeu seul : partie complète (niveau « progressif »),
--    « etapes » = nombre de bonnes réponses sur 30, score jusqu’à 16 500.
alter table public.classement drop constraint if exists classement_niveau_check;
alter table public.classement add constraint classement_niveau_check check (niveau in ('facile','moyen','difficile','progressif'));
alter table public.classement drop constraint if exists classement_score_check;
alter table public.classement add constraint classement_score_check check (score between 0 and 16500);
alter table public.classement drop constraint if exists classement_etapes_check;
alter table public.classement add constraint classement_etapes_check check (etapes between 0 and 30);

notify pgrst, 'reload schema';
