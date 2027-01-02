-- The journal has its own writer, Sonam. She uses Claude, from a scheduled task once a week, and works only through the functions here.
-- She can only leave a draft. It goes on the website when Naveen has read it and presses Publish.

/* ---------- articles ---------- */
-- kind: the small label. sources: where the facts come from. flags: prices he should look at. checked_at: when Naveen published it
alter table public.notes
  drop constraint notes_status_check, add constraint notes_status_check check (status in ('draft','live','hidden')),
  drop constraint notes_picture_check, add constraint notes_picture_check check (picture in ('f_tea','f_dalle','hills','hero_tall') or picture ~ '^(view|stay):[a-z0-9]+(-[a-z0-9]+)*(/[A-Za-z0-9_-]{1,120})?$' or picture ~ '^https://xsmhlcbxlujxvoltmezj\.supabase\.co/storage/v1/object/public/products/[A-Za-z0-9-]+\.webp$'),
  drop constraint notes_body_check, add constraint notes_body_check check (char_length(body) between 600 and 12000),
  add column kind text not null default '' check (kind in ('','Getting there','When to go','Where to stay','Places','Trip plans','Good to know')),
  add column sources jsonb not null default '[]' check (jsonb_typeof(sources) = 'array'),
  add column flags text[] not null default '{}',
  add column checked_at timestamptz;
update public.notes set checked_at = published_at;
-- Naveen can change an article, use his own photo and write one himself. The rule on this table lets in nobody else
grant update (title, summary, body, picture, kind, stay_id) on public.notes to authenticated;
grant insert (id, status, title, summary, body, picture, kind, stay_id, made_by) on public.notes to authenticated;

create function public.notes_touch() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'live' and new.checked_at is null then new.checked_at := now(); new.published_at := now(); end if;
  if tg_op = 'INSERT' then return new; end if;
  if (new.status, new.title, new.summary, new.body, new.picture, new.kind, new.stay_id) is distinct from (old.status, old.title, old.summary, old.body, old.picture, old.kind, old.stay_id) then new.updated_at := now(); end if;
  if old.status = 'draft' and new.status <> 'draft' then update public.tasks set status = 'done', closed_at = now() where key = 'journal:' || new.id and status <> 'done'; end if;
  return new;
end $$;
create trigger notes_touch before insert or update on public.notes for each row execute function public.notes_touch();

/* ---------- facts she may use: the ones the website already shows ---------- */
-- places: every viewpoint, with its months, road, tickets and permit. travel: hours and fares. The morning check of the website reads them from /facts.json
create table public.facts (id text primary key, data jsonb not null, updated_at timestamptz not null default now());
alter table public.facts enable row level security; revoke all on public.facts from anon, authenticated;

create table public.journal_runs (id bigint generated always as identity primary key, started_at timestamptz not null default now(), finished_at timestamptz, summary text not null default '', next_idea text not null default '', articles int not null default 0);
alter table public.journal_runs enable row level security; revoke all on public.journal_runs from anon, authenticated;
grant select on public.journal_runs to authenticated;
create policy "admin only" on public.journal_runs for select to authenticated using ((select public.is_admin()));

insert into public.settings (key, value, is_public) values ('journal_note', '', false) on conflict (key) do nothing; -- what Naveen wants next, in his words

-- "view:tiger-hill" is the photo of a viewpoint, if we have its own. "stay:gokul-farmstay" is a homestay's first photo, and "stay:gokul-farmstay/its-file-name" is another one
create function public.journal_photo(t text) returns boolean language sql stable security definer set search_path = '' as $$
  select case split_part(t, ':', 1)
    when 'view' then exists (select 1 from public.facts f, jsonb_array_elements(f.data) v where f.id = 'places' and v->>'id' = substr(t, 6) and coalesce(v->>'pic', '') <> '')
    when 'stay' then exists (select 1 from public.stays s where s.id = split_part(substr(t, 6), '/', 1) and s.status = 'live' and cardinality(s.photos) > 0
      and (position('/' in t) = 0 or exists (select 1 from unnest(s.photos) u where regexp_replace(u, '^.*/|\.\w+$', '', 'g') = split_part(t, '/', 2))))
    else t = 'hills' end $$;

-- what is wrong with the words, or nothing
create function public.journal_problem(t text) returns text language plpgsql stable security definer set search_path = '' as $$
declare m text;
begin
  if t ~* '(https?:|www\.|wa\.me|<[a-z/!]|javascript:)' then return 'No outside links and no code in the article. Put outside pages in sources.'; end if;
  if t ~ '\]\((?!/[a-z0-9/-]*\))' then return 'A link must be a page on this website, for example [see the homestays](/stays).'; end if;
  if t ~ '\d{8,}' then return 'No phone numbers.'; end if;
  if t ~* '\m((customers?|guests?|travellers?|visitors?) (say|says|love|loves|tell|tells)|award|awards|gorkhaland|statehood)\M' then return 'Leave out what guests say, awards and politics.'; end if;
  if t ~* '\m(cure|cures|heals?|healing|detox|immunity|medicinal)\M' then return 'No health claims.'; end if;
  if t ~* '\m(no\. ?1|number one|best in india|world.?class)\M' then return 'Do not call anything number one or world class.'; end if;
  select s.name into m from public.stays s where s.status <> 'live' and char_length(s.name) > 5 and position(lower(s.name) in lower(t)) > 0 limit 1;
  if m is not null then return m || ' is not on the website now, so do not name it.'; end if;
  select x[1] into m from regexp_matches(t, '\]\((/[a-z0-9/-]*)\)', 'g') x where not (x[1] in ('/','/stays','/plan','/viewpoints','/story','/help','/reviews','/journal')
    or x[1] ~ '^/stay/' and exists (select 1 from public.stays s where s.id = substr(x[1], 7) and s.status = 'live')
    or x[1] ~ '^/journal/' and exists (select 1 from public.notes n where n.id = substr(x[1], 10) and n.status = 'live')
    or x[1] ~ '^/viewpoints/' and exists (select 1 from public.facts f, jsonb_array_elements(f.data) v where f.id = 'places' and v->>'id' = substr(x[1], 13))) limit 1;
  if m is not null then return 'There is no page ' || m || ' on the website.'; end if;
  select x[1] into m from regexp_matches(t, '^photo: *(.*?) *$', 'gn') x where not public.journal_photo(x[1]) limit 1;
  if m is not null then return 'There is no photo ' || m || '. Use one from the brief.'; end if;
  return null;
end $$;

/* ---------- what the writer calls ---------- */
create function public.journal_brief() returns json language plpgsql security definer set search_path = '' as $$
declare r bigint; d date := (now() at time zone 'Asia/Kolkata')::date; w int;
begin
  if (select enabled from public.staff where id = 'journal') is not true then return json_build_object('paused', true); end if;
  insert into public.journal_runs default values returning id into r;
  select count(*) into w from public.notes where status = 'draft';
  return json_build_object('run_id', r, 'now_india', to_char(now() at time zone 'Asia/Kolkata', 'Dy YYYY-MM-DD HH24:MI'),
    'note_from_naveen', public.ig_set('journal_note'), 'room_for_a_new_article', w < 3,
    'waiting_for_naveen', (select coalesce(json_agg(json_build_object('id', id, 'title', title, 'summary', summary, 'kind', kind, 'picture', picture, 'stay_id', stay_id, 'body', body, 'answers', answers, 'why', why, 'sources', sources, 'written', created_at::date) order by created_at), '[]') from public.notes where status = 'draft'),
    'articles', (select coalesce(json_agg(json_build_object('id', n.id, 'title', n.title, 'kind', n.kind, 'answers', n.answers, 'homestay', n.stay_id, 'picture', n.picture, 'published', n.published_at::date, 'views_28_days', (select coalesce(sum(v.views), 0) from public.page_stats v where v.path = '/journal/' || n.id and v.day > d - 28)) order by n.published_at desc), '[]') from public.notes n where n.status = 'live'),
    'not_wanted', (select coalesce(json_agg(title order by updated_at desc), '[]') from public.notes where status = 'hidden'),
    'homestays', public.homes_brief(),
    'homestay_photos', (select coalesce(json_agg(json_build_object('use', 'stay:' || s.id || '/' || regexp_replace(p.u, '^.*/|\.\w+$', '', 'g'), 'homestay', s.name, 'part', s.photo_info->p.u->>'k', 'shows', s.photo_info->p.u->>'t') order by s.sort, s.id, p.n), '[]') from public.stays s, unnest(s.photos) with ordinality p(u, n) where s.status = 'live' and public.stays_open() and s.name !~* '\mtest\M'),
    -- id, name, area, good months, and whether we have its own photo
    'viewpoints', (select coalesce(json_agg(json_build_array(v->>'id', v->>'name', v->>'area', v->'months', case when coalesce(v->>'pic', '') <> '' then 'photo' else 'no photo' end)), '[]') from public.facts f, jsonb_array_elements(f.data) v where f.id = 'places'),
    -- what people wrote on Instagram lately, to find the questions travellers really ask. Long numbers are taken out
    'people_wrote', (select coalesce(json_agg(x), '[]') from (
      select 'comment' via, regexp_replace(c.body, '\+?\d[\d -]{7,}\d', '[number]', 'g') words, c.at::date "on" from public.ig_comments c where c.kind <> 'spam' and c.at > now() - interval '60 days' and char_length(c.body) >= 15
      union all select 'message', regexp_replace(m.body, '\+?\d[\d -]{7,}\d', '[number]', 'g'), m.created_at::date from public.ig_messages m where m.direction = 'in' and m.created_at > now() - interval '30 days' and char_length(m.body) >= 15
      order by 3 desc limit 60) x),
    'questions', (select coalesce(json_agg(x), '[]') from (select question, answer, status from public.questions order by created_at desc limit 20) x),
    'pages_28_days', (select coalesce(json_agg(x), '[]') from (select path, sum(views) views from public.page_stats where day > d - 28 group by 1 order by 2 desc limit 25) x),
    'google', (select coalesce(json_agg(x), '[]') from (select * from public.search_stats order by week desc limit 4) x),
    'last_runs', (select coalesce(json_agg(x), '[]') from (select started_at::date, summary, next_idea from public.journal_runs where finished_at is not null order by id desc limit 5) x));
end $$;

create function public.journal_facts(p_ids text[]) returns json language sql stable security definer set search_path = '' as $$
  select json_build_object('read_on', (select updated_at::date from public.facts where id = 'places'),
    'places', (select coalesce(json_agg(v - '{map,at,kinds,photo,pic,by}'::text[]), '[]') from public.facts f, jsonb_array_elements(f.data) v where f.id = 'places' and v->>'id' = any(p_ids[1:20])),
    'travel', (select data from public.facts where id = 'travel')) $$;

create function public.journal_save(p jsonb) returns json language plpgsql security definer set search_path = '' as $$
declare m text; old public.notes; r bigint; fl text[]; i text := trim(coalesce(p->>'id', '')); h text := nullif(p->>'stay_id', ''); pic text := coalesce(nullif(p->>'picture', ''), 'hills'); src jsonb := coalesce(p->'sources', '[]'); w text := concat_ws(E'\n', p->>'title', p->>'summary', p->>'body');
begin
  select max(id) into r from public.journal_runs where finished_at is null and started_at > now() - interval '3 hours';
  if r is null then raise exception 'Call journal_brief first.'; end if;
  if (select enabled from public.staff where id = 'journal') is not true then raise exception 'Paused.'; end if;
  select * into old from public.notes where id = i;
  if old.id is not null and old.status <> 'draft' then raise exception 'There is already an article with that id. Write about something else.'; end if;
  if old.id is null and (select count(*) from public.notes where status = 'draft') >= 3 then raise exception 'Three articles wait for Naveen already. Do not add another one.'; end if;
  if old.id is null and (select articles from public.journal_runs where id = r) >= 1 then raise exception 'One new article in a run is enough.'; end if;
  m := public.journal_problem(w); if m is not null then raise exception '%', m; end if;
  if coalesce(p->>'kind', '') = '' then raise exception 'Choose a kind.'; end if;
  if jsonb_typeof(src) <> 'array' or jsonb_array_length(src) not between 1 and 8 then raise exception 'Give 1 to 8 sources.'; end if;
  if exists (select 1 from jsonb_array_elements(src) x where coalesce(x->>'url', '') !~ '^https://[^\s"<>]+$' or char_length(x->>'url') > 400 or char_length(coalesce(x->>'name', '')) not between 3 and 90 or char_length(coalesce(x->>'for', '')) not between 3 and 220) then raise exception 'Each source needs name, url (https) and for, the facts you took from it.'; end if;
  if h is not null and not exists (select 1 from public.stays where id = h and status = 'live') then raise exception 'stay_id must be a homestay that is on the website.'; end if;
  if not public.journal_photo(pic) and pic is distinct from old.picture then raise exception 'There is no photo %. Use one from the brief.', pic; end if;
  -- prices that are neither a homestay's nor in our own list of fares. Naveen sees them next to the article
  select array_agg(distinct '₹' || x[1]) into fl from regexp_matches(w, '(?:₹|\m[Rr]s\.?) ?(\d[\d,]*\d|\d)', 'g') x
    where not exists (select 1 from public.stays s where s.status = 'live' and s.price_pp = replace(x[1], ',', '')::numeric) and not exists (select 1 from public.facts f where replace(f.data::text, ',', '') ~ ('\D' || replace(x[1], ',', '') || '\D'));
  insert into public.notes (id, status, title, summary, body, answers, picture, stay_id, kind, sources, flags, why)
  values (i, 'draft', trim(p->>'title'), trim(p->>'summary'), trim(p->>'body'), left(coalesce(p->>'answers', ''), 200), pic, h, p->>'kind', src, coalesce(fl, '{}'), left(coalesce(p->>'why', ''), 400))
  on conflict (id) do update set title = excluded.title, summary = excluded.summary, body = excluded.body, answers = excluded.answers, picture = excluded.picture, stay_id = excluded.stay_id, kind = excluded.kind, sources = excluded.sources, flags = excluded.flags, why = excluded.why;
  if old.id is null then update public.journal_runs set articles = articles + 1 where id = r; end if;
  return json_build_object('id', i, 'new', old.id is null, 'prices_naveen_will_check', coalesce(fl, '{}'));
end $$;

create function public.journal_finish(p jsonb) returns json language plpgsql security definer set search_path = '' as $$
declare g public.journal_runs; n record; k text[] := '{}';
begin
  select * into g from public.journal_runs where id = (p->>'run_id')::bigint and finished_at is null;
  if g.id is null then raise exception 'That run is not open.'; end if;
  for n in select id, title from public.notes where status = 'draft' order by created_at loop
    k := k || ('journal:' || n.id);
    perform public.put_task('journal', 'journal:' || n.id, left('Read the new article: ' || n.title, 140), 'It goes on the website only when you press Publish.', 'journal');
  end loop;
  perform public.finish_run('journal', k, 'No article waits for you');
  if (p->>'note_done')::boolean then update public.settings set value = '' where key = 'journal_note'; end if;
  update public.journal_runs set finished_at = now(), summary = left(coalesce(p->>'summary', ''), 900), next_idea = left(coalesce(p->>'next_idea', ''), 300) where id = g.id;
  return json_build_object('ok', true, 'waiting', cardinality(k));
end $$;
revoke all on function public.notes_touch(), public.journal_photo(text), public.journal_problem(text), public.journal_brief(), public.journal_facts(text[]), public.journal_save(jsonb), public.journal_finish(jsonb) from public, anon, authenticated;

/* ---------- Asha does not write articles any more ---------- */
drop function public.growth_note(jsonb);
drop function public.note_problem(text);

-- small changes in functions that are already there
do $do$
declare f text; x text[];
begin
  foreach x slice 1 in array array[
    array['growth_brief()', $a$'published', published_at::date) order by published_at desc), '[]') from public.notes)$a$, $a$'published', published_at::date) order by published_at desc), '[]') from public.notes where status = 'live')$a$],
    array['growth_brief()', $a$from public.notes where published_at > now() - interval '7 days')$a$, $a$from public.notes where status = 'live' and published_at > now() - interval '7 days')$a$],
    array['site_data()', $a$'stay_id', n.stay_id, 'published_at'$a$, $a$'stay_id', n.stay_id, 'kind', n.kind, 'made_by', n.made_by, 'checked_at', n.checked_at, 'sources', (select coalesce(json_agg(json_build_object('name', z->>'name', 'url', z->>'url')), '[]') from jsonb_array_elements(n.sources) z), 'published_at'$a$],
    array['start_site_check()', $a$array['/plan','/viewpoints'] ||$a$, $a$array['/plan','/viewpoints'] || case when exists (select 1 from public.notes where status = 'live') then array['/journal'] else '{}' end ||$a$],
    array['start_site_check()', $a$select net.http_get(url := u || '/build.json', timeout_milliseconds := 8000), 'build';$a$, $a$select net.http_get(url := u || '/build.json', timeout_milliseconds := 8000), 'build';
  insert into public.site_requests (id, kind) select net.http_get(url := u || '/facts.json', timeout_milliseconds := 8000), 'facts';$a$],
    array['finish_site_check()', 'Stays, trip planner, viewpoints, log-in and sign-up open', 'Stays, trip planner, viewpoints, journal, log-in and sign-up open'],
    array['finish_site_check()', $a$delete from public.site_requests where id is not null; drop table pg_temp.r;$a$, $a$-- the facts the journal writer uses
  begin
    select body::jsonb into b from pg_temp.r where kind = 'facts' and code = 200;
    if jsonb_array_length(b->'places') > 20 then insert into public.facts (id, data) values ('places', b->'places'), ('travel', b->'travel') on conflict (id) do update set data = excluded.data, updated_at = now(); end if;
  exception when others then null; end;
  delete from public.site_requests where id is not null; drop table pg_temp.r;$a$]] loop
    f := pg_get_functiondef(('public.' || x[1])::regprocedure);
    if (length(f) - length(replace(f, x[2], ''))) <> length(x[2]) then raise exception '% is not as expected: %', x[1], x[2]; end if;
    execute replace(f, x[2], x[3]);
  end loop;
end $do$;

/* ---------- the worker's card. Run this after the new dashboard is online, because the older one does not know her ---------- */
insert into public.staff (id, name, role, job, sort) values ('journal', 'Sonam', 'Journal', 'Writes one travel article a week from checked facts. You read it first, and it goes up only when you press Publish.', 9);
update public.staff set job = 'Brings more guests and more homestays. Reads the numbers and gives you one to three small steps a day.' where id = 'growth';
