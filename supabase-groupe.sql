-- Mode « jeu en groupe » de « Le Chemin de la Promesse »
-- À coller dans Supabase > SQL Editor, puis « Run ». Le script peut être rejoué sans risque.
-- Le mot de passe organisateur se règle à part (voir la dernière section), il n'est pas dans ce fichier.

create table if not exists public.jeu_reglages (
  cle text primary key,
  valeur text not null
);

create table if not exists public.parties (
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  token uuid not null default gen_random_uuid() unique,
  niveau text not null check (niveau in ('facile','moyen','difficile')),
  etat text not null default 'attente' check (etat in ('attente','question','reponse','classement','fin')),
  idx int not null default -1,
  question text,
  options jsonb,
  bonne int,
  ref text,
  explication text,
  duree int not null default 25,
  ends_at timestamptz,
  cree_le timestamptz not null default now()
);

create table if not exists public.joueurs (
  id uuid primary key default gen_random_uuid(),
  partie_id uuid not null references public.parties(id) on delete cascade,
  nom text not null check (char_length(btrim(nom)) between 1 and 20),
  token uuid not null default gen_random_uuid() unique,
  cree_le timestamptz not null default now(),
  unique (partie_id, nom)
);

create table if not exists public.reponses (
  joueur_id uuid not null references public.joueurs(id) on delete cascade,
  partie_id uuid not null references public.parties(id) on delete cascade,
  idx int not null,
  choix int not null check (choix between 0 and 3),
  points int not null default 0,
  repondu_le timestamptz not null default now(),
  primary key (joueur_id, idx)
);

-- Aucune lecture directe : tout passe par les fonctions ci-dessous.
alter table public.jeu_reglages enable row level security;
alter table public.parties enable row level security;
alter table public.joueurs enable row level security;
alter table public.reponses enable row level security;
revoke all on public.jeu_reglages, public.parties, public.joueurs, public.reponses from anon, authenticated;

create or replace function public.jeu_scores(p uuid)
returns table (joueur_id uuid, nom text, score int, rang bigint)
language sql stable set search_path = public as $$
  select j.id, j.nom, coalesce(sum(r.points),0)::int,
         rank() over (order by coalesce(sum(r.points),0) desc)
  from joueurs j left join reponses r on r.joueur_id = j.id
  where j.partie_id = p
  group by j.id, j.nom
$$;

create or replace function public.creer_partie(p_mdp text, p_niveau text)
returns json language plpgsql security definer set search_path = public as $$
declare v_code text; v parties;
begin
  if p_mdp is distinct from (select valeur from jeu_reglages where cle = 'mdp_organisateur') then
    raise exception 'Mot de passe incorrect';
  end if;
  if p_niveau not in ('facile','moyen','difficile') then raise exception 'Niveau inconnu'; end if;
  delete from parties where cree_le < now() - interval '2 days';
  loop
    v_code := lpad(floor(random() * 1000000)::int::text, 6, '0');
    exit when not exists (select 1 from parties where code = v_code);
  end loop;
  insert into parties (code, niveau, duree)
  values (v_code, p_niveau, case p_niveau when 'facile' then 30 when 'moyen' then 25 else 15 end)
  returning * into v;
  return json_build_object('code', v.code, 'token', v.token);
end $$;

create or replace function public.poser_question(p_token uuid, p_idx int, p_question text, p_options jsonb, p_bonne int, p_ref text, p_expl text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from parties where token = p_token) then raise exception 'Partie introuvable'; end if;
  update parties
     set etat = 'question', idx = p_idx, question = p_question, options = p_options, bonne = p_bonne,
         ref = p_ref, explication = p_expl, ends_at = now() + make_interval(secs => duree)
   where token = p_token and etat <> 'fin' and idx = p_idx - 1 and p_idx between 0 and 11;
end $$;

create or replace function public.changer_etat(p_token uuid, p_etat text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_etat not in ('reponse','classement','fin') then raise exception 'État invalide'; end if;
  if not exists (select 1 from parties where token = p_token) then raise exception 'Partie introuvable'; end if;
  update parties
     set etat = p_etat,
         ends_at = case when p_etat = 'reponse' and ends_at > now() then now() else ends_at end
   where token = p_token
     and (p_etat <> 'reponse' or etat = 'question')
     and (p_etat <> 'classement' or etat = 'reponse');
end $$;

create or replace function public.rejoindre(p_code text, p_nom text)
returns json language plpgsql security definer set search_path = public as $$
declare v parties; v_t uuid;
begin
  select * into v from parties where code = p_code;
  if not found then raise exception 'Aucune partie avec ce code'; end if;
  if v.etat = 'fin' then raise exception 'Cette partie est terminée'; end if;
  begin
    insert into joueurs (partie_id, nom) values (v.id, btrim(p_nom)) returning token into v_t;
  exception when unique_violation then
    raise exception 'Ce prénom est déjà pris dans cette partie, ajoutez une initiale';
  end;
  return json_build_object('token', v_t);
end $$;

create or replace function public.repondre(p_jtoken uuid, p_idx int, p_choix int)
returns void language plpgsql security definer set search_path = public as $$
declare v_j uuid; v parties; v_pts int;
begin
  select id into v_j from joueurs where token = p_jtoken;
  if v_j is null then raise exception 'Joueur inconnu'; end if;
  select p.* into v from parties p join joueurs j on j.partie_id = p.id where j.id = v_j;
  if v.etat <> 'question' or v.idx <> p_idx or now() > v.ends_at + interval '1 second' then
    raise exception 'Trop tard pour cette question';
  end if;
  v_pts := case when p_choix = v.bonne
                then 100 + 10 * ceil(greatest(0, extract(epoch from (v.ends_at - now()))))::int
                else 0 end;
  insert into reponses (joueur_id, partie_id, idx, choix, points)
  values (v_j, v.id, p_idx, p_choix, v_pts)
  on conflict do nothing;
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
    'etat', v.etat, 'idx', v.idx, 'niveau', v.niveau, 'duree', v.duree,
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
    'code', v.code, 'etat', v.etat, 'idx', v.idx, 'niveau', v.niveau, 'duree', v.duree,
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

revoke all on function public.jeu_scores(uuid) from public, anon, authenticated;
grant execute on function
  public.creer_partie(text, text),
  public.poser_question(uuid, int, text, jsonb, int, text, text),
  public.changer_etat(uuid, text),
  public.rejoindre(text, text),
  public.repondre(uuid, int, int),
  public.etat(text, uuid),
  public.etat_hote(uuid)
to anon, authenticated;

notify pgrst, 'reload schema';

-- Mot de passe organisateur (à exécuter à part, avec votre propre mot de passe) :
-- insert into public.jeu_reglages (cle, valeur) values ('mdp_organisateur', 'VOTRE_MOT_DE_PASSE')
--   on conflict (cle) do update set valeur = excluded.valeur;
