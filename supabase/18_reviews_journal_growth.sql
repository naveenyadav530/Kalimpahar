-- Reviews people write themselves, a journal, and the growth agent.

/* ---------- reviews ---------- */
-- web_yes: the person agreed. web_ok: checked, so it shows. checked: the number matches a sample or an order.
alter table public.reviews
  add column phone text check (phone ~ '^[6-9][0-9]{9}$'),
  add column web_yes boolean not null default false,
  add column web_ok boolean not null default false,
  add column hide_name boolean not null default true,
  add column checked boolean not null default false,
  add column photo_url text not null default '' check (photo_url = '' or photo_url ~ '^https://xsmhlcbxlujxvoltmezj\.supabase\.co/storage/v1/object/public/products/[a-z0-9-]+\.webp$'),
  add column held text not null default '' check (char_length(held) <= 200),
  add column source text not null default 'dashboard' check (source in ('dashboard','website','instagram')),
  add column ig_ref text unique,
  alter column rating drop not null,
  add constraint reviews_score check (rating is not null or source = 'instagram'),
  add constraint reviews_only_with_a_yes check (not web_ok or web_yes);
create unique index reviews_one_each on public.reviews (phone, product_id) where phone is not null;

-- the answer never says whether a number is known, so nobody can use this to look people up
create function public.submit_review(p_name text, p_phone text, p_product text, p_rating int, p_would_buy boolean, p_comment text, p_hide_name boolean, p_show boolean, p_consent boolean)
returns json language plpgsql security definer set search_path = '' as $$
declare l uuid; ok boolean;
begin
  if p_consent is not true then raise exception 'consent required'; end if;
  if p_phone is null or p_phone !~ '^[6-9][0-9]{9}$' then raise exception 'check the number'; end if;
  if p_rating is null or p_rating not between 1 and 5 then raise exception 'choose a score'; end if;
  if (select count(*) from public.reviews where source = 'website' and created_at > now() - interval '1 hour') >= 60 then raise exception 'too many requests, try later'; end if;
  if not exists (select 1 from public.products where id = p_product and status in ('soon','live')) then raise exception 'choose a product'; end if;
  select id into l from public.leads where phone = p_phone and status in ('given','reviewed','customer') and p_product = 'kalimpong-black-tea';
  ok := l is not null or exists (select 1 from public.orders o join public.order_items i on i.order_id = o.id where right(regexp_replace(o.phone, '\D', '', 'g'), 10) = p_phone and i.product_id = p_product and o.status = 'delivered');
  insert into public.reviews as r (lead_id, name, phone, product_id, rating, would_buy, comment, hide_name, web_yes, checked, source)
  values (l, left(trim(p_name), 60), p_phone, p_product, p_rating, p_would_buy, left(trim(coalesce(p_comment,'')), 1000), coalesce(p_hide_name, true), coalesce(p_show, false), ok, 'website')
  on conflict (phone, product_id) where phone is not null do update set name = excluded.name, rating = excluded.rating, would_buy = excluded.would_buy, comment = excluded.comment, hide_name = excluded.hide_name,
    web_yes = excluded.web_yes, web_ok = false, share_ok = false, held = '', checked = excluded.checked, created_at = now();
  if l is not null then update public.leads set status = 'reviewed' where id = l and status = 'given'; end if;
  return json_build_object('status', 'ok');
end $$;
revoke all on function public.submit_review(text,text,text,int,boolean,text,boolean,boolean,boolean) from public;
grant execute on function public.submit_review(text,text,text,int,boolean,text,boolean,boolean,boolean) to anon, authenticated;

-- what visitors see: no number, and no name unless the person chose to show the first one
create function public.shown_reviews() returns json language sql stable security definer set search_path = '' as $$
  select coalesce(json_agg(json_build_object('product_id', product_id, 'rating', rating, 'would_buy', would_buy, 'comment', comment, 'name', case when hide_name then '' else split_part(trim(name), ' ', 1) end, 'checked', checked, 'photo_url', photo_url, 'from', case when source = 'instagram' then 'instagram' else '' end, 'month', to_char(created_at at time zone 'Asia/Kolkata', 'FMMonth YYYY')) order by created_at desc), '[]')
  from public.reviews where web_ok and web_yes $$;
revoke all on function public.shown_reviews() from public, anon, authenticated;

/* ---------- the count at the bottom of the website ---------- */
-- the real number, and nothing below the starting number. It moves to orders once there are enough of those.
insert into public.settings (key, value, is_public) values ('opens_on','mid-March',true), ('count_from','10',true) on conflict (key) do nothing;
create function public.public_count() returns json language sql stable security definer set search_path = '' as $$
  with c as (select (select count(*) from public.orders where status <> 'cancelled') o, (select count(*) from public.prebookings where status <> 'cancelled') p,
    greatest(1, coalesce((select nullif(regexp_replace(value, '\D', '', 'g'), '')::int from public.settings where key = 'count_from'), 10)) m)
  select case when o >= m then json_build_object('what','orders','n',o) when p >= m then json_build_object('what','prebookings','n',p) else json_build_object('what','none') end from c $$;
revoke all on function public.public_count() from public;
grant execute on function public.public_count() to anon, authenticated;

/* ---------- journal ---------- */
create table public.notes (
  id text primary key check (id ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(id) <= 70),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), published_at timestamptz not null default now(),
  status text not null default 'live' check (status in ('live','hidden')),
  title text not null check (char_length(title) between 10 and 80),
  summary text not null check (char_length(summary) between 40 and 170),
  body text not null check (char_length(body) between 600 and 9000),
  answers text not null default '' check (char_length(answers) <= 200),
  picture text not null default 'f_tea' check (picture in ('f_tea','f_dalle','hills','hero_tall')),
  product_id text references public.products(id) on delete set null,
  made_by text not null default 'agent' check (made_by in ('agent','you')), why text not null default '' check (char_length(why) <= 400)
);
create index notes_product_idx on public.notes (product_id);
alter table public.notes enable row level security;
revoke all on public.notes from anon, authenticated;
grant select, delete on public.notes to authenticated;
grant update (status) on public.notes to authenticated;
create policy "admin only" on public.notes for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));

create function public.note_problem(t text) returns text language plpgsql stable security definer set search_path = '' as $$
begin
  if t ~* '(https?:|www\.|wa\.me|<[a-z/!]|javascript:)' then return 'No outside links and no code. Link only to pages like /prebook.'; end if;
  if t ~ '\]\((?!/[a-z0-9/-]*\))' then return 'A link must be a page on this website, for example [pre-book](/prebook).'; end if;
  if t ~ '\d{8,}' then return 'No phone numbers.'; end if;
  if t ~* '\m(customers? (say|love|tell)|award|homestay|gorkhaland)\M' then return 'Leave out customers, awards, homestays and politics.'; end if;
  return public.ig_problem(jsonb_populate_record(null::public.ig_posts, jsonb_build_object('kind','reel','caption',t,'alt','','design','{}'::jsonb,'plan','{}'::jsonb)));
end $$;
revoke all on function public.note_problem(text) from public, anon, authenticated;

/* ---------- the growth agent ---------- */
insert into public.staff (id, name, role, job, sort) values ('growth','Asha','Growth','Finds people who may pre-book: writes the journal, checks new reviews, reads the numbers and gives you the one or two steps only a person can do.', 8);
create table public.growth_runs (id bigint generated always as identity primary key, started_at timestamptz not null default now(), finished_at timestamptz, summary text not null default '', next_step text not null default '', notes int not null default 0);
alter table public.growth_runs enable row level security;
revoke all on public.growth_runs from anon, authenticated;
grant select on public.growth_runs to authenticated;
create policy "admin only" on public.growth_runs for select to authenticated using ((select public.is_admin()));

-- totals only: no names, numbers or PIN codes leave through this
create function public.growth_brief() returns json language plpgsql security definer set search_path = '' as $$
declare r bigint; d date := (now() at time zone 'Asia/Kolkata')::date;
begin
  if (select enabled from public.staff where id = 'growth') is not true then return json_build_object('paused', true); end if;
  insert into public.growth_runs default values returning id into r;
  return json_build_object('run_id', r, 'now_india', to_char(now() at time zone 'Asia/Kolkata', 'Dy YYYY-MM-DD HH24:MI'),
    'fssai', public.ig_set('fssai_number') <> '', 'prebook_percent', public.ig_set('prebook_percent'),
    'goal', json_build_object('prebookings', (select count(*) from public.prebookings where status <> 'cancelled'), 'last_7_days', (select count(*) from public.prebookings where status <> 'cancelled' and created_at > now() - interval '7 days'), 'samples_asked', (select count(*) from public.leads), 'waiting_list', (select count(*) from public.interests)),
    'packs_by_product', (select coalesce(json_object_agg(k, n), '{}') from (select e.key k, sum(e.value::int) n from public.prebookings b, jsonb_each_text(b.items) e where b.status <> 'cancelled' group by 1) x),
    'prebookings_by_source', (select coalesce(json_object_agg(source, n), '{}') from (select source, count(*) n from public.prebookings where status <> 'cancelled' group by 1) x),
    'visits_7_days', (select coalesce(json_agg(x), '[]') from (select source, sum(visits) visits, sum(views) views, sum(views) filter (where path = '/prebook') prebook_views from public.page_stats where day > d - 7 group by 1 order by 2 desc limit 20) x),
    'visits_7_days_before', (select coalesce(sum(visits), 0) from public.page_stats where day > d - 14 and day <= d - 7),
    'pages_28_days', (select coalesce(json_agg(x), '[]') from (select path, sum(views) views from public.page_stats where day > d - 28 group by 1 order by 2 desc limit 25) x),
    'google', (select coalesce(json_agg(x), '[]') from (select * from public.search_stats order by week desc limit 4) x),
    'notes', (select coalesce(json_agg(json_build_object('id', id, 'title', title, 'answers', answers, 'status', status, 'published', published_at::date)), '[]') from public.notes),
    'notes_last_7_days', (select count(*) from public.notes where published_at > now() - interval '7 days'),
    'reviews_to_check', (select coalesce(json_agg(json_build_object('id', id, 'product', product_id, 'rating', rating, 'words', comment, 'checked', checked)), '[]') from public.reviews where source = 'website' and web_yes and not web_ok and held = ''),
    'opens_on', public.ig_set('opens_on'),
    -- what people wrote on Instagram lately, for finding reviews. Long numbers are taken out.
    'instagram_words', (select coalesce(json_agg(x), '[]') from (
      select 'c:' || c.id ref, 'comment' via, regexp_replace(c.body, '\+?\d[\d -]{7,}\d', '[number]', 'g') words, c.at::date "on" from public.ig_comments c where c.kind <> 'spam' and c.at > now() - interval '30 days' and char_length(c.body) >= 15 and not exists (select 1 from public.reviews v where v.ig_ref = 'c:' || c.id)
      union all select 'm:' || m.id, 'message', regexp_replace(m.body, '\+?\d[\d -]{7,}\d', '[number]', 'g'), m.created_at::date from public.ig_messages m where m.direction = 'in' and m.created_at > now() - interval '14 days' and char_length(m.body) >= 25 and not exists (select 1 from public.reviews v where v.ig_ref = 'm:' || m.id)
      order by 4 desc limit 60) x),
    'questions', (select coalesce(json_agg(x), '[]') from (select question, answer, status from public.questions order by created_at desc limit 20) x),
    'open_steps', (select coalesce(json_agg(json_build_object('title', title, 'days', extract(day from now() - created_at)::int)), '[]') from public.tasks where staff_id = 'growth' and status = 'open'),
    'steps_done', (select coalesce(json_agg(x), '[]') from (select title, status, closed_at::date from public.tasks where staff_id = 'growth' and status <> 'open' order by closed_at desc limit 12) x),
    'last_runs', (select coalesce(json_agg(x), '[]') from (select started_at::date, summary, next_step from public.growth_runs where finished_at is not null order by id desc limit 5) x),
    'products', (select json_agg(json_build_object('id', id, 'name', name, 'from', origin_place, 'short', short_text, 'description', description, 'how_to_use', how_to_use, 'price', case when status = 'live' then price end) order by sort) from public.products where status in ('soon','live')));
end $$;

create function public.growth_note(p jsonb) returns json language plpgsql security definer set search_path = '' as $$
declare m text; old public.notes; i text := p->>'id';
begin
  if not exists (select 1 from public.growth_runs where finished_at is null and started_at > now() - interval '2 hours') then raise exception 'Call growth_brief first.'; end if;
  if (select enabled from public.staff where id = 'growth') is not true then raise exception 'Paused.'; end if;
  select * into old from public.notes where id = i;
  if old.id is not null and (old.made_by = 'you' or old.status = 'hidden') then raise exception 'Naveen wrote or hid this one, so leave it alone.'; end if;
  -- 3 to begin with, then 2 a week: a few useful pages, not many thin ones
  if old.id is null and (select count(*) from public.notes) >= 3 and (select count(*) from public.notes where published_at > now() - interval '7 days') >= 2 then raise exception 'Two new notes a week is the limit.'; end if;
  m := public.note_problem(concat_ws(E'\n', p->>'title', p->>'summary', p->>'body'));
  if m is not null then raise exception '%', m; end if;
  insert into public.notes as n (id, title, summary, body, answers, picture, product_id, why)
  values (i, trim(p->>'title'), trim(p->>'summary'), trim(p->>'body'), coalesce(p->>'answers',''), coalesce(p->>'picture','f_tea'), nullif(p->>'product_id',''), coalesce(p->>'why',''))
  on conflict (id) do update set title = excluded.title, summary = excluded.summary, body = excluded.body, answers = excluded.answers, picture = excluded.picture, product_id = excluded.product_id, why = excluded.why, updated_at = now();
  update public.growth_runs set notes = notes + 1 where id = (select max(id) from public.growth_runs where finished_at is null);
  return json_build_object('id', i, 'new', old.id is null);
end $$;

-- reviews: "show" or "hold" with one of a few reasons. A low score is not on that list.
create function public.growth_finish(p jsonb) returns json language plpgsql security definer set search_path = '' as $$
declare x jsonb; k text[] := '{}'; g public.growth_runs; shown int := 0; kept int := 0; n int := 0; tk text; r public.reviews;
begin
  select * into g from public.growth_runs where id = (p->>'run_id')::bigint and finished_at is null;
  if g.id is null then raise exception 'That run is not open.'; end if;
  for x in select * from jsonb_array_elements(coalesce(p->'reviews','[]')) loop
    if x->>'do' = 'show' then
      update public.reviews set web_ok = true where id = (x->>'id')::uuid and source = 'website' and web_yes and checked and held = '';
      if found then shown := shown + 1; end if;
    elsif x->>'do' = 'hold' then
      if coalesce(x->>'reason','') not in ('personal details','rude or unsafe words','not about the product','health claim','safety problem','no sample or order found') then raise exception 'Give one of the allowed reasons for holding a review.'; end if;
      update public.reviews set held = x->>'reason' where id = (x->>'id')::uuid and source = 'website' and not web_ok;
      if found then kept := kept + 1; end if;
    end if;
  end loop;
  -- a review found on Instagram is kept with the person's exact words, and stays private until they say yes
  for x in select * from jsonb_array_elements(coalesce(p->'found_reviews','[]')) limit 10 loop
    insert into public.reviews (name, product_id, rating, comment, source, ig_ref)
      select left(coalesce(nullif('@' || w.who, '@'), 'Instagram'), 60), pr.id, null, left(trim(regexp_replace(w.words, '\+?\d[\d -]{7,}\d', '[number]', 'g')), 1000), 'instagram', x->>'ref'
      from (select c.username who, c.body words from public.ig_comments c where 'c:' || c.id = x->>'ref' union all
            select h.username, m.body from public.ig_messages m join public.ig_chats h on h.igsid = m.igsid where 'm:' || m.id = x->>'ref' and m.direction = 'in') w
      join public.products pr on pr.id = x->>'product' on conflict (ig_ref) do nothing;
  end loop;
  for r in select v.* from public.reviews v where v.source = 'instagram' and not v.web_yes and v.held = '' and v.created_at > now() - interval '21 days' order by v.created_at limit 10 loop
    tk := 'growth:ask:' || r.id; k := k || tk;
    perform public.put_task('growth', tk, 'Ask ' || r.name || ' if we can show their review', '“' || left(r.comment, 300) || '” Send the message on Instagram. If they say yes, open People, then Reviews, and tick “They said yes”.', 'people', '', 'Thank you for telling us what you thought. Can we show your words on our website, kalimpahar.com? We will keep your name private unless you want it there.');
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p->'steps','[]')) limit 3 loop
    n := n + 1; tk := 'growth:' || left(regexp_replace(lower(x->>'title'), '[^a-z0-9]+', '-', 'g'), 80); k := k || tk;
    perform public.put_task('growth', tk, left(x->>'title', 120), left(coalesce(x->>'detail',''), 700), 'growth', '', left(coalesce(x->>'message',''), 900));
  end loop;
  perform public.finish_run('growth', k, 'Nothing for you today');
  update public.growth_runs set finished_at = now(), summary = left(coalesce(p->>'summary',''), 900), next_step = left(coalesce(p->>'next_step',''), 400) where id = g.id;
  return json_build_object('ok', true, 'reviews_shown', shown, 'reviews_held', kept, 'steps', n);
end $$;
revoke all on function public.growth_brief(), public.growth_note(jsonb), public.growth_finish(jsonb) from public, anon, authenticated;

/* ---------- the website build reads the new parts, and notices when they change ---------- */
do $do$
declare f text; a text; b text;
begin
  f := pg_get_functiondef('public.site_data()'::regprocedure);
  a := $a$    'settings', (select json_object_agg(key, value)$a$;
  b := $b$    'reviews', public.shown_reviews(),
    'notes', (select coalesce(json_agg(json_build_object('id', n.id, 'title', n.title, 'summary', n.summary, 'body', n.body, 'picture', n.picture, 'product_id', n.product_id, 'published_at', n.published_at, 'updated_at', n.updated_at) order by n.published_at desc, n.id), '[]') from public.notes n where n.status = 'live'),
$b$ || a;
  if position(a in f) = 0 then raise exception 'site_data has changed'; end if;
  execute replace(f, a, b);
  f := pg_get_functiondef('public.publish_site(boolean)'::regprocedure);
  a := $a$ where s.status = 'live' and public.stays_open()),'')) into fp;$a$;
  b := $b$ where s.status = 'live' and public.stays_open()),'') || public.shown_reviews()::text || coalesce((select string_agg(n.id || n.updated_at, ',' order by n.id) from public.notes n where n.status = 'live'),'')) into fp;$b$;
  if position(a in f) = 0 then raise exception 'publish_site has changed'; end if;
  f := replace(f, a, b);
  -- Cloudflare can be the publisher too
  a := $a$'^https://api\.netlify\.com/build_hooks/[A-Za-z0-9]{10,60}$'$a$;
  b := $b$'^https://api\.(netlify\.com/build_hooks/[A-Za-z0-9]{10,60}|cloudflare\.com/client/v4/workers/builds/deploy_hooks/[A-Za-z0-9-]{10,80})$'$b$;
  if position(a in f) = 0 then raise exception 'the hook rule has changed'; end if;
  f := replace(f, a, b);
  a := $a$url := hook || '?trigger_title=' ||$a$; b := $b$url := hook || case when hook like '%cloudflare%' then '?t=' else '?trigger_title=' end ||$b$;
  if position(a in f) = 0 then raise exception 'the hook call has changed'; end if;
  execute replace(f, a, b);
  f := pg_get_functiondef('public.run_staff(text)'::regprocedure);
  a := 'I would love to know what you thought, good or bad.'; b := a || ' You can write it here: https://kalimpahar.com/reviews';
  if position(a in f) = 0 then raise exception 'the review message has changed'; end if;
  execute replace(f, a, b);
end $do$;

/* ---------- words and links ---------- */
update public.settings set value = 'https://www.instagram.com/kalimpahar/' where key = 'instagram' and value = '';
update public.wa_replies set reply = replace(reply, 'Pre-bookers get a launch discount.', 'Pre-bookers get a launch discount or a little something extra.'), insta = replace(insta, 'Pre-bookers get a launch discount.', 'Pre-bookers get a launch discount or a little something extra.') where id = 'price';
