-- Homestay owners: their own account, a form with photos, and a page with their bookings and commission.
-- An owner can read no table. owner_home() gives them only their own homestay, and owner_save() is the only thing they can change.
-- Nothing an owner writes reaches the website by itself: Naveen checks it, and owner_approve() copies it to the homestay.
create table public.stay_owners (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  user_id uuid unique references auth.users(id) on delete set null,
  name text not null check (char_length(name) between 2 and 80),
  phone text not null unique check (phone ~ '^[6-9][0-9]{9}$'),
  -- the owner sends this code from their own WhatsApp, which shows that the number is theirs
  code text not null default 'KH-' || (1000 + floor(random() * 9000))::int,
  phone_ok boolean not null default false,
  stay_id text unique references public.stays(id) on update cascade on delete set null,
  blocked boolean not null default false,
  form jsonb not null default '{}' check (jsonb_typeof(form) = 'object' and char_length(form::text) <= 40000),
  form_at timestamptz,
  sent jsonb check (sent is null or jsonb_typeof(sent) = 'object'), -- what Naveen is asked to check. Later changes do not touch it until it is sent again
  sent_at timestamptz,
  state text not null default 'new' check (state in ('new','sent','fix','ok')),
  reply text not null default '' check (char_length(reply) <= 600),
  agreed_pct numeric(4,1) check (agreed_pct between 0 and 50), agreed_at timestamptz,
  seen_at timestamptz,
  constraint number_checked_first check (stay_id is null or phone_ok)); -- bookings are never shown to an unchecked number
alter table public.stay_owners enable row level security;
revoke all on public.stay_owners from anon, authenticated;
grant select, update, delete on public.stay_owners to authenticated;
create policy "admin only" on public.stay_owners for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));

-- homestays we already know from public lists, so that the form starts with a name and a village. The rows are not in this repository
create table public.known_homes (phone text primary key check (phone ~ '^[6-9][0-9]{9}$'), name text not null, place text not null default '', area text not null default 'Other');
alter table public.known_homes enable row level security; revoke all on public.known_homes from anon, authenticated;
grant select on public.known_homes to authenticated; grant select, insert, update, delete on public.known_homes to service_role;
create policy "admin only" on public.known_homes for select to authenticated using ((select public.is_admin()));

-- sign-ups, counted so that nobody can make hundreds. "who" is a scrambled address, and rows go after a day
create table public.owner_tries (at timestamptz not null default now(), who text not null);
create index owner_tries_at on public.owner_tries (at);
alter table public.owner_tries enable row level security; revoke all on public.owner_tries from anon, authenticated;
create function public.owner_try(p_who text) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(727401);
  delete from public.owner_tries where at < now() - interval '1 day';
  if (select count(*) from public.owner_tries where who = p_who and at > now() - interval '1 hour') >= 8 or (select count(*) from public.owner_tries where at > now() - interval '1 hour') >= 60 then return false; end if;
  insert into public.owner_tries (who) values (p_who); return true;
end $$;

insert into public.settings (key, value, is_public) values ('stay_pct', '15', false) on conflict (key) do nothing;

create function public.stay_owner() returns public.stay_owners language sql stable security definer set search_path = '' as $$
  select o.* from public.stay_owners o where o.user_id = (select auth.uid()) and not o.blocked limit 1 $$;

-- photos: public like the other website photos. Papers, such as the homestay certificate, are private: only the owner and Naveen can open them
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('homes', 'homes', true, 3145728, array['image/webp','image/jpeg']),
  ('home-papers', 'home-papers', false, 5242880, array['image/webp','image/jpeg','application/pdf']) on conflict (id) do nothing;
create function public.owner_may_upload(p_bucket text, p_name text) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.stay_owner() o where o.id is not null)
    and p_name ~ ('^' || (select auth.uid())::text || '/[a-z0-9-]{6,60}\.(webp|jpg|pdf)$')
    and (select count(*) from storage.objects x where x.bucket_id = p_bucket and x.name like (select auth.uid())::text || '/%') < case p_bucket when 'homes' then 80 else 10 end $$;
create policy "owner adds homestay files" on storage.objects for insert to authenticated with check (bucket_id in ('homes','home-papers') and public.owner_may_upload(bucket_id, name));
create policy "owner and admin see homestay files" on storage.objects for select to authenticated using (bucket_id in ('homes','home-papers') and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.is_admin())));
create policy "admin removes homestay files" on storage.objects for delete to authenticated using (bucket_id in ('homes','home-papers') and (select public.is_admin()));

-- the homestay as the form shows it
create function public.stay_form(s public.stays) returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_build_object('name', s.name, 'area', s.area, 'place', s.place, 'price_pp', s.price_pp, 'meals', s.meals, 'rooms', s.rooms, 'max_guests', s.max_guests, 'short_text', s.short_text, 'description', s.description, 'wifi', s.wifi, 'road', s.road,
    'getting_there', s.getting_there, 'good_to_know', s.good_to_know, 'photos', s.photos, 'photo_info', s.photo_info, 'section_text', s.section_text, 'certificate', s.certificate) $$;

create function public.owner_home() returns json language plpgsql security definer set search_path = '' as $$
declare o public.stay_owners := public.stay_owner(); s public.stays;
begin
  if o.id is null then return null; end if;
  update public.stay_owners set seen_at = now() where id = o.id;
  select * into s from public.stays where id = o.stay_id;
  return json_build_object('name', o.name, 'phone', o.phone, 'code', o.code, 'phone_ok', o.phone_ok, 'state', o.state, 'reply', o.reply, 'sent_at', o.sent_at,
    'changed', o.form_at is not null and (o.sent_at is null or o.form_at > o.sent_at),
    'form', case when o.form = '{}' and s.id is not null then public.stay_form(s) else o.form end,
    'known', case when s.id is null then (select json_build_object('name', k.name, 'place', k.place, 'area', k.area) from public.known_homes k where k.phone = o.phone) end,
    'pct', coalesce(s.commission_pct, o.agreed_pct, (select value::numeric from public.settings where key = 'stay_pct')), 'agreed', coalesce(s.terms_ok, false) or o.agreed_at is not null,
    'stay', case when s.id is not null then json_build_object('id', s.id, 'name', s.name, 'status', s.status, 'shown', public.stay_shown(s.id), 'price_pp', s.price_pp) end,
    -- a guest's first name only. Their number and message stay with Kalimpahar
    'bookings', coalesce((select json_agg(x) from (select b.code, split_part(trim(b.guest_name), ' ', 1) as guest, b.check_in, b.nights, b.guests, b.status, b.price_pp, b.bill, b.commission, b.commission_pct
      from public.stay_bookings b where b.stay_id = s.id order by b.check_in desc, b.created_at desc limit 300) x), '[]'::json));
end $$;

-- p_send = false keeps it for later. p_send = true asks Naveen to check it
create function public.owner_save(p jsonb, p_send boolean, p_agree boolean default false) returns json language plpgsql security definer set search_path = '' as $$
declare o public.stay_owners; s public.stays; f jsonb; k text; u text; pics text[] := '{}'; info jsonb := '{}'; t jsonb; n numeric; base text; old text[]; miss text := '';
begin
  select * into o from public.stay_owners where id = (public.stay_owner()).id for update;
  if o.id is null then raise exception 'not allowed'; end if;
  if p is null or jsonb_typeof(p) <> 'object' or char_length(p::text) > 40000 then raise exception 'That is too much to save.'; end if;
  select * into s from public.stays where id = o.stay_id;
  f := '{}';
  for k, n in select * from (values ('name',80),('place',80),('short_text',160),('description',3000),('wifi',120),('road',200),('getting_there',400),('good_to_know',600),('certificate',80)) v loop
    f := f || jsonb_build_object(k, left(trim(coalesce(p->>k, '')), n::int)); end loop;
  f := f || jsonb_build_object('area', case when p->>'area' in ('Kalimpong','Darjeeling','Kurseong','Other') then p->>'area' else 'Kalimpong' end);
  for k, n in select * from (values ('price_pp',100000),('rooms',60),('max_guests',200)) v loop
    u := coalesce(p->>k, '');
    if u = '' then f := f || jsonb_build_object(k, null);
    elsif u !~ '^[0-9]{1,6}(\.[0-9]{1,2})?$' or u::numeric < 1 or u::numeric > n or (k <> 'price_pp' and u !~ '^[0-9]+$') then raise exception '%', case k when 'price_pp' then 'Check the price.' when 'rooms' then 'Rooms can be 1 to 60.' else 'Guests can be 1 to 200.' end;
    else f := f || jsonb_build_object(k, u::numeric); end if; end loop;
  f := f || jsonb_build_object('meals', coalesce((select jsonb_agg(m.m order by m.i) from unnest(array['food','breakfast','lunch','snacks','dinner']) with ordinality m(m, i) where jsonb_typeof(p->'meals') = 'array' and p->'meals' ? m.m), '[]'));
  t := '{}'; if jsonb_typeof(p->'section_text') = 'object' then for k in select unnest(array['rooms','house','food','around']) loop
    u := left(trim(coalesce(p->'section_text'->>k, '')), 900); if u <> '' then t := t || jsonb_build_object(k, u); end if; end loop; end if;
  f := f || jsonb_build_object('section_text', t);
  -- only photos this owner added here, or that the homestay already has
  base := '/storage/v1/object/public/homes/' || o.user_id::text || '/';
  select coalesce(s.photos, '{}') || coalesce((select array_agg(x) from jsonb_array_elements_text(coalesce(o.form->'photos', '[]')) x), '{}') into old;
  if jsonb_typeof(p->'photos') = 'array' then for u in select x from jsonb_array_elements_text(p->'photos') x loop
    if not (u = any(old)) and u !~ ('^https://[a-z0-9]+\.supabase\.co' || base || '[a-z0-9-]{6,60}\.(webp|jpg)$') then raise exception 'One photo did not upload. Remove it and add it again.'; end if;
    if u = any(pics) then continue; end if; pics := pics || u;
    t := p->'photo_info'->u; if jsonb_typeof(t) = 'object' then info := info || jsonb_build_object(u, jsonb_build_object('k', case when t->>'k' in ('rooms','house','food','around') then t->>'k' else '' end, 't', left(trim(coalesce(t->>'t', '')), 120))); end if; end loop; end if;
  if cardinality(pics) > 24 then raise exception 'You can add up to 24 photos.'; end if;
  if char_length(info::text) > 12000 then raise exception 'The words under the photos are too long.'; end if;
  f := f || jsonb_build_object('photos', to_jsonb(pics), 'photo_info', info);
  u := coalesce(p->>'paper', ''); if u <> '' and u !~ ('^' || o.user_id::text || '/[a-z0-9-]{6,60}\.(webp|jpg|pdf)$') and u is distinct from o.form->>'paper' then raise exception 'The certificate did not upload. Add it again.'; end if;
  f := f || jsonb_build_object('paper', u);
  if p_send then
    select string_agg(m, ', ') into miss from (values ('name', char_length(f->>'name') >= 2), ('village', f->>'place' <> ''), ('price', f->>'price_pp' is not null), ('number of guests', f->>'max_guests' is not null), ('number of rooms', f->>'rooms' is not null), ('one short line', f->>'short_text' <> ''), ('at least 3 photos', cardinality(pics) >= 3)) v(m, ok) where not ok;
    if miss is not null then raise exception 'Still needed: %.', miss; end if;
    if p_agree is not true and o.agreed_at is null and not coalesce(s.terms_ok and s.photos_ok, false) then raise exception 'Tick the box to agree to the commission first.'; end if;
  end if;
  update public.stay_owners set form = f, form_at = now(),
    sent = case when p_send then f else sent end, sent_at = case when p_send then now() else sent_at end, state = case when p_send then 'sent' else state end, reply = case when p_send then '' else reply end,
    agreed_pct = case when p_send and p_agree and agreed_at is null then coalesce(s.commission_pct, (select value::numeric from public.settings where key = 'stay_pct')) else agreed_pct end,
    agreed_at = case when p_send and p_agree and agreed_at is null then now() else agreed_at end where id = o.id;
  return public.owner_home();
end $$;

-- Naveen says yes. p_sent_at is the version he looked at, so a later change is never approved by accident
create function public.owner_approve(p_id uuid, p_sent_at timestamptz) returns json language plpgsql security definer set search_path = '' as $$
declare o public.stay_owners; f jsonb; sid text; base text; i int := 1; made boolean := false;
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  select * into o from public.stay_owners where id = p_id for update;
  if o.id is null or o.state <> 'sent' then raise exception 'There is nothing to approve.'; end if;
  if o.sent_at is distinct from p_sent_at then raise exception 'The owner changed it just now. Open it again and look once more.'; end if;
  if not o.phone_ok then raise exception 'Check their WhatsApp number first.'; end if;
  f := o.sent; sid := o.stay_id;
  if sid is null then
    base := trim(both '-' from left(trim(both '-' from regexp_replace(lower(f->>'name'), '[^a-z0-9]+', '-', 'g')), 50)); if char_length(base) < 3 then base := 'homestay-' || lower(replace(o.code, 'KH-', '')); end if;
    sid := base; while exists (select 1 from public.stays where id = sid) loop i := i + 1; sid := base || '-' || i; end loop;
    insert into public.stays (id, name, status, commission_pct, owner_name, owner_phone, sort) values (sid, f->>'name', 'draft', coalesce(o.agreed_pct, 15), o.name, o.phone, coalesce((select max(sort) from public.stays), 0) + 10);
    made := true;
  end if;
  update public.stays set name = f->>'name', area = f->>'area', place = f->>'place', price_pp = (f->>'price_pp')::numeric, rooms = (f->>'rooms')::int, max_guests = (f->>'max_guests')::int, short_text = f->>'short_text', description = f->>'description',
    wifi = f->>'wifi', road = f->>'road', getting_there = f->>'getting_there', good_to_know = f->>'good_to_know', certificate = f->>'certificate', meals = array(select jsonb_array_elements_text(f->'meals')),
    photos = array(select jsonb_array_elements_text(f->'photos')), photo_info = f->'photo_info', section_text = f->'section_text', terms_ok = terms_ok or o.agreed_at is not null, photos_ok = photos_ok or o.agreed_at is not null where id = sid;
  update public.stay_owners set stay_id = sid, state = 'ok', reply = '' where id = o.id;
  return json_build_object('stay', sid, 'new', made);
end $$;

revoke all on function public.owner_try(text), public.stay_owner(), public.owner_may_upload(text,text), public.stay_form(public.stays), public.owner_home(), public.owner_save(jsonb,boolean,boolean), public.owner_approve(uuid,timestamptz) from public, anon, authenticated;
grant execute on function public.owner_may_upload(text,text), public.owner_home(), public.owner_save(jsonb,boolean,boolean), public.owner_approve(uuid,timestamptz) to authenticated;
grant execute on function public.owner_try(text) to service_role;
grant select, insert, update, delete on public.stay_owners to service_role;
