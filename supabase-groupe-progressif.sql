-- Option « Les 3 niveaux » : facile, puis moyen, puis difficile dans la même partie.
alter table public.parties drop constraint if exists parties_niveau_check;
alter table public.parties add constraint parties_niveau_check check (niveau in ('facile','moyen','difficile','progressif'));

create or replace function public.creer_partie(p_niveau text, p_total int default 12)
returns json language plpgsql security definer set search_path = public as $$
declare v_code text; v parties;
begin
  if p_niveau not in ('facile','moyen','difficile','progressif') then raise exception 'Niveau inconnu'; end if;
  if p_total not in (12, 24, 36) then raise exception 'Nombre de questions invalide'; end if;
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

create or replace function public.poser_question(p_token uuid, p_idx int, p_question text, p_options jsonb, p_bonne int, p_ref text, p_expl text)
returns void language plpgsql security definer set search_path = public as $$
declare v parties; v_d int;
begin
  select * into v from parties where token = p_token;
  if not found then raise exception 'Partie introuvable'; end if;
  v_d := case when v.niveau <> 'progressif' then v.duree
              when p_idx * 3 < v.total then 30
              when p_idx * 3 < v.total * 2 then 25
              else 15 end;
  update parties
     set etat = 'question', idx = p_idx, question = p_question, options = p_options, bonne = p_bonne,
         ref = p_ref, explication = p_expl, duree = v_d, ends_at = now() + make_interval(secs => v_d)
   where token = p_token and etat <> 'fin' and idx = p_idx - 1 and p_idx >= 0 and p_idx < total;
end $$;

notify pgrst, 'reload schema';
