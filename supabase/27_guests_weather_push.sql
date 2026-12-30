-- Guest accounts (signed in by one WhatsApp message), saved plans, weather and warnings for the hills, and phone notifications for the owner.
-- Visitors reach these only through the functions below. A sign-in is a long random token: the database keeps only its fingerprint.
create table public.guests (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(), last_seen timestamptz not null default now(),
  name text not null check (char_length(name) between 1 and 60),
  phone text not null unique check (phone ~ '^([6-9][0-9]{9}|\+[0-9]{8,15})$'), consent_at timestamptz not null default now());
create table public.guest_signins (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  code text not null unique, token_hash bytea not null unique, name text not null check (char_length(name) between 1 and 60),
  guest_id uuid references public.guests(id) on delete cascade, verified_at timestamptz);
create index guest_signins_guest_idx on public.guest_signins (guest_id);
create table public.hill_weather (
  base text not null, day date not null, t_min numeric(4,1), t_max numeric(4,1), rain numeric(6,1) not null default 0, cloud int, wind numeric(5,1), symbol text not null default '',
  updated_at timestamptz not null default now(), primary key (base, day));
create table public.hill_alerts (
  id text primary key, kind text not null check (kind in ('official','news')), title text not null, url text not null check (url ~ '^https://'), source text not null default '',
  severity text not null default '', places text[] not null default '{}', seen_at timestamptz not null default now(), until timestamptz, hidden boolean not null default false);
create table public.push_devices (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(), user_id uuid not null default auth.uid(),
  endpoint text not null unique check (endpoint ~ '^https://' and char_length(endpoint) < 1000), keys jsonb not null, label text not null default '' check (char_length(label) <= 80));
create table public.private_keys (name text primary key, value text not null);

alter table public.trip_requests add column guest_id uuid references public.guests(id) on delete set null;
create index trip_requests_guest_idx on public.trip_requests (guest_id);
alter table public.trip_requests drop constraint trip_requests_status_check, add constraint trip_requests_status_check check (status in ('made','asked','planning','confirmed','travelled','paid','cancelled'));
alter table public.trip_requests drop constraint trip_requests_phone_check, add constraint trip_requests_phone_check check (phone ~ '^([6-9][0-9]{9}|\+[0-9]{8,15})$');

alter table public.guests enable row level security; alter table public.guest_signins enable row level security; alter table public.hill_weather enable row level security;
alter table public.hill_alerts enable row level security; alter table public.push_devices enable row level security; alter table public.private_keys enable row level security;
revoke all on public.guests, public.guest_signins, public.hill_weather, public.hill_alerts, public.push_devices, public.private_keys from anon, authenticated;
grant select, delete on public.guests to authenticated; grant select on public.hill_weather to authenticated; grant select, update on public.hill_alerts to authenticated; grant select, insert, delete on public.push_devices to authenticated;
create policy "admin only" on public.guests for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.hill_weather for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.hill_alerts for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.push_devices for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
insert into public.settings (key, value, is_public) values ('wa_ai', 'on', false) on conflict (key) do nothing;

-- a phone as WhatsApp gives it, kept the way the rest of the dashboard keeps it
create function public.guest_phone(p text) returns text language sql immutable set search_path = '' as $$ select case when p ~ '^91[6-9][0-9]{9}$' then substr(p, 3) else '+' || p end $$;
create function public.guest_of(p_token text) returns uuid language sql stable security definer set search_path = '' as $$
  select guest_id from public.guest_signins where char_length(p_token) = 64 and token_hash = extensions.digest(p_token, 'sha256') and guest_id is not null and verified_at > now() - interval '180 days' $$;

create function public.guest_start(p_name text, p_ok boolean) returns json language plpgsql security definer set search_path = '' as $$
declare v_token text := encode(extensions.gen_random_bytes(32), 'hex'); v_code text := ''; b bytea := extensions.gen_random_bytes(8); a text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; i int;
begin
  if p_ok is not true then raise exception 'consent required'; end if;
  if char_length(trim(coalesce(p_name,''))) not between 1 and 60 then raise exception 'enter your name'; end if;
  delete from public.guest_signins where guest_id is null and created_at < now() - interval '1 day';
  if (select count(*) from public.guest_signins where created_at > now() - interval '1 hour') >= 400 then raise exception 'too many requests, try later'; end if;
  for i in 0..7 loop v_code := v_code || substr(a, get_byte(b, i) % 32 + 1, 1); end loop;
  insert into public.guest_signins (code, token_hash, name) values (v_code, extensions.digest(v_token, 'sha256'), trim(p_name));
  return json_build_object('token', v_token, 'code', 'KP-' || v_code); end $$;

-- called when a WhatsApp message with a code arrives. The phone comes from WhatsApp itself, so nobody can type someone else's number
create function public.guest_confirm(p_body text, p_phone text) returns text language plpgsql security definer set search_path = '' as $$
declare s public.guest_signins; g uuid; c text := substring(upper(p_body) from 'KP-([A-HJ-NP-Z2-9]{8})');
begin
  if c is null then return null; end if;
  select * into s from public.guest_signins where code = c and guest_id is null and created_at > now() - interval '30 minutes' for update;
  if s.id is null then return 'That code is old or was used already. Please press the sign-in button on the website again.'; end if;
  insert into public.guests as x (name, phone) values (s.name, public.guest_phone(p_phone)) on conflict (phone) do update set name = excluded.name, last_seen = now(), consent_at = now() returning id into g;
  update public.guest_signins set guest_id = g, verified_at = now() where id = s.id;
  return 'Thank you, ' || s.name || '. You are signed in. Go back to the Kalimpahar page to see your full plan and the weather report.' || E'\n\n' || 'If you did not open kalimpahar.com yourself, reply 5 and Naveen will check.'; end $$;

create function public.guest_me(p_token text) returns json language plpgsql security definer set search_path = '' as $$
declare g uuid := public.guest_of(p_token);
begin
  if g is null then return json_build_object('status', case when exists (select 1 from public.guest_signins where char_length(p_token) = 64 and token_hash = extensions.digest(p_token, 'sha256') and guest_id is null and created_at > now() - interval '30 minutes') then 'waiting' else 'none' end); end if;
  update public.guests set last_seen = now() where id = g;
  return (select json_build_object('status', 'ok', 'name', name, 'phone', '••' || right(phone, 4), 'trips', coalesce((select json_agg(json_build_object('code', t.code, 'places', t.places, 'start', t.start_on, 'nights', t.nights, 'query', t.query, 'status', t.status) order by t.created_at desc) from (select * from public.trip_requests where guest_id = g and status <> 'cancelled' order by created_at desc limit 12) t), '[]'::json)) from public.guests where id = g); end $$;

create function public.guest_plan(p_token text, p_start date, p_nights int, p_people int, p_budget numeric, p_low numeric, p_high numeric, p_places text, p_plan text, p_query text, p_message text, p_source text, p_send boolean) returns json language plpgsql security definer set search_path = '' as $$
declare g public.guests; d date := (now() at time zone 'Asia/Kolkata')::date; q text := left(coalesce(p_query,''),600); v public.trip_requests;
begin
  select * into g from public.guests where id = public.guest_of(p_token); if g.id is null then return json_build_object('status', 'none'); end if;
  if p_start is null or p_start < d or p_start > d + 520 then raise exception 'choose a day in the coming year'; end if;
  if q !~ '^[A-Za-z0-9=&._%+-]*$' then q := ''; end if;
  -- one plan for each arrival day: trying other places or budgets changes it, and does not add a new one
  select * into v from public.trip_requests where guest_id = g.id and start_on = p_start and status in ('made','asked') order by created_at desc limit 1;
  if v.status = 'asked' and p_send is not true then return json_build_object('status', 'ok', 'code', v.code, 'sent', true); end if;
  if v.id is null then
    if (select count(*) from public.trip_requests where guest_id = g.id and created_at > now() - interval '1 day') >= 15 then raise exception 'too many requests, try later'; end if;
    insert into public.trip_requests (guest_id, guest_name, phone, start_on, nights, people, budget, cost_low, cost_high, places, plan, query, message, source, consent_at, status)
    values (g.id, g.name, g.phone, p_start, p_nights, p_people, p_budget, p_low, p_high, left(coalesce(p_places,''),200), left(coalesce(p_plan,''),3000), q, left(trim(coalesce(p_message,'')),500), left(coalesce(nullif(trim(p_source),''),'website'),40), g.consent_at, case when p_send then 'asked' else 'made' end) returning * into v;
  else
    update public.trip_requests set guest_name = g.name, nights = p_nights, people = p_people, budget = p_budget, cost_low = p_low, cost_high = p_high, places = left(coalesce(p_places,''),200), plan = left(coalesce(p_plan,''),3000), query = q,
      message = coalesce(nullif(left(trim(coalesce(p_message,'')),500),''), message), status = case when p_send then 'asked' else status end where id = v.id returning * into v; end if;
  return json_build_object('status', 'ok', 'code', v.code, 'sent', v.status = 'asked'); end $$;

create function public.guest_report(p_token text, p_bases text[], p_start date, p_nights int) returns json language plpgsql security definer set search_path = '' as $$
begin
  if public.guest_of(p_token) is null then return json_build_object('status', 'none'); end if;
  return json_build_object('status', 'ok', 'updated', (select max(updated_at) from public.hill_weather),
    'days', coalesce((select json_agg(json_build_object('b', base, 'd', day, 'lo', t_min, 'hi', t_max, 'rain', rain, 'cloud', cloud, 'wind', wind) order by day) from public.hill_weather where base = any(p_bases) and day between p_start and p_start + least(greatest(p_nights,1),30) + 1), '[]'::json),
    'alerts', coalesce((select json_agg(json_build_object('t', title, 'u', url, 's', severity, 'until', until, 'p', places) order by seen_at desc) from (select * from public.hill_alerts where kind = 'official' and not hidden and coalesce(until, seen_at + interval '1 day') > now() and (places = '{}' or places && p_bases) order by seen_at desc limit 6) x), '[]'::json),
    'news', coalesce((select json_agg(json_build_object('t', title, 'u', url, 's', source, 'at', seen_at) order by seen_at desc) from (select * from public.hill_alerts where kind = 'news' and not hidden and seen_at > now() - interval '7 days' and (places = '{}' or places && p_bases) order by seen_at desc limit 5) x), '[]'::json)); end $$;

-- a serious official warning is for everyone, signed in or not
create function public.hill_warnings() returns json language sql stable security definer set search_path = '' as $$
  select coalesce(json_agg(json_build_object('t', title, 'u', url, 'p', places, 'until', until)), '[]'::json) from (select * from public.hill_alerts where kind = 'official' and severity in ('Severe','Extreme') and not hidden and coalesce(until, seen_at + interval '1 day') > now() order by seen_at desc limit 5) x $$;

create function public.guest_out(p_token text) returns void language sql security definer set search_path = '' as $$ delete from public.guest_signins where char_length(p_token) = 64 and token_hash = extensions.digest(p_token, 'sha256') $$;
create function public.guest_forget(p_token text) returns json language plpgsql security definer set search_path = '' as $$
declare g uuid := public.guest_of(p_token); begin if g is null then return json_build_object('status', 'none'); end if;
  delete from public.trip_requests where guest_id = g and status = 'made'; delete from public.guests where id = g; return json_build_object('status', 'ok'); end $$;

revoke execute on function public.guest_of(text), public.guest_confirm(text,text), public.guest_phone(text) from public, anon, authenticated;
revoke execute on function public.guest_start(text,boolean), public.guest_me(text), public.guest_plan(text,date,int,int,numeric,numeric,numeric,text,text,text,text,text,boolean), public.guest_report(text,text[],date,int), public.hill_warnings(), public.guest_out(text), public.guest_forget(text) from public, authenticated;
grant execute on function public.guest_start(text,boolean), public.guest_me(text), public.guest_plan(text,date,int,int,numeric,numeric,numeric,text,text,text,text,text,boolean), public.guest_report(text,text[],date,int), public.hill_warnings(), public.guest_out(text), public.guest_forget(text) to anon;

-- WhatsApp: a sign-in code is answered first, and the AI helper may answer what is not a number from the menu, STOP, or a complaint
alter function public.wa_incoming(text,text,text,text,text) rename to wa_incoming_words;
revoke execute on function public.wa_incoming_words(text,text,text,text,text) from public, anon, authenticated;
create function public.wa_incoming(p_wamid text, p_phone text, p_name text, p_body text, p_phone_id text default null) returns json language plpgsql security definer set search_path = '' as $$
declare v json; ok text; got bigint; c public.wa_chats; before boolean; today int;
begin
  if upper(coalesce(p_body,'')) ~ 'KP-[A-HJ-NP-Z2-9]{8}' then
    insert into public.wa_chats as x (phone, name, last_in, last_at) values (p_phone, left(coalesce(p_name,''),80), now(), now()) on conflict (phone) do update set name = case when excluded.name <> '' then excluded.name else x.name end, last_in = now(), last_at = now();
    insert into public.wa_messages (wamid, phone, direction, body) values (p_wamid, p_phone, 'in', 'Signed in on the website') on conflict (wamid) do nothing returning id into got;
    if got is null then return json_build_object('reply', null); end if;
    return json_build_object('reply', public.guest_confirm(p_body, p_phone), 'id', null); end if;
  if exists (select 1 from public.wa_messages where wamid = p_wamid) then return json_build_object('reply', null); end if;
  select needs_you into before from public.wa_chats where phone = p_phone;
  v := public.wa_incoming_words(p_wamid, p_phone, p_name, p_body, p_phone_id);
  select * into c from public.wa_chats where phone = p_phone;
  select count(*) into today from public.wa_messages where reply_id = 'ai' and created_at > now() - interval '1 day';
  if coalesce(v->>'id','') not in ('stop','owner') and trim(coalesce(p_body,'')) !~ '^[0-9]$' and p_body !~ '^\(sent ' and not c.opted_out and coalesce(c.quiet_until, now()) <= now() and today < 500 and (select value from public.settings where key = 'wa_auto') = 'on'
    and (select count(*) from public.wa_messages where phone = p_phone and direction = 'auto' and created_at > now() - interval '1 hour') < 20 and (select value from public.settings where key = 'wa_ai') = 'on' then
    return json_build_object('reply', v->>'reply', 'id', v->>'id', 'ai', true, 'before', coalesce(before,false),
      'past', (select json_agg(json_build_object('d', direction, 'b', left(body, 600)) order by id) from (select * from public.wa_messages where phone = p_phone and created_at > now() - interval '2 days' order by id desc limit 10) m)); end if;
  return v; end $$;
create function public.wa_ai_needs(p_phone text, p_needs boolean) returns void language sql security definer set search_path = '' as $$ update public.wa_chats set needs_you = p_needs where phone = p_phone $$;
create function public.hill_facts() returns json language sql stable security definer set search_path = '' as $$
  select json_build_object('stays', (select json_agg(json_build_object('name', name, 'place', place, 'area', area, 'price_per_person_night', price_pp, 'max_guests', max_guests, 'about', short_text, 'link', 'https://kalimpahar.com/stay/' || id)) from public.stays where status = 'live' and (select value from public.settings where key = 'stays_open') = 'on'),
    'weather', (select json_agg(json_build_object('place', base, 'day', day, 'min', t_min, 'max', t_max, 'rain_mm', rain, 'morning_cloud_percent', cloud)) from public.hill_weather where day between (now() at time zone 'Asia/Kolkata')::date and (now() at time zone 'Asia/Kolkata')::date + 6),
    'official_warnings', (select json_agg(title) from public.hill_alerts where kind = 'official' and not hidden and coalesce(until, seen_at + interval '1 day') > now())) $$;
revoke execute on function public.wa_incoming(text,text,text,text,text), public.wa_ai_needs(text,boolean), public.hill_facts() from public, anon, authenticated;
grant execute on function public.wa_incoming(text,text,text,text,text), public.wa_incoming_words(text,text,text,text,text), public.wa_ai_needs(text,boolean), public.hill_facts() to service_role;

-- a notification on the owner's phone for each new message, trip and stay request
create function public.push_now(p_title text, p_body text, p_go text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.push_devices) then return; end if;
  perform net.http_post(url := 'https://xsmhlcbxlujxvoltmezj.supabase.co/functions/v1/push', body := jsonb_build_object('title', left(p_title,80), 'body', left(p_body,200), 'go', p_go),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-agent-key', (select decrypted_secret from vault.decrypted_secrets where name = 'ig_cron_key')), timeout_milliseconds := 20000);
exception when others then null; end $$; -- a notification that fails must never stop a guest's message from being saved
create function public.push_row() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name = 'wa_messages' then
    if new.direction = 'in' and new.body <> 'Signed in on the website' then perform public.push_now(coalesce(nullif((select name from public.wa_chats where phone = new.phone), ''), '+' || new.phone) || ' on WhatsApp', new.body, 'whatsapp'); end if;
  elsif tg_table_name = 'trip_requests' then
    if tg_op = 'INSERT' and new.consent_at is not null and new.status = 'made' then perform public.push_now(new.guest_name || ' made a trip plan', new.places || ', ' || new.nights || ' nights, ' || new.people || ' people', 'trips');
    elsif new.status = 'asked' and new.consent_at is not null and (tg_op = 'INSERT' or old.status = 'made') then perform public.push_now(new.guest_name || ' sent you a trip', new.places || ', ' || new.nights || ' nights, ' || new.people || ' people', 'trips'); end if;
  elsif tg_table_name = 'stay_bookings' then
    if new.status = 'asked' and new.consent_at is not null then perform public.push_now(new.guest_name || ' asked for a homestay', new.nights || ' nights, ' || new.guests || ' guests', 'stays'); end if;
  elsif tg_table_name = 'hill_alerts' then
    if new.kind = 'official' and new.severity in ('Severe','Extreme') then perform public.push_now('Official warning for the hills', new.title, 'trips'); end if; end if;
  return null; end $$;
create trigger push_wa after insert on public.wa_messages for each row execute function public.push_row();
create trigger push_trip after insert or update of status on public.trip_requests for each row execute function public.push_row();
create trigger push_stay after insert on public.stay_bookings for each row execute function public.push_row();
create trigger push_alert after insert on public.hill_alerts for each row execute function public.push_row();
revoke execute on function public.push_now(text,text,text), public.push_row() from public, anon, authenticated;

create function public.hills_poke() returns void language plpgsql security definer set search_path = '' as $$
begin perform net.http_post(url := 'https://xsmhlcbxlujxvoltmezj.supabase.co/functions/v1/hills', body := '{}'::jsonb,
  headers := jsonb_build_object('Content-Type', 'application/json', 'x-agent-key', (select decrypted_secret from vault.decrypted_secrets where name = 'ig_cron_key')), timeout_milliseconds := 60000); end $$;
revoke execute on function public.hills_poke() from public, anon, authenticated;
select cron.schedule('hill-weather', '23 */3 * * *', 'select public.hills_poke()');
