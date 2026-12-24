-- Homestays. Guests ask to book, pay the homestay directly, and the homestay pays Kalimpahar a commission after the stay.
-- Visitors see nothing at all until the page is switched on in the dashboard AND at least one homestay is ready.
create table public.stays (
  id text primary key check (id ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(id) between 3 and 60),
  name text not null check (char_length(name) between 2 and 80),
  status text not null default 'draft' check (status in ('draft','live','paused')),
  area text not null default 'Kalimpong' check (area in ('Kalimpong','Darjeeling','Kurseong','Other')),
  place text not null default '' check (char_length(place) <= 80),
  price_pp numeric(10,2) check (price_pp > 0),
  meals text[] not null default '{}' check (meals <@ array['breakfast','lunch','snacks','dinner']),
  rooms integer check (rooms between 1 and 60),
  max_guests integer check (max_guests between 1 and 200),
  short_text text not null default '' check (char_length(short_text) <= 160),
  description text not null default '' check (char_length(description) <= 3000),
  wifi text not null default '' check (char_length(wifi) <= 120),
  road text not null default '' check (char_length(road) <= 200),
  getting_there text not null default '' check (char_length(getting_there) <= 400),
  good_to_know text not null default '' check (char_length(good_to_know) <= 600),
  photos text[] not null default '{}' check (cardinality(photos) <= 10 and array_to_string(photos, ' ') ~ '^((https://[^ ]+|/img/[^ ]+)( |$))*$'),
  visited_on date,
  sort integer not null default 100,
  -- only the owner of the shop sees these
  owner_name text not null default '' check (char_length(owner_name) <= 80),
  owner_phone text not null default '' check (owner_phone ~ '^([6-9][0-9]{9})?$'),
  commission_pct numeric(4,1) not null default 12 check (commission_pct between 0 and 50),
  terms_ok boolean not null default false,
  photos_ok boolean not null default false,
  certificate text not null default '' check (char_length(certificate) <= 80),
  private_notes text not null default '' check (char_length(private_notes) <= 2000),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  constraint ready_to_show check (status <> 'live' or (price_pp is not null and place <> '' and short_text <> '' and max_guests is not null and cardinality(photos) > 0 and owner_phone <> '' and terms_ok and photos_ok))
);

create table public.stay_bookings (
  id uuid primary key default gen_random_uuid(),
  code text not null unique default 'KS-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), status_at timestamptz not null default now(),
  stay_id text not null references public.stays(id) on update cascade on delete restrict,
  guest_name text not null check (char_length(guest_name) between 1 and 60),
  phone text not null check (phone ~ '^[6-9][0-9]{9}$'),
  check_in date not null,
  nights integer not null check (nights between 1 and 60),
  guests integer not null check (guests between 1 and 200),
  message text not null default '' check (char_length(message) <= 500),
  source text not null default 'website' check (char_length(source) <= 40),
  consent_at timestamptz,
  status text not null default 'asked' check (status in ('asked','confirmed','stayed','paid','cancelled')),
  -- copied from the homestay when the booking is made, so a later change never rewrites an old booking
  price_pp numeric(10,2), commission_pct numeric(4,1) not null default 0 check (commission_pct between 0 and 50),
  bill numeric(10,2) check (bill > 0),
  commission numeric(10,2) generated always as (round(coalesce(bill, 0) * commission_pct / 100, 2)) stored,
  notes text not null default '' check (char_length(notes) <= 1000),
  constraint bill_after_stay check (status not in ('stayed','paid') or bill is not null)
);
create index stay_bookings_stay_idx on public.stay_bookings (stay_id);
create index stay_bookings_created_idx on public.stay_bookings (created_at desc);
create index stay_bookings_phone_idx on public.stay_bookings (phone, created_at desc);

create function public.stays_touch() returns trigger language plpgsql set search_path = '' as $$
begin
  if (to_jsonb(new) - '{updated_at,owner_name,owner_phone,commission_pct,terms_ok,photos_ok,certificate,private_notes}'::text[]) is distinct from (to_jsonb(old) - '{updated_at,owner_name,owner_phone,commission_pct,terms_ok,photos_ok,certificate,private_notes}'::text[]) then new.updated_at := now(); end if;
  return new;
end $$;
create trigger stays_touch before update on public.stays for each row execute function public.stays_touch();

create function public.stay_booking_fill() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' or new.stay_id is distinct from old.stay_id then
    select s.price_pp, s.commission_pct into new.price_pp, new.commission_pct from public.stays s where s.id = new.stay_id;
    if not found then raise exception 'Choose a homestay.'; end if;
  end if;
  if tg_op = 'UPDATE' then new.updated_at := now(); if new.status is distinct from old.status then new.status_at := now(); end if; end if;
  return new;
end $$;
create trigger stay_booking_fill before insert or update on public.stay_bookings for each row execute function public.stay_booking_fill();

-- the switch. It is private, so visitors cannot even see that it exists
insert into public.settings (key, value, is_public) values ('stays_open', 'off', false) on conflict (key) do nothing;
create function public.stays_open() returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select value = 'on' from public.settings where key = 'stays_open'), false) $$;

alter table public.stays enable row level security; alter table public.stay_bookings enable row level security;
revoke all on public.stays, public.stay_bookings from anon, authenticated;
grant select, insert, update, delete on public.stays, public.stay_bookings to authenticated;
grant select (id, name, area, place, price_pp, meals, rooms, max_guests, short_text, description, wifi, road, getting_there, good_to_know, photos, visited_on, sort, updated_at) on public.stays to anon;
create policy "admin only" on public.stays for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.stay_bookings for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
-- "status" is not readable by visitors, so the rule sits in a function
create function public.stay_shown(p_id text) returns boolean language sql stable security definer set search_path = '' as $$
  select public.stays_open() and exists (select 1 from public.stays where id = p_id and status = 'live') $$;
create policy "visitors see ready homestays" on public.stays for select to anon using (public.stay_shown(id));

-- changes whenever something a visitor can see changes
create function public.stay_print(s public.stays) returns text language sql stable set search_path = '' as $$
  select md5(concat_ws('|', s.id, s.name, s.area, s.place, s.price_pp, s.meals::text, s.rooms, s.max_guests, s.short_text, s.description, s.wifi, s.road, s.getting_there, s.good_to_know, s.photos::text, s.visited_on, s.sort)) $$;

-- a guest asks for dates. Asking again for the same homestay and day updates the first request instead of adding another
create function public.submit_stay_request(p_stay text, p_name text, p_phone text, p_check_in date, p_nights integer, p_guests integer, p_message text, p_source text, p_consent boolean)
returns json language plpgsql security definer set search_path = '' as $$
declare s public.stays; d date := (now() at time zone 'Asia/Kolkata')::date; v_code text;
begin
  if p_consent is not true then raise exception 'consent required'; end if;
  if not public.stay_shown(p_stay) then return json_build_object('status', 'closed'); end if;
  select * into s from public.stays where id = p_stay;
  if p_check_in is null or p_check_in < d or p_check_in > d + 365 then raise exception 'choose a day in the next year'; end if;
  if p_guests > s.max_guests then return json_build_object('status', 'full', 'max', s.max_guests); end if;
  if (select count(*) from public.stay_bookings where created_at > now() - interval '1 hour') >= 200
    or (select count(*) from public.stay_bookings where phone = p_phone and created_at > now() - interval '1 day') >= 6 then raise exception 'too many requests, try later'; end if;
  update public.stay_bookings b set guest_name = trim(p_name), nights = p_nights, guests = p_guests, message = left(trim(coalesce(p_message, '')), 500), consent_at = now()
    where b.stay_id = p_stay and b.phone = p_phone and b.check_in = p_check_in and b.status = 'asked' returning b.code into v_code;
  if v_code is null then
    insert into public.stay_bookings (stay_id, guest_name, phone, check_in, nights, guests, message, source, consent_at)
    values (p_stay, trim(p_name), p_phone, p_check_in, p_nights, p_guests, left(trim(coalesce(p_message, '')), 500), left(coalesce(nullif(trim(p_source), ''), 'website'), 40), now()) returning code into v_code;
  end if;
  return json_build_object('status', 'ok', 'code', v_code);
end $$;

revoke all on function public.stays_touch(), public.stay_booking_fill(), public.stays_open(), public.stay_shown(text), public.stay_print(public.stays), public.submit_stay_request(text,text,text,date,integer,integer,text,text,boolean) from public, anon, authenticated;
grant execute on function public.stay_shown(text), public.submit_stay_request(text,text,text,date,integer,integer,text,text,boolean) to anon, authenticated;
grant execute on function public.stay_print(public.stays) to authenticated;

-- the website build also reads the homestays, but only when the page is switched on
create or replace function public.site_data() returns json language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'products', (select coalesce(json_agg(to_jsonb(p) - '{cost_price,supplier,private_notes,low_stock_at,created_at}'::text[] order by p.sort, p.id), '[]') from public.products p where p.status in ('soon','live')),
    'prints', (select coalesce(json_object_agg(p.id, public.product_print(p)), '{}') from public.products p where p.status in ('soon','live')),
    'stays', (select coalesce(json_agg(json_build_object('id', s.id, 'name', s.name, 'area', s.area, 'place', s.place, 'price_pp', s.price_pp, 'meals', s.meals, 'rooms', s.rooms, 'max_guests', s.max_guests, 'short_text', s.short_text, 'description', s.description, 'wifi', s.wifi, 'road', s.road, 'getting_there', s.getting_there, 'good_to_know', s.good_to_know, 'photos', s.photos, 'visited_on', s.visited_on, 'sort', s.sort, 'updated_at', s.updated_at) order by s.sort, s.name), '[]') from public.stays s where s.status = 'live' and public.stays_open()),
    'stay_prints', (select coalesce(json_object_agg(s.id, public.stay_print(s)), '{}') from public.stays s where s.status = 'live' and public.stays_open()),
    'settings', (select json_object_agg(key, value) from public.settings where is_public)) $$;

-- the nightly publish notices homestay changes, and the staff watch new requests, arrivals and commission
do $do$
declare f text; a text; b text;
begin
  f := pg_get_functiondef('public.publish_site(boolean)'::regprocedure);
  a := $a$ from public.settings where is_public),'')) into fp;$a$;
  b := $b$ from public.settings where is_public),'') || coalesce((select string_agg(public.stay_print(s), ',' order by s.id) from public.stays s where s.status = 'live' and public.stays_open()),'')) into fp;$b$;
  if position(a in f) = 0 then raise exception 'the publish rule was not found'; end if;
  execute replace(f, a, b);

  f := pg_get_functiondef('public.run_staff(text)'::regprocedure);
  a := $a$    select count(*) into a from public.wa_chats where needs_you;$a$;
  b := $b$    for r in select bk.*, st.name stay from public.stay_bookings bk join public.stays st on st.id = bk.stay_id where bk.status = 'asked' order by bk.created_at limit 50 loop
      k := k || ('stay:' || r.id);
      perform public.put_task('care', 'stay:' || r.id, r.guest_name || ' wants to stay at ' || r.stay, to_char(r.check_in, 'DD Mon') || ', ' || r.nights || case when r.nights = 1 then ' night, ' else ' nights, ' end || r.guests || case when r.guests = 1 then ' guest' else ' guests' end || '. Code ' || r.code || '. Ask the homestay if there is room, then answer.', 'stays');
    end loop;
    for r in select bk.*, st.name stay from public.stay_bookings bk join public.stays st on st.id = bk.stay_id where bk.status = 'confirmed' and bk.check_in < d order by bk.check_in limit 50 loop
      k := k || ('arrived:' || r.id);
      perform public.put_task('care', 'arrived:' || r.id, 'Did ' || r.guest_name || ' reach ' || r.stay || '?', 'They were due on ' || to_char(r.check_in, 'DD Mon') || '. When the stay is over, change it to Stayed and enter the bill. Code ' || r.code || '.', 'stays', r.phone, 'Hello ' || r.guest_name || ', this is Naveen from Kalimpahar. Did you reach ' || r.stay || ' well? How is your stay so far?');
    end loop;
    select count(*) into a from public.wa_chats where needs_you;$b$;
  if position(a in f) = 0 then raise exception 'the customer care rule was not found'; end if;
  f := replace(f, a, b);
  a := $a$    for r in select * from public.products where status in ('soon','live') and price is not null and (cost_price is null or cost_price > price * 0.65) loop$a$;
  b := $b$    for r in select bk.*, st.name stay, st.owner_name, st.owner_phone from public.stay_bookings bk join public.stays st on st.id = bk.stay_id where bk.status = 'stayed' and bk.commission > 0 and bk.status_at < now() - interval '3 days' order by bk.status_at limit 50 loop
      k := k || ('commission:' || r.id);
      perform public.put_task('accounts', 'commission:' || r.id, r.stay || ' owes you ₹' || to_char(r.commission, 'FM999999990'), 'Commission for ' || r.guest_name || ', booking ' || r.code || '.', 'stays', r.owner_phone, 'Namaste' || case when r.owner_name <> '' then ' ' || r.owner_name else '' end || ', this is Naveen from Kalimpahar. A small reminder that the commission of ₹' || to_char(r.commission, 'FM999999990') || ' for booking ' || r.code || ' (' || r.guest_name || ') is still to be paid. Thank you.');
    end loop;
    for r in select * from public.products where status in ('soon','live') and price is not null and (cost_price is null or cost_price > price * 0.65) loop$b$;
  if position(a in f) = 0 then raise exception 'the accounts rule was not found'; end if;
  execute replace(f, a, b);
end $do$;
