-- Longueur des parties en groupe : 12, 24 ou 36 questions. À exécuter après supabase-groupe.sql.
alter table public.parties add column if not exists total int not null default 12;
alter table public.parties drop constraint if exists parties_total_check;
alter table public.parties add constraint parties_total_check check (total in (12, 24, 36));

drop function if exists public.creer_partie(text);
create or replace function public.creer_partie(p_niveau text, p_total int default 12)
returns json language plpgsql security definer set search_path = public as $$
declare v_code text; v parties;
begin
  if p_niveau not in ('facile','moyen','difficile') then raise exception 'Niveau inconnu'; end if;
  if p_total not in (12, 24, 36) then raise exception 'Nombre de questions invalide'; end if;
  delete from parties where cree_le < now() - interval '2 days';
  loop
    v_code := lpad(floor(random() * 1000000)::int::text, 6, '0');
    exit when not exists (select 1 from parties where code = v_code);
  end loop;
  insert into parties (code, niveau, duree, total)
  values (v_code, p_niveau, case p_niveau when 'facile' then 30 when 'moyen' then 25 else 15 end, p_total)
  returning * into v;
  return json_build_object('code', v.code, 'token', v.token);
end $$;
grant execute on function public.creer_partie(text, int) to anon, authenticated;

create or replace function public.poser_question(p_token uuid, p_idx int, p_question text, p_options jsonb, p_bonne int, p_ref text, p_expl text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from parties where token = p_token) then raise exception 'Partie introuvable'; end if;
  update parties
     set etat = 'question', idx = p_idx, question = p_question, options = p_options, bonne = p_bonne,
         ref = p_ref, explication = p_expl, ends_at = now() + make_interval(secs => duree)
   where token = p_token and etat <> 'fin' and idx = p_idx - 1 and p_idx >= 0 and p_idx < total;
end $$;

create or replace function public.etat(p_code text, p_jtoken uuid default null)
returns json language plpgsql security definer set search_path = public as $$
declare v parties; v_j uuid; v_rev boolean;
begin
  select * into v from parties where code = p_code;
  if not found then return null; end if;
  if p_jtoken is not null then
    select id into v_j from joueurs where token = p_jtoken and partie_id = v.id;
  end if;
  v_rev := v.etat in ('reponse','classement','fin');
  return json_build_object(
    'etat', v.etat, 'idx', v.idx, 'total', v.total, 'niveau', v.niveau, 'duree', v.duree,
    'question', v.question, 'options', v.options,
    'bonne', case when v_rev then v.bonne end,
    'ref', case when v_rev then v.ref end,
    'explication', case when v_rev then v.explication end,
    'ends_at', v.ends_at, 'now', now(),
    'nb', (select count(*) from joueurs where partie_id = v.id),
    'inscrit', v_j is not null,
    'moi', case when v_j is not null then (
        select json_build_object(
          'score', coalesce(sum(points) filter (where v_rev or idx <> v.idx), 0),
          'choix', max(choix) filter (where idx = v.idx),
          'points', case when v_rev then max(points) filter (where idx = v.idx) end)
        from reponses where joueur_id = v_j) end,
    'rang', case when v_j is not null and v_rev then (select rang from jeu_scores(v.id) where joueur_id = v_j) end,
    'top', case when v.etat in ('classement','fin') then (
        select coalesce(json_agg(json_build_object('nom', nom, 'score', score, 'rang', rang) order by rang, nom), '[]'::json)
        from (select * from jeu_scores(v.id) order by rang, nom limit 10) t) end);
end $$;

create or replace function public.etat_hote(p_token uuid)
returns json language plpgsql security definer set search_path = public as $$
declare v parties;
begin
  select * into v from parties where token = p_token;
  if not found then raise exception 'Partie introuvable'; end if;
  return json_build_object(
    'code', v.code, 'etat', v.etat, 'idx', v.idx, 'total', v.total, 'niveau', v.niveau, 'duree', v.duree,
    'question', v.question, 'options', v.options, 'bonne', v.bonne,
    'ref', v.ref, 'explication', v.explication, 'ends_at', v.ends_at, 'now', now(),
    'nb', (select count(*) from joueurs where partie_id = v.id),
    'nb_rep', (select count(*) from reponses where partie_id = v.id and idx = v.idx),
    'dist', (select json_build_array(count(*) filter (where choix = 0), count(*) filter (where choix = 1),
                                     count(*) filter (where choix = 2), count(*) filter (where choix = 3))
             from reponses where partie_id = v.id and idx = v.idx),
    'joueurs', (select coalesce(json_agg(json_build_object('nom', nom, 'score', score, 'rang', rang) order by rang, nom), '[]'::json)
                from jeu_scores(v.id)));
end $$;

notify pgrst, 'reload schema';
