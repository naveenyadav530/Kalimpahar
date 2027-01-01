-- A homestay can be inactive. It keeps all its details and bookings in the dashboard, but guests cannot see it or ask for it.
-- In the table this is the status 'paused', which stays had from the start. site_data(), stay_shown() and the trip planner already leave it out.

-- the owner reads one thing the first time it goes up, and another when it comes back
create or replace function public.stay_tells_owner() returns trigger language plpgsql security definer set search_path = '' as $$
declare o public.stay_owners;
begin
  select * into o from public.stay_owners where stay_id = new.id; if o.id is null then return null; end if;
  if new.commission_pct <> old.commission_pct and old.owner_phone <> '' then perform public.owner_note(o.id, 'Your commission is now ' || (new.commission_pct::float8)::text || '%. It was ' || (old.commission_pct::float8)::text || '%. Bookings already made keep the old rate.'); end if;
  if new.status = 'live' and old.status <> 'live' then perform public.owner_note(o.id, case when old.status = 'paused' then 'Your homestay is back on our website. It shows there in a few minutes.' else 'Good news. Your homestay is approved and is going on our website. It shows there in a few minutes.' end); end if;
  if o.state = 'ok' and o.form <> '{}' and (o.form_at is null or o.sent_at is null or o.form_at <= o.sent_at) and public.stay_form(new) is distinct from public.stay_form(old) then
    update public.stay_owners set form = public.stay_form(new) || jsonb_build_object('paper', coalesce(o.form->>'paper', '')) where id = o.id; end if;
  return null;
end $$;

-- Publishing needs 3 minutes between two builds. A publish that comes too soon is now remembered, and publish_waiting() sends it, so nobody has to keep the page open
create or replace function public.publish_site(p_auto boolean default false) returns json language plpgsql security definer set search_path = '' as $$
declare hook text := (select value from public.settings where key = 'build_hook'); fp text; n int;
begin
  if not (public.is_admin() or (auth.uid() is null and session_user in ('postgres','supabase_admin'))) then raise exception 'not allowed'; end if;
  if coalesce(hook,'') = '' then if p_auto then return json_build_object('status','skip'); end if; raise exception 'Connect Cloudflare in Settings first.'; end if;
  if hook !~ '^https://api\.(netlify\.com/build_hooks/[A-Za-z0-9]{10,60}|cloudflare\.com/client/v4/workers/builds/deploy_hooks/[A-Za-z0-9-]{10,80})$' then raise exception 'The Cloudflare link in Settings does not look right.'; end if;
  select md5(coalesce((select string_agg(public.product_print(p), ',' order by p.id) from public.products p where status in ('soon','live')),'') || coalesce((select string_agg(key || '=' || value, ',' order by key) from public.settings where is_public),'') || coalesce((select string_agg(public.stay_print(s), ',' order by s.id) from public.stays s where s.status = 'live' and public.stays_open()),'') || public.shown_reviews()::text || coalesce((select string_agg(n.id || n.updated_at, ',' order by n.id) from public.notes n where n.status = 'live'),'')) into fp;
  if exists (select 1 from public.publishes where at > now() - interval '3 minutes') then
    if not p_auto then insert into public.settings (key, value, is_public) values ('publish_due', 'on', false) on conflict (key) do update set value = 'on'; end if;
    return json_build_object('status','wait'); end if;
  if p_auto then
    -- at most 12 a month by itself, so there are always free builds left for you
    if (select value from public.settings where key = 'auto_publish') is distinct from 'on' or fp = (select print from public.publishes order by at desc limit 1) or (select count(*) from public.publishes where by_itself and at > date_trunc('month', now())) >= 12 then return json_build_object('status','skip'); end if;
  end if;
  perform net.http_post(url := hook || case when hook like '%cloudflare%' then '?t=' else '?trigger_title=' end || case when p_auto then 'Nightly+update' else 'Published+from+the+dashboard' end, body := '{}'::jsonb);
  insert into public.publishes (by_itself, print) values (p_auto, fp);
  update public.settings set value = '' where key = 'publish_due' and value <> '';
  select count(*) into n from public.publishes where at > date_trunc('month', now());
  return json_build_object('status','ok','month',n);
end $$;

create function public.publish_waiting() returns void language plpgsql security definer set search_path = '' as $$
begin
  if not (auth.uid() is null and session_user in ('postgres','supabase_admin')) then raise exception 'not allowed'; end if;
  if (select value from public.settings where key = 'publish_due') is distinct from 'on' then return; end if;
  if coalesce((select value from public.settings where key = 'build_hook'), '') = '' then update public.settings set value = '' where key = 'publish_due'; return; end if;
  if not exists (select 1 from public.publishes where at > now() - interval '3 minutes') then perform public.publish_site(false); end if;
end $$;
revoke all on function public.publish_waiting() from public, anon, authenticated;
select cron.schedule('publish-waiting', '*/2 * * * *', 'select public.publish_waiting()');

-- An Instagram post that names an inactive homestay waits until the homestay is back, or until the words change
create function public.ig_resting(p public.ig_posts) returns text language sql stable security definer set search_path = '' as $$
  select s.name from public.stays s where s.status = 'paused' and char_length(s.name) > 5
    and position(lower(s.name) in lower(concat_ws(' ', p.title, p.caption, p.alt, p.design::text, p.plan::text))) > 0 order by char_length(s.name) desc limit 1 $$;
revoke all on function public.ig_resting(public.ig_posts) from public, anon, authenticated;

create or replace function public.ig_can_post(p public.ig_posts) returns text language sql stable security definer set search_path = '' as $$
  select case
    when p.status not in ('ready','approved') then 'no'
    when public.ig_set('ig_id') = '' then 'connect' when public.ig_set('ig_on') <> 'on' then 'paused'
    when p.status = 'ready' and public.ig_set('ig_mode') <> 'auto' then 'approve'
    when public.ig_resting(p) is not null then 'resting'
    when p.kind = 'picture' and (p.image_url = '' or p.image_print <> public.ig_print(p.design)) then 'drawing' when p.kind = 'reel' and p.video_url = '' then 'clip'
    when p.post_at is null or p.post_at > now() then 'later' when p.post_at < now() - interval '30 hours' then 'missed'
    when exists (select 1 from public.ig_results r where r.mark = '2d' and r.reviewed_at is null and r.at > now() - interval '26 hours') then 'check'
    when exists (select 1 from public.ig_posts q where q.status = 'posting' or (q.status = 'posted' and q.posted_at > now() - interval '4 hours')) then 'gap'
    else 'yes' end $$;
