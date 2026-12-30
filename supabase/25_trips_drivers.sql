-- Trips sent from the planner, and the drivers who can take them.
-- Visitors can only send a trip. They can read neither table, so a driver's name, number or rate can never reach the website.
create table public.drivers (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  name text not null check (char_length(name) between 2 and 80),
  phone text not null default '' check (phone ~ '^([6-9][0-9]{9})?$'),
  status text not null default 'talking' check (status in ('to_call','talking','ready','paused')),
  base text not null default '' check (char_length(base) <= 60),
  areas text[] not null default '{}' check (areas <@ array['kalimpong','darjeeling','kurseong','gangtok','north','silk','south','pelling','plains']),
  vehicle text not null default '' check (char_length(vehicle) <= 60),
  car_number text not null default '' check (char_length(car_number) <= 20),
  seats integer check (seats between 1 and 30),
  day_rate numeric(10,2) check (day_rate > 0),
  njp_rate numeric(10,2) check (njp_rate > 0),
  shared boolean not null default false,
  commission_pct numeric(4,1) not null default 10 check (commission_pct between 0 and 50),
  terms_ok boolean not null default false, papers_ok boolean not null default false, sikkim_ok boolean not null default false,
  notes text not null default '' check (char_length(notes) <= 2000),
  -- a driver can be given a trip only with a number, a rate, papers seen and the commission agreed
  constraint driver_ready check (status <> 'ready' or (phone <> '' and vehicle <> '' and seats is not null and day_rate is not null and terms_ok and papers_ok))
);
create table public.trip_requests (
  id uuid primary key default gen_random_uuid(),
  code text not null unique default 'KT-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), status_at timestamptz not null default now(),
  guest_name text not null check (char_length(guest_name) between 1 and 60),
  phone text not null check (phone ~ '^[6-9][0-9]{9}$'),
  start_on date not null, nights integer not null check (nights between 1 and 30), people integer not null check (people between 1 and 60),
  budget numeric(10,2) check (budget >= 0), cost_low numeric(10,2) check (cost_low >= 0), cost_high numeric(10,2) check (cost_high >= 0),
  places text not null default '' check (char_length(places) <= 200),
  plan text not null default '' check (char_length(plan) <= 3000),
  query text not null default '' check (char_length(query) <= 600 and query ~ '^[A-Za-z0-9=&._%+-]*$'),
  message text not null default '' check (char_length(message) <= 500),
  source text not null default 'website' check (char_length(source) <= 40),
  consent_at timestamptz,
  status text not null default 'asked' check (status in ('asked','planning','confirmed','travelled','paid','cancelled')),
  driver_id uuid references public.drivers(id) on delete restrict,
  driver_bill numeric(10,2) check (driver_bill > 0), driver_pct numeric(4,1) not null default 0 check (driver_pct between 0 and 50),
  commission numeric(10,2) generated always as (round(coalesce(driver_bill, 0) * driver_pct / 100, 2)) stored,
  notes text not null default '' check (char_length(notes) <= 2000)
);
create index trip_requests_created_idx on public.trip_requests (created_at desc);
create index trip_requests_phone_idx on public.trip_requests (phone, created_at desc);
create index trip_requests_driver_idx on public.trip_requests (driver_id);

-- the driver's commission is copied when the trip is given to them, so a later change never rewrites an old trip
create function public.trip_fill() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' or new.driver_id is distinct from old.driver_id then new.driver_pct := coalesce((select commission_pct from public.drivers where id = new.driver_id), 0); end if;
  if tg_op = 'UPDATE' then new.updated_at := now(); if new.status is distinct from old.status then new.status_at := now(); end if; end if;
  return new; end $$;
create trigger trip_fill before insert or update on public.trip_requests for each row execute function public.trip_fill();
create function public.driver_touch() returns trigger language plpgsql set search_path = '' as $$ begin new.updated_at := now(); return new; end $$;
create trigger driver_touch before update on public.drivers for each row execute function public.driver_touch();

alter table public.drivers enable row level security; alter table public.trip_requests enable row level security;
revoke all on public.drivers, public.trip_requests from anon, authenticated;
grant select, insert, update, delete on public.drivers, public.trip_requests to authenticated;
create policy "admin only" on public.drivers for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.trip_requests for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));

-- a visitor sends a plan. The same person, same day again updates the first one instead of adding another
create function public.submit_trip(p_name text, p_phone text, p_start date, p_nights integer, p_people integer, p_budget numeric, p_low numeric, p_high numeric, p_places text, p_plan text, p_query text, p_message text, p_source text, p_consent boolean)
returns json language plpgsql security definer set search_path = '' as $$
declare d date := (now() at time zone 'Asia/Kolkata')::date; v_code text; q text := left(coalesce(p_query, ''), 600);
begin
  if p_consent is not true then raise exception 'consent required'; end if;
  if p_start is null or p_start < d or p_start > d + 520 then raise exception 'choose a day in the coming year'; end if;
  if (select count(*) from public.trip_requests where created_at > now() - interval '1 hour') >= 200 or (select count(*) from public.trip_requests where phone = p_phone and created_at > now() - interval '1 day') >= 6 then raise exception 'too many requests, try later'; end if;
  if q !~ '^[A-Za-z0-9=&._%+-]*$' then q := ''; end if;
  update public.trip_requests set guest_name = trim(p_name), nights = p_nights, people = p_people, budget = p_budget, cost_low = p_low, cost_high = p_high, places = left(coalesce(p_places,''),200), plan = left(coalesce(p_plan,''),3000), query = q, message = left(trim(coalesce(p_message,'')),500), consent_at = now()
    where phone = p_phone and start_on = p_start and status = 'asked' returning code into v_code;
  if v_code is null then
    insert into public.trip_requests (guest_name, phone, start_on, nights, people, budget, cost_low, cost_high, places, plan, query, message, source, consent_at)
    values (trim(p_name), p_phone, p_start, p_nights, p_people, p_budget, p_low, p_high, left(coalesce(p_places,''),200), left(coalesce(p_plan,''),3000), q, left(trim(coalesce(p_message,'')),500), left(coalesce(nullif(trim(p_source),''),'website'),40), now()) returning code into v_code; end if;
  return json_build_object('status', 'ok', 'code', v_code); end $$;
revoke all on function public.trip_fill(), public.driver_touch(), public.submit_trip(text,text,date,integer,integer,numeric,numeric,numeric,text,text,text,text,text,boolean) from public, anon, authenticated;
grant execute on function public.submit_trip(text,text,date,integer,integer,numeric,numeric,numeric,text,text,text,text,text,boolean) to anon, authenticated;

-- a new trip and an unpaid driver commission show on the Today page
do $do$ declare f text; a text; b text; begin
  f := pg_get_functiondef('public.run_staff(text)'::regprocedure);
  a := $a$    for r in select bk.*, st.name stay from public.stay_bookings bk join public.stays st on st.id = bk.stay_id where bk.status = 'asked'$a$;
  b := $b$    for r in select * from public.trip_requests where status = 'asked' order by created_at limit 50 loop
      k := k || ('trip:' || r.id);
      perform public.put_task('care', 'trip:' || r.id, r.guest_name || ' sent a trip plan', to_char(r.start_on, 'DD Mon') || ', ' || r.nights || case when r.nights = 1 then ' night, ' else ' nights, ' end || r.people || case when r.people = 1 then ' person' else ' people' end || '. ' || r.places || '. Code ' || r.code || '. Ask the homestays and a driver, then answer.', 'trips');
    end loop;
$b$ || a;
  if (length(f) - length(replace(f, a, ''))) / length(a) <> 1 then raise exception 'the customer care rule was not found'; end if;
  f := replace(f, a, b);
  a := $a$    for r in select bk.*, st.name stay, st.owner_name, st.owner_phone from public.stay_bookings bk$a$;
  b := $b$    for r in select t.*, v.name driver, v.phone driver_phone from public.trip_requests t join public.drivers v on v.id = t.driver_id where t.status = 'travelled' and t.commission > 0 and t.status_at < now() - interval '3 days' order by t.status_at limit 50 loop
      k := k || ('ridepay:' || r.id);
      perform public.put_task('accounts', 'ridepay:' || r.id, r.driver || ' owes you ₹' || to_char(r.commission, 'FM999999990'), 'Commission for trip ' || r.code || '.', 'trips', r.driver_phone, 'Namaste ' || r.driver || ', this is Naveen from Kalimpahar. A small reminder that the commission of ₹' || to_char(r.commission, 'FM999999990') || ' for trip ' || r.code || ' is still to be paid. Thank you.');
    end loop;
$b$ || a;
  if (length(f) - length(replace(f, a, ''))) / length(a) <> 1 then raise exception 'the accounts rule was not found'; end if;
  execute replace(f, a, b);
end $do$;

-- the automatic answers can point to the planner now
update public.wa_replies set reply = E'Make a plan with your dates and budget here. You see each day, a map and what it is likely to cost. If you like it, send it to us and we will arrange it.\n\nhttps://kalimpahar.com/plan?s=whatsapp', words = array['3','plan','trip','tour','itinerary','price','prices','rate','cost','budget','package','kitna','kitne','daam','discount'], to_owner = false, title = 'Plan and cost' where id = 'price';
update public.wa_replies set reply = replace(reply, '3. Trip cost', '3. Plan a trip and see the cost') where id = 'welcome';
