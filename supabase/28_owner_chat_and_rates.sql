-- Naveen edits what an owner sent before it goes live, sets a commission for each homestay, and talks to owners inside the dashboard.
alter table public.stay_owners add column pct numeric(4,1) check (pct between 0 and 50); -- a special rate, set before they agree. Empty means the usual one in settings

-- the chat. An owner reads and writes only through the functions below, and only their own chat
create table public.owner_messages (
  id bigint generated always as identity primary key, owner_id uuid not null references public.stay_owners(id) on delete cascade,
  from_owner boolean not null, auto boolean not null default false, -- auto: written by the system, such as a new commission rate
  body text not null check (char_length(body) between 1 and 2000), created_at timestamptz not null default now(), seen_at timestamptz);
create index owner_messages_owner on public.owner_messages (owner_id, id desc);
create index owner_messages_new on public.owner_messages (owner_id) where seen_at is null;
alter table public.owner_messages enable row level security; revoke all on public.owner_messages from anon, authenticated;
grant select on public.owner_messages to authenticated;
create policy "admin only" on public.owner_messages for select to authenticated using ((select public.is_admin()));

create function public.owner_note(p_owner uuid, p_body text) returns void language sql security definer set search_path = '' as $$
  insert into public.owner_messages (owner_id, from_owner, auto, body) values (p_owner, false, true, p_body) $$;

create function public.owner_unread() returns int language sql stable security definer set search_path = '' as $$
  select count(*)::int from public.owner_messages m where m.owner_id = (public.stay_owner()).id and not m.from_owner and m.seen_at is null $$;

-- opening the chat marks Kalimpahar's messages as seen
create function public.owner_chat() returns json language plpgsql security definer set search_path = '' as $$
declare o public.stay_owners := public.stay_owner();
begin
  if o.id is null then raise exception 'not allowed'; end if;
  update public.owner_messages set seen_at = now() where owner_id = o.id and not from_owner and seen_at is null;
  return coalesce((select json_agg(x order by x.id) from (select m.id, m.from_owner as mine, m.auto, m.body, m.created_at, m.seen_at from public.owner_messages m where m.owner_id = o.id order by m.id desc limit 200) x), '[]'::json);
end $$;
create function public.owner_say(p_body text) returns json language plpgsql security definer set search_path = '' as $$
declare o public.stay_owners; b text := trim(both E' \n\r\t' from coalesce(p_body, ''));
begin
  select * into o from public.stay_owners where id = (public.stay_owner()).id for update;
  if o.id is null then raise exception 'not allowed'; end if;
  if b = '' then raise exception 'Write a message first.'; end if;
  if char_length(b) > 2000 then raise exception 'That message is too long. Send it in two parts.'; end if;
  if (select count(*) from public.owner_messages where owner_id = o.id and from_owner and created_at > now() - interval '1 hour') >= 60 then raise exception 'That is a lot of messages. Wait a little, or message us on WhatsApp.'; end if;
  insert into public.owner_messages (owner_id, from_owner, body) values (o.id, true, b);
  return public.owner_chat();
end $$;
create function public.owner_tell(p_owner uuid, p_body text) returns bigint language plpgsql security definer set search_path = '' as $$
declare b text := trim(both E' \n\r\t' from coalesce(p_body, '')); n bigint;
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  if b = '' then raise exception 'Write a message first.'; end if;
  if char_length(b) > 2000 then raise exception 'That message is too long. Send it in two parts.'; end if;
  update public.owner_messages set seen_at = now() where owner_id = p_owner and from_owner and seen_at is null;
  insert into public.owner_messages (owner_id, from_owner, body) values (p_owner, false, b) returning id into n; return n;
end $$;
create function public.owner_read(p_owner uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  update public.owner_messages set seen_at = now() where owner_id = p_owner and from_owner and seen_at is null;
end $$;

-- Naveen saves the homestay with his own changes. p holds every field of the homestay form in the dashboard
create function public.owner_accept(p_id uuid, p_sent_at timestamptz, p jsonb) returns json language plpgsql security definer set search_path = '' as $$
declare o public.stay_owners; r public.stays; s public.stays; sid text; base text; i int := 1; fresh boolean; was numeric;
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  select * into o from public.stay_owners where id = p_id for update;
  if o.id is null or o.blocked then raise exception 'This owner cannot be approved.'; end if;
  if o.sent_at is distinct from p_sent_at then raise exception 'The owner sent a change just now. Open it again and look once more.'; end if;
  r := jsonb_populate_record(null::public.stays, p); sid := o.stay_id; fresh := sid is null; was := o.agreed_pct;
  if char_length(trim(coalesce(r.name, ''))) < 2 then raise exception 'Give it a name.'; end if;
  if fresh then
    base := trim(both '-' from left(trim(both '-' from regexp_replace(lower(r.name), '[^a-z0-9]+', '-', 'g')), 50)); if char_length(base) < 3 then base := 'homestay-' || lower(replace(o.code, 'KH-', '')); end if;
    sid := base; while exists (select 1 from public.stays where id = sid) loop i := i + 1; sid := base || '-' || i; end loop;
    insert into public.stays (id, name, status) values (sid, r.name, 'draft');
  end if;
  -- linked first, so that the owner's page follows the homestay. Their number counts as checked, because Naveen ticks that he talked to them
  update public.stay_owners set phone_ok = true, stay_id = sid, state = 'ok', reply = '' where id = o.id;
  update public.stays set name = r.name, area = coalesce(r.area, 'Kalimpong'), place = coalesce(r.place, ''), price_pp = r.price_pp, meals = coalesce(r.meals, '{}'), rooms = r.rooms, max_guests = r.max_guests, short_text = coalesce(r.short_text, ''), description = coalesce(r.description, ''),
    wifi = coalesce(r.wifi, ''), road = coalesce(r.road, ''), getting_there = coalesce(r.getting_there, ''), good_to_know = coalesce(r.good_to_know, ''), photos = coalesce(r.photos, '{}'), photo_info = coalesce(r.photo_info, '{}'), section_text = coalesce(r.section_text, '{}'),
    certificate = coalesce(r.certificate, ''), private_notes = coalesce(r.private_notes, ''), visited_on = r.visited_on, sort = coalesce(r.sort, 100), owner_name = coalesce(nullif(r.owner_name, ''), o.name), owner_phone = coalesce(nullif(r.owner_phone, ''), o.phone),
    terms_ok = coalesce(r.terms_ok, false), photos_ok = coalesce(r.photos_ok, false), commission_pct = coalesce(r.commission_pct, o.agreed_pct, 15), status = coalesce(r.status, 'draft') where id = sid returning * into s;
  -- the owner's own form now shows what was approved, unless they have started on something newer
  if o.form_at is null or o.sent_at is null or o.form_at <= o.sent_at then
    update public.stay_owners set form = public.stay_form(s) || jsonb_build_object('paper', coalesce(o.form->>'paper', '')), form_at = o.sent_at where id = o.id; end if;
  if fresh and was is not null and was <> s.commission_pct then perform public.owner_note(o.id, 'Your commission is now ' || (s.commission_pct::float8)::text || '%. It was ' || (was::float8)::text || '%.'); end if;
  if s.status <> 'live' then perform public.owner_note(o.id, 'We have checked and approved your homestay details.'); end if;
  return json_build_object('stay', sid, 'new', fresh);
end $$;

-- the owner hears about a new rate and about going live, and their form follows what Naveen edits later
create function public.stay_tells_owner() returns trigger language plpgsql security definer set search_path = '' as $$
declare o public.stay_owners;
begin
  select * into o from public.stay_owners where stay_id = new.id; if o.id is null then return null; end if;
  if new.commission_pct <> old.commission_pct and old.owner_phone <> '' then perform public.owner_note(o.id, 'Your commission is now ' || (new.commission_pct::float8)::text || '%. It was ' || (old.commission_pct::float8)::text || '%. Bookings already made keep the old rate.'); end if;
  if new.status = 'live' and old.status <> 'live' then perform public.owner_note(o.id, 'Good news. Your homestay is approved and is going on our website. It shows there in a few minutes.'); end if;
  if o.state = 'ok' and o.form <> '{}' and (o.form_at is null or o.sent_at is null or o.form_at <= o.sent_at) and public.stay_form(new) is distinct from public.stay_form(old) then
    update public.stay_owners set form = public.stay_form(new) || jsonb_build_object('paper', coalesce(o.form->>'paper', '')) where id = o.id; end if;
  return null;
end $$;
create trigger stay_tells_owner after update on public.stays for each row execute function public.stay_tells_owner();
-- asking for a change also lands in the chat
create function public.owner_fix_note() returns trigger language plpgsql security definer set search_path = '' as $$
begin insert into public.owner_messages (owner_id, from_owner, body) values (new.id, false, 'Please change this in your homestay details: ' || new.reply); return null; end $$;
create trigger owner_fix_note after update on public.stay_owners for each row when (new.state = 'fix' and new.reply <> '' and (old.state <> 'fix' or old.reply <> new.reply)) execute function public.owner_fix_note();

-- the owner's page: a special rate if there is one, and how many new messages
do $do$
declare f text; a text;
begin
  f := pg_get_functiondef('public.owner_home()'::regprocedure); a := 'coalesce(s.commission_pct, o.agreed_pct, (select';
  if position(a in f) = 0 then raise exception 'owner_home changed'; end if;
  f := replace(f, a, 'coalesce(s.commission_pct, o.agreed_pct, o.pct, (select'); a := $a$'phone_ok', o.phone_ok,$a$;
  if position(a in f) = 0 then raise exception 'owner_home changed'; end if;
  execute replace(f, a, a || $b$ 'unread', public.owner_unread(),$b$);
  f := pg_get_functiondef('public.owner_save(jsonb,boolean,boolean)'::regprocedure); a := 'coalesce(s.commission_pct, (select';
  if position(a in f) = 0 then raise exception 'owner_save changed'; end if;
  execute replace(f, a, 'coalesce(s.commission_pct, o.pct, (select');
end $do$;

revoke all on function public.owner_note(uuid,text), public.owner_unread(), public.owner_chat(), public.owner_say(text), public.owner_tell(uuid,text), public.owner_read(uuid), public.owner_accept(uuid,timestamptz,jsonb), public.stay_tells_owner(), public.owner_fix_note() from public, anon, authenticated;
grant execute on function public.owner_unread(), public.owner_chat(), public.owner_say(text), public.owner_tell(uuid,text), public.owner_read(uuid), public.owner_accept(uuid,timestamptz,jsonb) to authenticated;
