-- The Instagram agent. Claude plans, writes and improves the posts once a day. A small function draws the pictures, posts them and reads the numbers.
-- Nothing here can spend money: there is no advertising permission anywhere.

insert into public.settings (key, value, is_public) values
  ('ig_mode','ask',false),        -- ask = you approve each post, auto = the agent posts by itself
  ('ig_on','on',false), ('ig_user','',false), ('ig_id','',false), ('ig_until','',false), ('ig_synced','',false)
on conflict (key) do nothing;
insert into public.staff (id, name, role, job, enabled, last_result, sort) values ('social','Pema','Social media','Plans, writes and improves your Instagram posts and reels.',true,'Has not started yet',7);

create table public.ig_posts (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  kind text not null default 'picture' check (kind in ('picture','reel')),
  status text not null default 'ready' check (status in ('needs_clip','ready','approved','posting','posted','failed','skipped')),
  post_at timestamptz,
  title text not null check (char_length(title) between 2 and 80),
  topic text not null default '' check (char_length(topic) <= 40),
  goal text not null default 'reach' check (goal in ('reach','saves','shares','comments','prebook')),
  caption text not null default '' check (char_length(caption) <= 2200),
  alt text not null default '' check (char_length(alt) <= 600),
  design jsonb not null default '{}' check (jsonb_typeof(design) = 'object' and char_length(design::text) <= 3000),
  image_url text not null default '', image_print text not null default '', image_error text not null default '',
  video_url text not null default '' check (video_url = '' or video_url ~ '^https://'),
  plan jsonb not null default '{}' check (jsonb_typeof(plan) = 'object' and char_length(plan::text) <= 6000),
  trial boolean not null default false,
  idea_from text not null default 'website' check (idea_from in ('website','review','question','result','you')),
  reason text not null default '' check (char_length(reason) <= 500),
  made_by text not null default 'agent' check (made_by in ('agent','you')),
  version int not null default 1, checked_at timestamptz, approved_at timestamptz,
  container_id text, media_id text unique, permalink text not null default '', posted_at timestamptz, tries int not null default 0, error text not null default '', lease timestamptz, draw_lease timestamptz,
  constraint posted_has_time check (status <> 'posted' or posted_at is not null));
create index ig_posts_when on public.ig_posts (status, post_at);

-- every change the agent makes to a planned post, with the reason
create table public.ig_changes (
  id bigint generated always as identity primary key, at timestamptz not null default now(), post_id uuid not null references public.ig_posts(id) on delete cascade,
  version int not null, why text not null check (char_length(why) between 5 and 600), because text[] not null default '{}', fields text[] not null default '{}',
  before jsonb not null default '{}', after jsonb not null default '{}', image_before text not null default '');
create index ig_changes_post on public.ig_changes (post_id);

create table public.ig_media (
  media_id text primary key, post_id uuid references public.ig_posts(id) on delete set null, kind text not null default 'picture', caption text not null default '', permalink text not null default '', thumb_url text not null default '',
  posted_at timestamptz not null, views int, reach int, likes int, comments int, saves int, shares int, interactions int, follows int, watch_sec numeric(8,1), skip_rate numeric(6,2), synced_at timestamptz not null default now(),
  verdict text not null default '' check (verdict in ('','strong','okay','weak','early')), verdict_note text not null default '' check (char_length(verdict_note) <= 600));
create index ig_media_post on public.ig_media (post_id);
-- the numbers as they stood after 2 days and after 7 days, so posts are compared at the same age
create table public.ig_results (
  media_id text not null references public.ig_media(media_id) on delete cascade, mark text not null check (mark in ('2d','7d')), at timestamptz not null default now(), late boolean not null default false,
  numbers jsonb not null, reviewed_at timestamptz, primary key (media_id, mark));
create table public.ig_days (day date primary key, followers int not null default 0, posts int not null default 0);
create table public.ig_comments (
  id text primary key, media_id text not null references public.ig_media(media_id) on delete cascade, username text not null default '', body text not null default '', at timestamptz not null default now(),
  kind text not null default '' check (kind in ('','question','praise','complaint','spam','other')), reply_idea text not null default '' check (char_length(reply_idea) <= 500), done boolean not null default false);
create index ig_comments_media on public.ig_comments (media_id);

-- what people ask, from samples, WhatsApp, Instagram or in person
create table public.questions (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(), name text not null default '' check (char_length(name) <= 60),
  source text not null default 'sample' check (source in ('sample','whatsapp','instagram','website','in person')),
  question text not null check (char_length(question) between 3 and 500), answer text not null default '' check (char_length(answer) <= 1000),
  status text not null default 'new' check (status in ('new','answered','posted')), post_id uuid references public.ig_posts(id) on delete set null);
create index questions_post on public.questions (post_id);
-- a review goes on Instagram only when the person said yes
alter table public.reviews add column share_ok boolean not null default false, add column post_id uuid references public.ig_posts(id) on delete set null;
create index reviews_post on public.reviews (post_id);

create table public.ig_notes (id bigint generated always as identity primary key, at timestamptz not null default now(), note text not null check (char_length(note) between 5 and 400), sure text not null default 'guess' check (sure in ('guess','likely','proven')), based_on int not null default 0, active boolean not null default true);
create table public.ig_runs (id bigint generated always as identity primary key, started_at timestamptz not null default now(), finished_at timestamptz, by_whom text not null default 'daily' check (by_whom in ('daily','first','asked')), summary text not null default '' check (char_length(summary) <= 900), next_step text not null default '' check (char_length(next_step) <= 400), looked int not null default 0, changed int not null default 0, made int not null default 0);
create table public.ig_files (id uuid primary key default gen_random_uuid(), at timestamptz not null default now(), kind text not null check (kind in ('photo','clip')), url text not null check (url ~ '^https://'), note text not null default '' check (char_length(note) <= 300), post_id uuid references public.ig_posts(id) on delete set null);
create index ig_files_post on public.ig_files (post_id);

do $$ declare t text; begin
  foreach t in array array['ig_posts','ig_changes','ig_media','ig_results','ig_days','ig_comments','questions','ig_notes','ig_runs','ig_files'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy "admin only" on public.%I for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()))', t);
  end loop; end $$;
grant insert (kind, status, post_at, title, topic, goal, caption, alt, design, video_url, plan, idea_from, made_by, reason), delete on public.ig_posts to authenticated;
grant update (status, post_at, title, topic, goal, caption, alt, design, video_url, plan, trial, approved_at, posted_at) on public.ig_posts to authenticated;
grant update (done) on public.ig_comments to authenticated;
grant insert, update, delete on public.questions, public.ig_files to authenticated;
grant update (active), delete on public.ig_notes to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('instagram','instagram',true,52428800,array['image/jpeg','video/mp4','video/quicktime']);
create policy "admin adds instagram files" on storage.objects for insert to authenticated with check (bucket_id = 'instagram' and (select public.is_admin()));
create policy "admin sees instagram files" on storage.objects for select to authenticated using (bucket_id = 'instagram' and (select public.is_admin()));
create policy "admin removes instagram files" on storage.objects for delete to authenticated using (bucket_id = 'instagram' and (select public.is_admin()));

/* ---------- keys: kept in the vault, readable only by the posting function ---------- */
select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'ig_cron_key', 'Lets the timetable call the Instagram function');
create function public.ig_key_ok(p text) returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(char_length(p) = 64 and extensions.digest(p, 'sha256') = extensions.digest(decrypted_secret, 'sha256'), false) from vault.decrypted_secrets where name = 'ig_cron_key' $$;
create function public.ig_token() returns text language sql stable security definer set search_path = '' as $$ select decrypted_secret from vault.decrypted_secrets where name = 'ig_token' $$;
create function public.ig_save_token(p_token text, p_until timestamptz, p_id text, p_user text) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (select id from vault.secrets where name = 'ig_token');
begin
  if i is null then perform vault.create_secret(p_token, 'ig_token', 'Instagram access'); else perform vault.update_secret(i, p_token); end if;
  insert into public.settings (key, value, is_public) values ('ig_until', to_char(p_until at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), false), ('ig_id', p_id, false), ('ig_user', p_user, false) on conflict (key) do update set value = excluded.value;
end $$;
create function public.ig_forget() returns void language plpgsql security definer set search_path = '' as $$
begin delete from vault.secrets where name = 'ig_token'; update public.settings set value = '' where key in ('ig_until','ig_id','ig_user','ig_synced'); end $$;
create function public.ig_poke() returns void language plpgsql security definer set search_path = '' as $$
begin perform net.http_post(url := 'https://xsmhlcbxlujxvoltmezj.supabase.co/functions/v1/instagram', body := '{"action":"tick"}'::jsonb,
  headers := jsonb_build_object('Content-Type', 'application/json', 'x-agent-key', (select decrypted_secret from vault.decrypted_secrets where name = 'ig_cron_key')), timeout_milliseconds := 60000); end $$;

/* ---------- small helpers ---------- */
create function public.ig_set(k text) returns text language sql stable security definer set search_path = '' as $$ select coalesce((select value from public.settings where key = k), '') $$;
create function public.ig_print(d jsonb) returns text language sql immutable set search_path = '' as $$ select md5(d::text) $$;
create function public.ig_want(p public.ig_posts) returns text language sql stable set search_path = '' as $$ select public.ig_print(p.design) $$; -- lets the dashboard see whether the picture is up to date
create function public.ig_scenes() returns text[] language sql immutable set search_path = '' as $$ select array['hills','hills-shelf','hills-tea-cup','hills-kalimpong-black-tea','hills-kalimpong-coffee','hills-dalle-paste','hills-assam-black-tea','hills-dalle-pickle','hills-large-cardamom','hills-dried-shiitake','plain-tea-cup','plain-dalle-heap','plain-two-teas','plain-kalimpong-black-tea','plain-kalimpong-coffee','plain-dalle-paste','plain-assam-black-tea','plain-dalle-pickle','plain-large-cardamom','plain-dried-shiitake'] $$;

-- the rules every post must follow, checked by the database so no mistake in the writing can get past them
create function public.ig_problem(p public.ig_posts) returns text language plpgsql stable security definer set search_path = '' as $$
declare w text := lower(concat_ws(' ', p.caption, p.alt, p.design->>'headline', p.design->>'line', p.design->>'steps', p.plan::text)); l text := p.design->>'layout';
begin
  if w ~ '\m(cure|cures|heals?|healing|detox|weight ?loss|lose weight|slimming|fat ?burn\w*|immunity|immune|anti-?cancer|diabet\w*|blood pressure|cholesterol|medicinal|medicine)\M' then return 'No health claims. Food law does not allow them.'; end if;
  if w ~ '\m(organic|pesticide-?free|chemical-?free|100% pure|no\.? ?1|best in india)\M' then return 'Do not claim organic, pure or best. There is no proof yet.'; end if;
  if w ~ 'darjeeling tea' and not exists (select 1 from public.products where id = 'darjeeling-tea' and status in ('soon','live')) then return 'Darjeeling tea is a protected name and we do not sell it yet.'; end if;
  if public.ig_set('fssai_number') !~ '^\d{14}$' and w ~ '\m(free sample|free pouch|buy now|order now|shop now|on sale now|cash on delivery)\M' then return 'There is no FSSAI number yet, so a post cannot offer samples or sales. Use pre-booking.'; end if;
  if w ~ '(₹|\mrs\.?) ?\d' and not exists (select 1 from public.products where status = 'live' and price is not null) then return 'No price is fixed yet, so do not mention one.'; end if;
  if (select count(*) from regexp_matches(p.caption, '#\w+', 'g')) > 5 then return 'Use 5 hashtags or fewer.'; end if;
  if p.kind = 'picture' then
    if coalesce(l,'') not in ('scene','words','steps','review','photo','ready') then return 'layout must be scene, words, steps, review, photo or ready.'; end if;
    if l = 'scene' and not (coalesce(p.design->>'scene','') = any(public.ig_scenes())) then return 'That scene does not exist.'; end if;
    if l in ('photo','ready') and coalesce(p.design->>'photo','') !~ '^https://(kalimpahar\.com|xsmhlcbxlujxvoltmezj\.supabase\.co)/' then return 'Use a photo from the photo list.'; end if;
    if l <> 'ready' and char_length(coalesce(p.design->>'headline','')) not between 1 and (case when l = 'review' then 220 else 64 end) then return 'The headline must be 1 to 64 letters, or up to 220 for a review.'; end if;
    if char_length(coalesce(p.design->>'line','')) > 90 then return 'The line under the headline must be under 90 letters.'; end if;
    if l = 'steps' and (jsonb_typeof(p.design->'steps') is distinct from 'array' or jsonb_array_length(p.design->'steps') not between 2 and 4 or exists (select 1 from jsonb_array_elements_text(p.design->'steps') s where char_length(s) not between 1 and 90)) then return 'Steps need 2 to 4 lines, each under 90 letters.'; end if;
    if l = 'review' and not exists (select 1 from public.reviews r where r.id::text = p.design->>'review_id' and r.share_ok and position(lower(trim(p.design->>'headline', ' “”"')) in lower(r.comment)) > 0) then return 'A review post needs the review_id of a review the person allowed, and their exact words.'; end if;
  end if;
  return null;
end $$;

create function public.ig_guard() returns trigger language plpgsql security definer set search_path = '' as $$
declare m text; mine boolean := auth.uid() is not null;
begin
  new.updated_at := now();
  if mine and tg_op = 'UPDATE' and old.status in ('posting','posted') and new.status is distinct from old.status then raise exception 'This post is already on Instagram.'; end if;
  if mine and new.status in ('posting','failed') and (tg_op = 'INSERT' or new.status is distinct from old.status) then raise exception 'That is not a status you can set.'; end if;
  if new.kind = 'reel' and new.status in ('ready','approved') and new.video_url = '' then new.status := 'needs_clip'; end if;
  if new.kind = 'reel' and new.status = 'needs_clip' and new.video_url <> '' then new.status := 'ready'; end if;
  if tg_op = 'INSERT' or (new.caption, new.alt, new.design, new.plan) is distinct from (old.caption, old.alt, old.design, old.plan) then m := public.ig_problem(new); if m is not null then raise exception '%', m; end if; end if;
  if tg_op = 'UPDATE' and new.design is distinct from old.design then new.image_error := ''; new.draw_lease := null; end if;
  if new.status = 'approved' and (tg_op = 'INSERT' or old.status <> 'approved') then new.approved_at := now(); new.error := ''; new.tries := 0; end if;
  if new.status = 'posted' and new.posted_at is null then new.posted_at := now(); end if;
  return new;
end $$;
create trigger ig_guard before insert or update on public.ig_posts for each row execute function public.ig_guard();
create function public.ig_redraw() returns trigger language plpgsql security definer set search_path = '' as $$ begin perform public.ig_poke(); return null; end $$;
create trigger ig_redraw after insert or update of design on public.ig_posts for each statement execute function public.ig_redraw();

/* ---------- used by the posting function ---------- */
create function public.ig_to_draw() returns json language plpgsql security definer set search_path = '' as $$ -- one picture at a time, so a drawing never runs out of time
declare r public.ig_posts;
begin
  update public.ig_posts set draw_lease = now() where id = (select id from public.ig_posts where kind = 'picture' and status in ('ready','approved') and image_print <> public.ig_print(design) and image_error = '' and (draw_lease is null or draw_lease < now() - interval '2 minutes') order by post_at nulls last limit 1 for update skip locked) returning * into r;
  if r.id is null then return null; end if;
  return json_build_object('id', r.id, 'design', r.design, 'print', public.ig_print(r.design), 'more', exists (select 1 from public.ig_posts where kind = 'picture' and status in ('ready','approved') and image_print <> public.ig_print(design) and image_error = '' and draw_lease is null));
end $$;
create function public.ig_drawn(p_id uuid, p_print text, p_url text, p_error text) returns void language sql security definer set search_path = '' as $$
  update public.ig_posts set image_url = case when p_error = '' then p_url else image_url end, image_print = case when p_error = '' then p_print else image_print end, image_error = left(p_error, 300) where id = p_id and public.ig_print(design) = p_print $$;

-- the next post that may go out. A post waits while a finished 48-hour result has not been read by the agent, so it can still be improved first.
create function public.ig_can_post(p public.ig_posts) returns text language sql stable security definer set search_path = '' as $$
  select case
    when p.status not in ('ready','approved') then 'no'
    when public.ig_set('ig_id') = '' then 'connect' when public.ig_set('ig_on') <> 'on' then 'paused'
    when p.status = 'ready' and public.ig_set('ig_mode') <> 'auto' then 'approve'
    when p.kind = 'picture' and (p.image_url = '' or p.image_print <> public.ig_print(p.design)) then 'drawing' when p.kind = 'reel' and p.video_url = '' then 'clip'
    when p.post_at is null or p.post_at > now() then 'later' when p.post_at < now() - interval '30 hours' then 'missed'
    when exists (select 1 from public.ig_results r where r.mark = '2d' and r.reviewed_at is null and r.at > now() - interval '26 hours') then 'check'
    when exists (select 1 from public.ig_posts q where q.status = 'posting' or (q.status = 'posted' and q.posted_at > now() - interval '4 hours')) then 'gap'
    else 'yes' end $$;
create function public.ig_take_due() returns json language plpgsql security definer set search_path = '' as $$
declare r public.ig_posts;
begin
  perform pg_advisory_xact_lock(7441);
  select * into r from public.ig_posts p where p.status in ('ready','approved') and p.post_at <= now() and public.ig_can_post(p) = 'yes' order by p.post_at limit 1 for update skip locked;
  if r.id is null then return null; end if;
  update public.ig_posts set status = 'posting', tries = tries + 1, container_id = null, error = '', lease = now() where id = r.id;
  return json_build_object('id', r.id, 'kind', r.kind, 'caption', r.caption, 'alt', r.alt, 'image_url', r.image_url, 'video_url', r.video_url, 'trial', r.trial);
end $$;
create function public.ig_posting() returns json language plpgsql security definer set search_path = '' as $$ -- a post still being prepared by Instagram; the lease stops two visits from posting it twice
declare r public.ig_posts;
begin
  update public.ig_posts set lease = now() where id = (select id from public.ig_posts where status = 'posting' and lease < now() - interval '4 minutes' limit 1 for update skip locked) returning * into r;
  if r.id is null then return null; end if; return json_build_object('id', r.id, 'container_id', r.container_id);
end $$;
create function public.ig_step(p_id uuid, p_container text, p_media text, p_link text, p_error text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_error <> '' then update public.ig_posts set status = 'failed', error = left(p_error, 400) where id = p_id and status = 'posting';
  elsif p_media <> '' then update public.ig_posts set status = 'posted', posted_at = now(), media_id = p_media, permalink = coalesce(p_link,'') where id = p_id and status = 'posting';
  else update public.ig_posts set container_id = p_container where id = p_id and status = 'posting'; end if;
end $$;

create function public.ig_save_numbers(p jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare m jsonb; c jsonb; pid uuid; r public.ig_media; age interval; n jsonb;
begin
  if p ? 'followers' then insert into public.ig_days (day, followers, posts) values ((now() at time zone 'Asia/Kolkata')::date, (p->>'followers')::int, coalesce((p->>'posts')::int,0)) on conflict (day) do update set followers = excluded.followers, posts = excluded.posts; end if;
  for m in select * from jsonb_array_elements(coalesce(p->'media','[]')) loop
    select post_id into pid from public.ig_media where media_id = m->>'id';
    -- join it to a planned post: by its Instagram number, or by the first words of the caption if it was posted by hand
    if pid is null then select id into pid from public.ig_posts where media_id = m->>'id'; end if;
    if pid is null then select q.id into pid from public.ig_posts q where q.media_id is null and q.status not in ('skipped') and char_length(q.caption) > 15 and left(regexp_replace(lower(q.caption),'[^a-z0-9]','','g'),40) = left(regexp_replace(lower(coalesce(m->>'caption','')),'[^a-z0-9]','','g'),40) order by q.post_at limit 1; end if;
    insert into public.ig_media as x (media_id, post_id, kind, caption, permalink, thumb_url, posted_at, views, reach, likes, comments, saves, shares, interactions, follows, watch_sec, skip_rate, synced_at)
      values (m->>'id', pid, case when m->>'type' = 'REELS' then 'reel' else 'picture' end, left(coalesce(m->>'caption',''),2200), coalesce(m->>'permalink',''), coalesce(m->>'thumb',''), (m->>'at')::timestamptz, (m->>'views')::int, (m->>'reach')::int, (m->>'likes')::int, (m->>'comments')::int, (m->>'saved')::int, (m->>'shares')::int, (m->>'total_interactions')::int, (m->>'follows')::int, round((m->>'watch_ms')::numeric/1000,1), (m->>'skip')::numeric, now())
      on conflict (media_id) do update set post_id = coalesce(x.post_id, excluded.post_id), caption = excluded.caption, permalink = excluded.permalink, thumb_url = excluded.thumb_url, views = coalesce(excluded.views, x.views), reach = coalesce(excluded.reach, x.reach), likes = coalesce(excluded.likes, x.likes), comments = coalesce(excluded.comments, x.comments), saves = coalesce(excluded.saves, x.saves), shares = coalesce(excluded.shares, x.shares), interactions = coalesce(excluded.interactions, x.interactions), follows = coalesce(excluded.follows, x.follows), watch_sec = coalesce(excluded.watch_sec, x.watch_sec), skip_rate = coalesce(excluded.skip_rate, x.skip_rate), synced_at = now() returning * into r;
    if pid is not null then update public.ig_posts set status = 'posted', posted_at = r.posted_at, media_id = r.media_id, permalink = r.permalink, error = '' where id = pid and (media_id is null or permalink = ''); end if;
    age := now() - r.posted_at; n := jsonb_strip_nulls(jsonb_build_object('views', r.views, 'reach', r.reach, 'likes', r.likes, 'comments', r.comments, 'saves', r.saves, 'shares', r.shares, 'follows', r.follows, 'watch_sec', r.watch_sec, 'skip_rate', r.skip_rate));
    if age >= interval '48 hours' and n <> '{}' then insert into public.ig_results (media_id, mark, late, numbers) values (r.media_id, '2d', age > interval '72 hours', n) on conflict do nothing; end if;
    if age >= interval '7 days' and n <> '{}' then insert into public.ig_results (media_id, mark, late, numbers, reviewed_at) values (r.media_id, '7d', age > interval '9 days', n, now()) on conflict do nothing; end if;
    for c in select * from jsonb_array_elements(coalesce(m->'comment_list','[]')) loop insert into public.ig_comments (id, media_id, username, body, at) values (c->>'id', r.media_id, left(coalesce(c->>'username',''),60), left(coalesce(c->>'text',''),1000), (c->>'timestamp')::timestamptz) on conflict (id) do nothing; end loop;
  end loop;
  update public.settings set value = to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') where key = 'ig_synced';
end $$;

/* ---------- used by the agent (Claude), through the database owner only ---------- */
create function public.ig_brief(p_by text default 'daily') returns json language plpgsql security definer set search_path = '' as $$
declare run bigint; base jsonb;
begin
  if not (auth.uid() is null and session_user in ('postgres','supabase_admin')) then raise exception 'not allowed'; end if;
  insert into public.ig_runs (by_whom) values (p_by) returning id into run;
  select jsonb_build_object('posts', count(*), 'reach', round(avg((numbers->>'reach')::numeric)), 'views', round(avg((numbers->>'views')::numeric)), 'likes', round(avg((numbers->>'likes')::numeric),1), 'comments', round(avg((numbers->>'comments')::numeric),1), 'saves', round(avg((numbers->>'saves')::numeric),1), 'shares', round(avg((numbers->>'shares')::numeric),1), 'watch_sec', round(avg((numbers->>'watch_sec')::numeric),1), 'skip_rate', round(avg((numbers->>'skip_rate')::numeric),1)) into base from public.ig_results where mark = '2d';
  return json_build_object('run_id', run, 'now_india', to_char(now() at time zone 'Asia/Kolkata', 'Dy YYYY-MM-DD HH24:MI'),
    'state', json_build_object('mode', public.ig_set('ig_mode'), 'on', public.ig_set('ig_on'), 'connected', public.ig_set('ig_id') <> '', 'numbers_read', public.ig_set('ig_synced'), 'fssai', public.ig_set('fssai_number') <> '', 'prebook_discount', public.ig_set('prebook_percent'), 'stays_open', public.ig_set('stays_open')),
    'followers', (select coalesce(json_agg(d order by d.day desc), '[]') from (select day, followers from public.ig_days order by day desc limit 30) d),
    'average_after_48h', base,
    'results_to_read', (select coalesce(json_agg(json_build_object('media_id', r.media_id, 'post_id', m.post_id, 'kind', m.kind, 'posted_india', to_char(m.posted_at at time zone 'Asia/Kolkata', 'Dy DD Mon HH24:MI'), 'measured_late', r.late, 'title', q.title, 'topic', q.topic, 'goal', q.goal, 'layout', q.design->>'layout', 'headline', q.design->>'headline', 'caption', left(m.caption, 600), 'numbers', r.numbers) order by m.posted_at), '[]') from public.ig_results r join public.ig_media m using (media_id) left join public.ig_posts q on q.id = m.post_id where r.mark = '2d' and r.reviewed_at is null),
    'past_posts', (select coalesce(json_agg(x), '[]') from (select m.media_id, m.kind, q.title, q.topic, q.goal, q.design->>'layout' as layout, q.design->>'headline' as headline, to_char(m.posted_at at time zone 'Asia/Kolkata', 'Dy DD Mon HH24:MI') as posted, m.views, m.reach, m.likes, m.comments, m.saves, m.shares, m.follows, m.watch_sec, m.skip_rate, m.verdict, m.verdict_note from public.ig_media m left join public.ig_posts q on q.id = m.post_id order by m.posted_at desc limit 40) x),
    'upcoming', (select coalesce(json_agg(x), '[]') from (select id, kind, status, to_char(post_at at time zone 'Asia/Kolkata', 'Dy YYYY-MM-DD HH24:MI') as post_at_india, title, topic, goal, caption, alt, design, plan, video_url <> '' as has_clip, trial, idea_from, reason, made_by, version, image_error, error, (select count(*) from public.ig_changes c where c.post_id = p.id) as changes from public.ig_posts p where status in ('needs_clip','ready','approved','failed') order by post_at nulls last limit 40) x),
    'learned', (select coalesce(json_agg(json_build_object('id', id, 'note', note, 'sure', sure, 'based_on', based_on) order by id), '[]') from public.ig_notes where active),
    'recent_changes', (select coalesce(json_agg(x), '[]') from (select post_id, at, why, fields from public.ig_changes order by id desc limit 12) x),
    'new_comments', (select coalesce(json_agg(x), '[]') from (select id, media_id, body, at from public.ig_comments where kind = '' order by at desc limit 60) x),
    'reviews_allowed', (select coalesce(json_agg(json_build_object('review_id', v.id, 'first_name', split_part(v.name, ' ', 1), 'product', v.product_id, 'rating', v.rating, 'words', v.comment)), '[]') from public.reviews v where v.share_ok and v.post_id is null and v.comment <> ''),
    'what_reviewers_say', (select coalesce(json_agg(json_build_object('product', v.product_id, 'rating', v.rating, 'would_buy', v.would_buy, 'words', v.comment)), '[]') from (select * from public.reviews order by created_at desc limit 40) v),
    'questions', (select coalesce(json_agg(json_build_object('id', id, 'source', source, 'question', question, 'answer', answer, 'status', status)), '[]') from (select * from public.questions where status <> 'posted' order by created_at desc limit 40) z),
    'my_photos_and_clips', (select coalesce(json_agg(json_build_object('id', id, 'kind', kind, 'url', url, 'note', note, 'used', post_id is not null)), '[]') from (select * from public.ig_files order by at desc limit 40) z),
    'website_products', (select json_agg(json_build_object('id', id, 'name', name, 'on_sale', status = 'live', 'price', price, 'short', short_text, 'description', description, 'how_to_use', how_to_use, 'from', origin_place, 'taste', tasting_notes)) from public.products where status in ('soon','live')),
    'packs_prebooked', (select coalesce(json_object_agg(k, n), '{}') from (select e.key k, sum(e.value::int) n from public.prebookings b, jsonb_each_text(b.items) e where b.status <> 'cancelled' group by 1) z),
    'visits_from_instagram', (select coalesce(json_agg(x), '[]') from (select day, path, sum(visits) visits from public.page_stats where source in ('instagram','ig') and day > current_date - 14 group by 1, 2 order by 1 desc) x),
    'scenes', public.ig_scenes(), 'tones', array['green','cream','sun','chilli']);
end $$;

-- add a post, or change one that has not gone out. Changing needs a reason, which you see in the dashboard.
create function public.ig_agent_save(p jsonb) returns json language plpgsql security definer set search_path = '' as $$
declare o public.ig_posts; n public.ig_posts; f text[] := '{}'; k text; b jsonb := '{}'; a jsonb := '{}'; t timestamptz;
begin
  if not (auth.uid() is null and session_user in ('postgres','supabase_admin')) then raise exception 'not allowed'; end if;
  if p ? 'post_at_india' then t := (p->>'post_at_india')::timestamp at time zone 'Asia/Kolkata'; if t < now() + interval '20 minutes' then raise exception 'Choose a time in the future.'; end if; if t > now() + interval '30 days' then raise exception 'Plan at most 30 days ahead.'; end if; end if;
  if p->>'id' is null then
    if (select count(*) from public.ig_posts where status in ('needs_clip','ready','approved')) >= 25 then raise exception 'There are already 25 posts waiting. Improve those first.'; end if;
    if t is null then raise exception 'A new post needs post_at_india.'; end if;
    insert into public.ig_posts (kind, post_at, title, topic, goal, caption, alt, design, plan, trial, idea_from, reason, video_url) values (coalesce(p->>'kind','picture'), t, p->>'title', coalesce(p->>'topic',''), coalesce(p->>'goal','reach'), coalesce(p->>'caption',''), coalesce(p->>'alt',''), coalesce(p->'design','{}'), coalesce(p->'plan','{}'), coalesce((p->>'trial')::boolean,false), coalesce(p->>'idea_from','website'), coalesce(p->>'reason',''), coalesce(p->>'video_url','')) returning * into n;
    if p->'design'->>'review_id' is not null then update public.reviews set post_id = n.id where id::text = p->'design'->>'review_id'; end if;
    if p->>'question_id' is not null then update public.questions set status = 'posted', post_id = n.id where id::text = p->>'question_id'; end if;
    if p->>'file_id' is not null then update public.ig_files set post_id = n.id where id::text = p->>'file_id'; end if;
    return json_build_object('id', n.id, 'status', n.status, 'new', true);
  end if;
  select * into o from public.ig_posts where id::text = p->>'id' for update;
  if o.id is null then raise exception 'There is no post with that id.'; end if;
  if o.status in ('posting','posted') then raise exception 'That post is already on Instagram and cannot be changed.'; end if;
  if char_length(coalesce(p->>'why','')) < 5 then raise exception 'Say why you are changing it.'; end if;
  foreach k in array array['title','topic','goal','caption','alt','design','plan','trial','video_url'] loop
    if p ? k and p->k is distinct from to_jsonb(o)->k then f := f || k; b := b || jsonb_build_object(k, to_jsonb(o)->k); a := a || jsonb_build_object(k, p->k); end if; end loop;
  if t is not null and t is distinct from o.post_at then f := f || 'post_at'::text; b := b || jsonb_build_object('post_at', o.post_at); a := a || jsonb_build_object('post_at', t); end if;
  if coalesce((p->>'skip')::boolean, false) then f := f || 'skipped'::text; end if;
  if cardinality(f) = 0 then return json_build_object('id', o.id, 'changed', false); end if;
  update public.ig_posts set title = coalesce(p->>'title', title), topic = coalesce(p->>'topic', topic), goal = coalesce(p->>'goal', goal), caption = coalesce(p->>'caption', caption), alt = coalesce(p->>'alt', alt), design = coalesce(p->'design', design), plan = coalesce(p->'plan', plan), trial = coalesce((p->>'trial')::boolean, trial), video_url = coalesce(p->>'video_url', video_url), post_at = coalesce(t, post_at), version = version + 1,
    -- in "ask me" mode you see the new version again before it goes out
    status = case when coalesce((p->>'skip')::boolean, false) then 'skipped' when status in ('approved','failed') and (public.ig_set('ig_mode') <> 'auto' or status = 'failed') then 'ready' else status end where id = o.id returning * into n;
  insert into public.ig_changes (post_id, version, why, because, fields, before, after, image_before) values (o.id, n.version, left(p->>'why',600), coalesce((select array_agg(x) from jsonb_array_elements_text(p->'because') x), '{}'), f, b, a, case when 'design' = any(f) then o.image_url else '' end);
  return json_build_object('id', n.id, 'changed', true, 'fields', f, 'status', n.status);
end $$;

-- the agent's report. Only this marks results as read, which lets the waiting posts go out.
create function public.ig_agent_finish(p jsonb) returns json language plpgsql security definer set search_path = '' as $$
declare x jsonb; r public.ig_runs;
begin
  if not (auth.uid() is null and session_user in ('postgres','supabase_admin')) then raise exception 'not allowed'; end if;
  select * into r from public.ig_runs where id = (p->>'run_id')::bigint and finished_at is null; if r.id is null then raise exception 'That run is not open.'; end if;
  for x in select * from jsonb_array_elements(coalesce(p->'results','[]')) loop
    update public.ig_media set verdict = x->>'verdict', verdict_note = left(coalesce(x->>'note',''),600) where media_id = x->>'media_id';
    update public.ig_results set reviewed_at = now() where media_id = x->>'media_id' and mark = '2d' and reviewed_at is null; end loop;
  for x in select * from jsonb_array_elements(coalesce(p->'learned','[]')) loop insert into public.ig_notes (note, sure, based_on) values (x->>'note', coalesce(x->>'sure','guess'), coalesce((x->>'based_on')::int,0)); end loop;
  update public.ig_notes set active = false where id in (select v::bigint from jsonb_array_elements_text(coalesce(p->'drop_notes','[]')) v);
  for x in select * from jsonb_array_elements(coalesce(p->'comments','[]')) loop update public.ig_comments set kind = x->>'kind', reply_idea = left(coalesce(x->>'reply_idea',''),500), done = x->>'kind' in ('spam','other') where id = x->>'id'; end loop;
  update public.ig_posts set checked_at = now() where status in ('needs_clip','ready','approved');
  update public.ig_runs set finished_at = now(), summary = left(coalesce(p->>'summary',''),900), next_step = left(coalesce(p->>'next_step',''),400), looked = jsonb_array_length(coalesce(p->'results','[]')),
    changed = (select count(distinct post_id) from public.ig_changes where at >= r.started_at), made = (select count(*) from public.ig_posts where created_at >= r.started_at and made_by = 'agent') where id = r.id returning * into r;
  perform public.ig_tasks(); perform public.ig_poke();
  return json_build_object('ok', true, 'changed', r.changed, 'made', r.made, 'results_left', (select count(*) from public.ig_results where mark = '2d' and reviewed_at is null));
end $$;

-- what needs you, for the Today page
create function public.ig_tasks() returns void language plpgsql security definer set search_path = '' as $$
declare k text[] := '{}'; r record; a int; u timestamptz := nullif(public.ig_set('ig_until'),'')::timestamptz;
begin
  if public.ig_set('ig_on') = 'on' then
    if public.ig_set('ig_id') = '' then k := k || 'ig:connect'::text; perform public.put_task('social','ig:connect','Connect Instagram','Until then the agent can plan posts, but it cannot post them or see your numbers.','instagram');
    elsif u < now() + interval '7 days' then k := k || 'ig:token'::text; perform public.put_task('social','ig:token','Connect Instagram again','The access ends on ' || to_char(u at time zone 'Asia/Kolkata','DD Mon') || ' and could not be renewed by itself.','instagram'); end if;
    if public.ig_set('ig_mode') <> 'auto' then select count(*) into a from public.ig_posts where status = 'ready' and post_at between now() - interval '30 hours' and now() + interval '48 hours'; if a > 0 then k := k || 'ig:approve'::text; perform public.put_task('social','ig:approve', a || case when a = 1 then ' post needs' else ' posts need' end || ' your approval','Due in the next two days. Look at the picture and words, then press Approve.','instagram'); end if; end if;
    for r in select * from public.ig_posts where status = 'needs_clip' and post_at < now() + interval '3 days' order by post_at limit 2 loop k := k || ('ig:clip:' || r.id); perform public.put_task('social','ig:clip:' || r.id,'Film a short clip: ' || r.title,'Planned for ' || to_char(r.post_at at time zone 'Asia/Kolkata','DD Mon') || '. The shot list is ready.','instagram'); end loop;
    for r in select * from public.ig_posts where status = 'failed' limit 3 loop k := k || ('ig:failed:' || r.id); perform public.put_task('social','ig:failed:' || r.id,'A post did not go out: ' || r.title, r.error,'instagram'); end loop;
    select count(*) into a from public.ig_comments where kind in ('question','complaint') and not done; if a > 0 then k := k || 'ig:comments'::text; perform public.put_task('social','ig:comments', a || case when a = 1 then ' comment needs' else ' comments need' end || ' an answer','A suggested reply is ready for each one.','instagram'); end if;
    if exists (select 1 from public.ig_runs where finished_at is not null) and not exists (select 1 from public.ig_runs where finished_at > now() - interval '50 hours') then k := k || 'ig:quiet'::text; perform public.put_task('social','ig:quiet','The Instagram agent has not checked for two days','Open Claude and look at the scheduled task “Kalimpahar Instagram agent”.','instagram'); end if;
  end if;
  update public.tasks set status = 'done', closed_at = now() where staff_id = 'social' and status in ('open','dismissed') and not (key = any(k));
  delete from public.tasks where staff_id = 'social' and status = 'done' and closed_at < now() - interval '30 days';
  update public.staff set last_run_at = (select max(finished_at) from public.ig_runs), last_result = coalesce((select left(summary,200) from public.ig_runs where finished_at is not null order by id desc limit 1), 'Has not started yet') where id = 'social';
end $$;
create function public.ig_refresh_tasks() returns void language plpgsql security definer set search_path = '' as $$ begin if not public.is_admin() then raise exception 'not allowed'; end if; perform public.ig_tasks(); end $$;

do $$ declare f text; begin
  foreach f in array array['ig_key_ok(text)','ig_token()','ig_save_token(text,timestamptz,text,text)','ig_forget()','ig_poke()','ig_set(text)','ig_print(jsonb)','ig_want(public.ig_posts)','ig_scenes()','ig_problem(public.ig_posts)','ig_guard()','ig_redraw()','ig_to_draw()','ig_drawn(uuid,text,text,text)','ig_can_post(public.ig_posts)','ig_take_due()','ig_posting()','ig_step(uuid,text,text,text,text)','ig_save_numbers(jsonb)','ig_brief(text)','ig_agent_save(jsonb)','ig_agent_finish(jsonb)','ig_tasks()','ig_refresh_tasks()'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated, service_role'; end loop;
  foreach f in array array['ig_key_ok(text)','ig_token()','ig_save_token(text,timestamptz,text,text)','ig_forget()','ig_to_draw()','ig_drawn(uuid,text,text,text)','ig_take_due()','ig_posting()','ig_step(uuid,text,text,text,text)','ig_save_numbers(jsonb)','ig_tasks()','ig_poke()'] loop
    execute 'grant execute on function public.' || f || ' to service_role'; end loop;
end $$;
grant execute on function public.ig_refresh_tasks(), public.ig_print(jsonb), public.ig_want(public.ig_posts) to authenticated;

-- every ten minutes: post what is due, draw what changed, and read the numbers every three hours
select cron.schedule('instagram', '*/10 * * * *', 'select public.ig_poke()');
