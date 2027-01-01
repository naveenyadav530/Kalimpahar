-- The two agents that use Claude, Pema (Instagram) and Asha (growth), now work from the homestays on the website.

-- what both may say about a homestay: only what its owner wrote and Naveen approved. Inactive ones and tests are never in this list
create function public.homes_brief() returns json language sql stable security definer set search_path = '' as $$
  select coalesce(json_agg(json_build_object('id', s.id, 'name', s.name, 'village', s.place, 'near', s.area, 'page', '/stay/' || s.id, 'price_per_person_per_night', s.price_pp, 'meals_in_the_price', case when s.meals = '{food}' then '["food, meals not listed"]'::jsonb else to_jsonb(array_remove(s.meals, 'food')) end,
    'rooms', s.rooms, 'most_guests', s.max_guests, 'short', s.short_text, 'description', s.description, 'about', s.section_text, 'wifi', s.wifi, 'road', s.road, 'getting_there', s.getting_there, 'good_to_know', s.good_to_know, 'naveen_visited', s.visited_on,
    'requests_so_far', (select count(*) from public.stay_bookings b where b.stay_id = s.id), 'page_views_28_days', (select coalesce(sum(v.views), 0) from public.page_stats v where v.path = '/stay/' || s.id and v.day > current_date - 28)) order by s.sort, s.name), '[]')
  from public.stays s where s.status = 'live' and public.stays_open() and s.name !~* '\mtest\M' $$;
revoke all on function public.homes_brief() from public, anon, authenticated;

/* ---------- Pema: homestay photos that Instagram can use ---------- */
-- the dashboard makes an upright copy of a homestay's photos when it is published. src is the photo it was made from
alter table public.ig_files add column stay_id text references public.stays(id) on delete cascade, add column src text not null default '' check (char_length(src) <= 400);
create unique index ig_files_once on public.ig_files (src) where src <> '';
do $$ declare f text := pg_get_functiondef('public.ig_brief(text)'::regprocedure); g text := f; p record;
begin
  for p in select * from (values
    ('''website_products'', (select', '''homestays'', public.homes_brief(), ''homestays_not_on_the_website'', (select coalesce(json_agg(s.name), ''[]'') from public.stays s where s.status = ''paused''), ''website_products'', (select'),
    ('from public.products where status in (''soon'',''live''))', 'from public.products where status in (''soon'',''live'') and public.shop_on())'),
    ('where b.status <> ''cancelled'' group by 1) z)', 'where b.status <> ''cancelled'' and public.shop_on() group by 1) z)'),
    ('''note'', note, ''used'', post_id is not null))', '''note'', note, ''homestay'', stay_id, ''used'', post_id is not null))'),
    ('from (select * from public.ig_files order by at desc limit 40) z)', 'from (select * from public.ig_files i where i.stay_id is null or exists (select 1 from public.stays s where s.id = i.stay_id and s.status = ''live'') order by i.post_id is not null, i.at desc limit 60) z)'),
    ('''product'', v.product_id, ''rating'', v.rating, ''words''', '''product'', v.product_id, ''homestay'', v.stay_id, ''rating'', v.rating, ''words'''),
    ('from public.reviews v where v.share_ok', 'from public.reviews v where (v.stay_id is not null or public.shop_on()) and v.share_ok'),
    ('''product'', v.product_id, ''rating'', v.rating, ''would_buy''', '''product'', v.product_id, ''homestay'', v.stay_id, ''rating'', v.rating, ''would_buy'''),
    ('from (select * from public.reviews order by created_at desc limit 40) v)', 'from (select * from public.reviews y where y.stay_id is not null or public.shop_on() order by created_at desc limit 40) v)'),
    ('''scenes'', public.ig_scenes()', '''scenes'', case when public.shop_on() then public.ig_scenes() else array[''hills''] end')) v(a, b) loop
    if (length(f) - length(replace(f, p.a, ''))) <> length(p.a) then raise exception 'ig_brief has changed: %', p.a; end if; f := replace(f, p.a, p.b); end loop;
  execute f;
end $$;
-- a price in a post or an article must be the price of a homestay that guests can see
do $$ declare f text := pg_get_functiondef('public.ig_problem(public.ig_posts)'::regprocedure); a text := 'from public.stays s where s.price_pp = replace('; b text := 'from public.stays s where s.status = ''live'' and s.price_pp = replace(';
begin if (length(f) - length(replace(f, a, ''))) <> length(a) then raise exception 'ig_problem has changed'; end if; execute replace(f, a, b); end $$;

/* ---------- Asha: more guests, more homestays ---------- */
create or replace function public.note_problem(t text) returns text language plpgsql stable security definer set search_path = '' as $$
declare m text;
begin
  if t ~* '(https?:|www\.|wa\.me|<[a-z/!]|javascript:)' then return 'No outside links and no code. Link only to our own pages, like /stays.'; end if;
  if t ~ '\]\((?!/[a-z0-9/-]*\))' then return 'A link must be a page on this website, for example [see the homestays](/stays).'; end if;
  if t ~ '\d{8,}' then return 'No phone numbers.'; end if;
  if t ~* '\m((customers?|guests?|travellers?|visitors?) (say|says|love|loves|tell|tells)|award|gorkhaland)\M' then return 'Leave out what guests say, awards and politics.'; end if;
  select s.name into m from public.stays s where s.status <> 'live' and char_length(s.name) > 5 and position(lower(s.name) in lower(t)) > 0 limit 1;
  if m is not null then return m || ' is not on the website now, so do not name it.'; end if;
  select x[1] into m from regexp_matches(t, '\]\(/stay/([a-z0-9-]+)\)', 'g') x where not exists (select 1 from public.stays s where s.id = x[1] and s.status = 'live') limit 1;
  if m is not null then return 'There is no page /stay/' || m || ' on the website.'; end if;
  return public.ig_problem(jsonb_populate_record(null::public.ig_posts, jsonb_build_object('kind','reel','topic','homestay','caption',t,'alt','','design','{}'::jsonb,'plan','{}'::jsonb)));
end $$;

create or replace function public.growth_brief() returns json language plpgsql security definer set search_path = '' as $$
declare r bigint; d date := (now() at time zone 'Asia/Kolkata')::date;
begin
  if (select enabled from public.staff where id = 'growth') is not true then return json_build_object('paused', true); end if;
  insert into public.growth_runs default values returning id into r;
  return json_build_object('run_id', r, 'now_india', to_char(now() at time zone 'Asia/Kolkata', 'Dy YYYY-MM-DD HH24:MI'), 'stays_page_on', public.stays_open(),
    'goal', json_build_object('homestays_on_the_website', (select count(*) from public.stays where status = 'live' and name !~* '\mtest\M'), 'homestays_inactive', (select count(*) from public.stays where status = 'paused'), 'homestays_not_published', (select count(*) from public.stays where status = 'draft'),
      'owners_joined', (select count(*) from public.stay_owners where not blocked), 'owners_joined_7_days', (select count(*) from public.stay_owners where not blocked and created_at > now() - interval '7 days'), 'forms_waiting_for_naveen', (select count(*) from public.stay_owners where state = 'sent' and not blocked),
      'stay_requests', (select count(*) from public.stay_bookings), 'stay_requests_7_days', (select count(*) from public.stay_bookings where created_at > now() - interval '7 days'), 'stays_confirmed', (select count(*) from public.stay_bookings where status = 'confirmed'), 'stays_finished', (select count(*) from public.stay_bookings where status in ('stayed','paid')),
      'trip_plans', (select count(*) from public.trip_requests), 'trip_plans_7_days', (select count(*) from public.trip_requests where created_at > now() - interval '7 days'), 'drivers_ready', (select count(*) from public.drivers where status = 'ready')),
    'homestays', public.homes_brief(),
    'requests_by_source', (select coalesce(json_object_agg(source, n), '{}') from (select source, count(*) n from (select source from public.stay_bookings union all select source from public.trip_requests) y group by 1) x),
    'visits_7_days', (select coalesce(json_agg(x), '[]') from (select source, sum(visits) visits, sum(views) views, sum(views) filter (where path = '/stays' or path like '/stay/%') homestay_views, sum(views) filter (where path = '/plan') planner_views from public.page_stats where day > d - 7 group by 1 order by 2 desc limit 20) x),
    'visits_7_days_before', (select coalesce(sum(visits), 0) from public.page_stats where day > d - 14 and day <= d - 7),
    'pages_28_days', (select coalesce(json_agg(x), '[]') from (select path, sum(views) views from public.page_stats where day > d - 28 group by 1 order by 2 desc limit 30) x),
    'google', (select coalesce(json_agg(x), '[]') from (select * from public.search_stats order by week desc limit 4) x),
    'articles', (select coalesce(json_agg(json_build_object('id', id, 'title', title, 'answers', answers, 'status', status, 'homestay', stay_id, 'published', published_at::date) order by published_at desc), '[]') from public.notes),
    'articles_last_7_days', (select count(*) from public.notes where published_at > now() - interval '7 days'),
    -- what people wrote on Instagram lately, to find the questions travellers really ask. Long numbers are taken out.
    'people_wrote', (select coalesce(json_agg(x), '[]') from (
      select 'comment' via, regexp_replace(c.body, '\+?\d[\d -]{7,}\d', '[number]', 'g') words, c.at::date "on" from public.ig_comments c where c.kind <> 'spam' and c.at > now() - interval '30 days' and char_length(c.body) >= 15
      union all select 'message', regexp_replace(m.body, '\+?\d[\d -]{7,}\d', '[number]', 'g'), m.created_at::date from public.ig_messages m where m.direction = 'in' and m.created_at > now() - interval '14 days' and char_length(m.body) >= 15
      order by 3 desc limit 60) x),
    'questions', (select coalesce(json_agg(x), '[]') from (select question, answer, status from public.questions order by created_at desc limit 20) x),
    -- homestays nobody has called yet. Their numbers stay in the dashboard, under Contacts
    'homestays_to_call', json_build_object('by_area', (select coalesce(json_agg(x), '[]') from (select area, count(*) filter (where status = 'to_call') to_call, count(*) filter (where status in ('talking','sent')) talking, count(*) filter (where status = 'joined') joined, count(*) filter (where status = 'no') said_no from public.known_homes group by 1 order by 2 desc) x),
      'called_last_7_days', (select count(*) from public.known_homes where tried_at > now() - interval '7 days')),
    'open_steps', (select coalesce(json_agg(json_build_object('title', title, 'days', extract(day from now() - created_at)::int)), '[]') from public.tasks where staff_id = 'growth' and status = 'open'),
    'steps_done', (select coalesce(json_agg(x), '[]') from (select title, status, closed_at::date from public.tasks where staff_id = 'growth' and status <> 'open' order by closed_at desc limit 12) x),
    'last_runs', (select coalesce(json_agg(x), '[]') from (select started_at::date, summary, next_step from public.growth_runs where finished_at is not null order by id desc limit 5) x));
end $$;

create or replace function public.growth_note(p jsonb) returns json language plpgsql security definer set search_path = '' as $$
declare m text; old public.notes; i text := p->>'id'; h text := nullif(p->>'stay_id', ''); pic text := coalesce(nullif(p->>'picture', ''), 'hills');
begin
  if not exists (select 1 from public.growth_runs where finished_at is null and started_at > now() - interval '2 hours') then raise exception 'Call growth_brief first.'; end if;
  if (select enabled from public.staff where id = 'growth') is not true then raise exception 'Paused.'; end if;
  select * into old from public.notes where id = i;
  if old.id is not null and (old.made_by = 'you' or old.status = 'hidden') then raise exception 'Naveen wrote or hid this one, so leave it alone.'; end if;
  if old.id is not null and old.product_id is not null then raise exception 'That one is about tea or food. Leave it alone.'; end if;
  -- two a week: a few useful pages, not many thin ones
  if old.id is null and (select count(*) from public.notes where published_at > now() - interval '7 days') >= 2 then raise exception 'Two new articles a week is the limit.'; end if;
  m := public.note_problem(concat_ws(E'\n', p->>'title', p->>'summary', p->>'body'));
  if m is not null then raise exception '%', m; end if;
  if h is not null and not exists (select 1 from public.stays where id = h and status = 'live') then raise exception 'stay_id must be a homestay that is on the website.'; end if;
  if pic ~ '^stay:' and not exists (select 1 from public.stays where id = substr(pic, 6) and status = 'live') then raise exception 'That picture needs a homestay that is on the website.'; end if;
  if pic in ('f_tea','f_dalle','hero_tall') then raise exception 'Use hills, view:ID or stay:ID for the picture.'; end if;
  insert into public.notes as n (id, title, summary, body, answers, picture, stay_id, why)
  values (i, trim(p->>'title'), trim(p->>'summary'), trim(p->>'body'), coalesce(p->>'answers',''), pic, h, coalesce(p->>'why',''))
  on conflict (id) do update set title = excluded.title, summary = excluded.summary, body = excluded.body, answers = excluded.answers, picture = excluded.picture, stay_id = excluded.stay_id, why = excluded.why, updated_at = now();
  update public.growth_runs set notes = notes + 1 where id = (select max(id) from public.growth_runs where finished_at is null);
  return json_build_object('id', i, 'new', old.id is null);
end $$;

create or replace function public.growth_finish(p jsonb) returns json language plpgsql security definer set search_path = '' as $$
declare x jsonb; k text[] := '{}'; g public.growth_runs; n int := 0; tk text; s text;
begin
  select * into g from public.growth_runs where id = (p->>'run_id')::bigint and finished_at is null;
  if g.id is null then raise exception 'That run is not open.'; end if;
  for x in select * from jsonb_array_elements(coalesce(p->'steps','[]')) limit 3 loop
    if char_length(coalesce(x->>'title','')) < 5 then continue; end if;
    -- the page where the step is done
    s := case when x->>'open' in ('contacts','stays','homes','owners','messages','trips','people','instagram','whatsapp') then x->>'open' else 'growth' end;
    n := n + 1; tk := 'growth:' || left(regexp_replace(lower(x->>'title'), '[^a-z0-9]+', '-', 'g'), 80); k := k || tk;
    perform public.put_task('growth', tk, left(x->>'title', 120), left(coalesce(x->>'detail',''), 700), s, '', left(coalesce(x->>'message',''), 900));
  end loop;
  perform public.finish_run('growth', k, 'Nothing for you today');
  update public.growth_runs set finished_at = now(), summary = left(coalesce(p->>'summary',''), 900), next_step = left(coalesce(p->>'next_step',''), 400) where id = g.id;
  return json_build_object('ok', true, 'steps', n);
end $$;

/* ---------- WhatsApp and Instagram messages: an owner who writes gets the page for owners, and Naveen sees the chat ---------- */
insert into public.wa_replies (id, title, words, reply, to_owner, sort) values ('partner', 'Homestay owner',
  array['i have a homestay','i have homestay','we have a homestay','we have homestay','i own a homestay','we own a homestay','i run a homestay','we run a homestay','homestay owner','owner of a homestay','list my homestay','list our homestay','list homestay','add my homestay','add our homestay','register my homestay','register homestay','join with my homestay','mera homestay','hamara homestay','homestay hai mera','partner with you','tie up'],
  E'Namaste! You can add your homestay here. Listing is free, with your own photos and your own price. You pay a small commission only after a guest has stayed.\n\nhttps://kalimpahar.com/partner?s=whatsapp\n\nNaveen will read your message too.', true, 12) on conflict (id) do nothing;
