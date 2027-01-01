-- The dashboard and its workers move from tea and coffee to homestays. The names and ids of the workers stay the same, only their jobs change.
-- Nothing of the tea shop is deleted. 'shop_on' brings its pages and its checks back.

insert into public.settings (key, value, is_public) values ('shop_on', 'off', false) on conflict (key) do nothing;
create function public.shop_on() returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select value = 'on' from public.settings where key = 'shop_on'), false) $$;
revoke all on function public.shop_on() from public, anon, authenticated;

-- homestays Naveen can call. An owner who joins with the same number moves to 'joined' without anyone doing it
alter table public.known_homes add column status text not null default 'to_call' check (status in ('to_call','talking','sent','no','joined')),
  add column note text not null default '' check (char_length(note) <= 500), add column tried_at timestamptz;
grant update (status, note, tried_at) on public.known_homes to authenticated;
create policy "admin notes a call" on public.known_homes for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create function public.owner_joined() returns trigger language plpgsql security definer set search_path = '' as $$
begin update public.known_homes set status = 'joined' where phone = new.phone and status <> 'joined'; return null; end $$;
revoke all on function public.owner_joined() from public, anon, authenticated;
create trigger owner_joined after insert on public.stay_owners for each row execute function public.owner_joined();
update public.known_homes k set status = 'joined' where exists (select 1 from public.stay_owners o where o.phone = k.phone) or exists (select 1 from public.stays s where s.owner_phone = k.phone);

-- what a guest says about a stay, next to what people said about the tea
alter table public.reviews add column stay_id text references public.stays(id) on delete set null;
create unique index reviews_one_each_stay on public.reviews (phone, stay_id) where phone is not null and stay_id is not null;
create or replace function public.shown_reviews() returns json language sql stable security definer set search_path = '' as $$
  select coalesce(json_agg(json_build_object('product_id', product_id, 'stay_id', stay_id, 'rating', rating, 'would_buy', would_buy, 'comment', comment, 'name', case when hide_name then '' else split_part(trim(name), ' ', 1) end, 'checked', checked, 'photo_url', photo_url, 'from', case when source = 'instagram' then 'instagram' else '' end, 'month', to_char(created_at at time zone 'Asia/Kolkata', 'FMMonth YYYY')) order by created_at desc), '[]')
  from public.reviews where web_ok and web_yes $$;

-- a journal article can show the photo of a viewpoint or a homestay, and point to one homestay
alter table public.notes drop constraint notes_picture_check, add constraint notes_picture_check check (picture in ('f_tea','f_dalle','hills','hero_tall') or picture ~ '^(view|stay):[a-z0-9]+(-[a-z0-9]+)*$'), alter column picture set default 'hills',
  add column stay_id text references public.stays(id) on delete set null;
create or replace function public.site_data() returns json language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'products', (select coalesce(json_agg(to_jsonb(p) - '{cost_price,supplier,private_notes,low_stock_at,created_at}'::text[] order by p.sort, p.id), '[]') from public.products p where p.status in ('soon','live')),
    'prints', (select coalesce(json_object_agg(p.id, public.product_print(p)), '{}') from public.products p where p.status in ('soon','live')),
    'stays', (select coalesce(json_agg(json_build_object('id', s.id, 'name', s.name, 'area', s.area, 'place', s.place, 'price_pp', s.price_pp, 'meals', s.meals, 'rooms', s.rooms, 'max_guests', s.max_guests, 'short_text', s.short_text, 'description', s.description, 'wifi', s.wifi, 'road', s.road, 'getting_there', s.getting_there, 'good_to_know', s.good_to_know, 'photos', s.photos, 'photo_info', s.photo_info, 'section_text', s.section_text, 'visited_on', s.visited_on, 'sort', s.sort, 'updated_at', s.updated_at) order by s.sort, s.name), '[]') from public.stays s where s.status = 'live' and public.stays_open()),
    'stay_prints', (select coalesce(json_object_agg(s.id, public.stay_print(s)), '{}') from public.stays s where s.status = 'live' and public.stays_open()),
    'reviews', public.shown_reviews(),
    'notes', (select coalesce(json_agg(json_build_object('id', n.id, 'title', n.title, 'summary', n.summary, 'body', n.body, 'picture', n.picture, 'product_id', n.product_id, 'stay_id', n.stay_id, 'published_at', n.published_at, 'updated_at', n.updated_at) order by n.published_at desc, n.id), '[]') from public.notes n where n.status = 'live'),
    'settings', (select json_object_agg(key, value) from public.settings where is_public)) $$;

/* ---------- the workers ---------- */
update public.staff s set role = v.role, job = v.job from (values
  ('catalogue', 'Homestay manager', 'Checks that every homestay has what guests need to know, and helps owners finish their form.'),
  ('stock', 'Rooms and dates', 'Watches how full each homestay is and who arrives next, so that two guests never get the same bed.'),
  ('orders', 'Bookings', 'Makes sure every booking request and trip plan gets an answer, and that guests have their details before they travel.'),
  ('care', 'Guest care', 'Tells you who to check on during a stay, who to ask how it was, and which chats and owners wait for you.'),
  ('accounts', 'Accounts', 'Follows your commission: bills to ask for, money to collect and rates that are not set.'),
  ('website', 'Website and search', 'Checks the homestay pages every morning, and watches visits, Google and what AI says about you.'),
  ('social', 'Instagram', 'Plans, writes and improves your posts and reels about the homestays and the hills.'),
  ('growth', 'Growth', 'Brings more guests and more homestays. Writes travel guides, reads the numbers and gives you one to three small steps a day.')) v(id, role, job) where s.id = v.id;

-- small words that every message needs
create function public.n_of(n int, w text) returns text language sql immutable set search_path = '' as $$ select n || ' ' || w || case when n = 1 then '' else 's' end $$;
create function public.d_mon(x date) returns text language sql immutable set search_path = '' as $$ select to_char(x, 'FMDD Mon') $$;
create function public.hello(p_name text, p_word text default 'Hello') returns text language sql immutable set search_path = '' as $$ select p_word || case when trim(coalesce(p_name, '')) <> '' then ' ' || trim(p_name) else '' end || ', this is Naveen from Kalimpahar. ' $$;
-- the most guests already confirmed on any of these nights
create function public.stay_taken(p_stay text, p_from date, p_nights int, p_not uuid default null) returns int language sql stable security definer set search_path = '' as $$
  select coalesce(max(t), 0)::int from (select sum(b.guests) t from generate_series(0, greatest(p_nights, 1) - 1) i join public.stay_bookings b on b.stay_id = p_stay and b.status = 'confirmed' and b.id is distinct from p_not and p_from + i between b.check_in and b.check_in + b.nights - 1 group by i) x $$;
revoke all on function public.n_of(int, text), public.d_mon(date), public.hello(text, text), public.stay_taken(text, date, int, uuid) from public, anon, authenticated;

-- a task can move from one worker to another, and the worker on it is always the one who found it last
create or replace function public.put_task(p_staff text, p_key text, p_title text, p_detail text, p_section text, p_phone text default '', p_message text default '') returns void language sql security definer set search_path = '' as $$
  insert into public.tasks as t (staff_id, key, title, detail, section, phone, message) values (p_staff, p_key, p_title, p_detail, p_section, coalesce(p_phone,''), coalesce(p_message,''))
  on conflict (key) do update set staff_id = excluded.staff_id, title = excluded.title, detail = excluded.detail, section = excluded.section, phone = excluded.phone, message = excluded.message,
    created_at = case when t.status = 'done' then now() else t.created_at end, closed_at = case when t.status = 'done' then null else t.closed_at end, status = case when t.status = 'done' then 'open' else t.status end $$;

create or replace function public.run_staff(p_only text default null) returns void language plpgsql security definer set search_path = '' as $$
declare k text[]; r record; a int; b int; m text; d date := (now() at time zone 'Asia/Kolkata')::date; shop boolean := public.shop_on(); rooms boolean; page text := rtrim(coalesce((select value from public.settings where key = 'site_url'), ''), '/') || '/partner';
begin
  if not (public.is_admin() or (auth.uid() is null and session_user in ('postgres','supabase_admin'))) then raise exception 'not allowed'; end if;

  -- Maya: what guests need to know, and owners who are stuck
  if exists (select 1 from public.staff where id = 'catalogue' and enabled and (p_only is null or p_only = id)) then k := '{}';
    for r in select o.*, coalesce(nullif(o.sent->>'name', ''), o.name) home from public.stay_owners o where o.state = 'sent' and not o.blocked order by o.sent_at limit 50 loop
      k := k || ('form:' || r.id);
      perform public.put_task('catalogue', 'form:' || r.id, case when r.stay_id is null then 'Check the form of ' || r.home else 'Check the changes to ' || r.home end, r.name || ' sent it on ' || public.d_mon((r.sent_at at time zone 'Asia/Kolkata')::date) || '. Approve it, or ask for a change.', 'owners');
    end loop;
    for r in select * from public.stay_owners o where o.state = 'new' and o.stay_id is null and not o.blocked and o.created_at between now() - interval '30 days' and now() - interval '2 days' order by o.created_at limit 30 loop
      k := k || ('stuck:' || r.id);
      perform public.put_task('catalogue', 'stuck:' || r.id, r.name || ' has not finished the form', 'Joined on ' || public.d_mon((r.created_at at time zone 'Asia/Kolkata')::date) || '. Offer help, or fill it in for them under Owners.', 'owners', r.phone, public.hello(r.name, 'Namaste') || 'Your homestay page is not finished yet. Can I help you with it? You can open it here: ' || page);
    end loop;
    for r in select * from public.stay_owners o where o.state = 'fix' and not o.blocked and coalesce((select max(x.created_at) from public.owner_messages x where x.owner_id = o.id and not x.from_owner), o.created_at) < now() - interval '3 days' order by o.created_at limit 30 loop
      k := k || ('fix:' || r.id);
      perform public.put_task('catalogue', 'fix:' || r.id, r.name || ' has not sent the change yet', 'You asked: “' || left(r.reply, 200) || '”', 'owners', r.phone, public.hello(r.name, 'Namaste') || 'One thing is still missing before we can show your homestay: ' || r.reply || ' You can change it here: ' || page);
    end loop;
    for r in select s.*, exists (select 1 from public.stay_owners o where o.stay_id = s.id and not o.blocked) has_page, array_remove(array[case when cardinality(s.photos) < 5 then 'more photos' end, case when s.rooms is null then 'number of rooms' end, case when s.meals = '{}' then 'which meals are included' end,
        case when coalesce(s.section_text->>'rooms', '') = '' then 'what the rooms are like' end, case when coalesce(s.section_text->>'food', '') = '' then 'what the food is like' end, case when s.wifi = '' then 'Wi-Fi' end, case when s.road = '' then 'the road' end,
        case when s.getting_there = '' then 'how to get there' end, case when s.good_to_know = '' then 'good to know' end, case when s.certificate = '' then 'homestay certificate number' end], null) miss from public.stays s where s.status = 'live' order by s.sort, s.name limit 60 loop
      if cardinality(r.miss) > 0 then k := k || ('home:' || r.id);
        perform public.put_task('catalogue', 'home:' || r.id, r.name || ' needs ' || public.n_of(cardinality(r.miss), 'more detail'), 'Missing: ' || array_to_string(r.miss, ', ') || '.', 'homes', r.owner_phone, public.hello(r.owner_name, 'Namaste') || 'Guests want to know a little more about ' || r.name || '. Please send me: ' || replace(array_to_string(r.miss, ', '), 'good to know', 'hot water and the price for children') || '.' || case when r.has_page then ' You can also add it on your page: ' || page else '' end);
      end if;
    end loop;
    for r in select * from public.stays s where s.status = 'draft' and s.price_pp is not null and s.place <> '' and s.short_text <> '' and s.max_guests is not null and cardinality(s.photos) > 0 and s.owner_phone <> '' and s.terms_ok and s.photos_ok and s.updated_at < now() - interval '12 hours' limit 20 loop
      k := k || ('ready:' || r.id);
      perform public.put_task('catalogue', 'ready:' || r.id, r.name || ' is ready to publish', 'It has everything it needs, but guests cannot see it yet.', 'homes');
    end loop;
    if public.stays_open() and not exists (select 1 from public.stays where status = 'live') then k := k || 'nohome'::text;
      perform public.put_task('catalogue', 'nohome', 'No homestay is on the website', 'Guests have nothing to book. Publish one, or show an inactive one again.', 'homes'); end if;
    if shop then
      a := 0; m := null;
      for r in select p.*, array_remove(array[case when price is null then 'price' end, case when net_weight_g is null then 'weight' end, case when ingredients = '' then 'ingredients' end, case when origin_place = '' then 'where it is from' end, case when best_before = '' then 'best before' end, case when storage = '' then 'storage' end, case when tasting_notes = '' then 'taste' end], null) miss from public.products p where status in ('soon','live') order by sort loop
        if cardinality(r.miss) > 0 then
          if r.status = 'live' then k := k || ('facts:' || r.id); perform public.put_task('catalogue', 'facts:' || r.id, r.name || ' needs ' || public.n_of(cardinality(r.miss), 'fact') || ' from you', 'Missing: ' || array_to_string(r.miss, ', ') || '.', 'products');
          else a := a + 1; if m is null then m := r.name || ': ' || array_to_string(r.miss, ', '); end if; end if; end if;
      end loop;
      -- products that are not on sale yet share one line, so the list stays short
      if a > 0 then k := k || 'facts'::text; perform public.put_task('catalogue', 'facts', a || case when a = 1 then ' product needs' else ' products need' end || ' facts before going on sale', 'Start with ' || m || '.', 'products'); end if;
      if coalesce((select value from public.settings where key = 'fssai_number'),'') = '' then k := k || 'fssai'::text; perform public.put_task('catalogue', 'fssai', 'Add your FSSAI number', 'Nothing can go on sale until it is in Settings.', 'settings'); end if;
      if coalesce((select value from public.settings where key = 'delivery_text'),'') = '' or coalesce((select value from public.settings where key = 'returns_text'),'') = '' then k := k || 'policies'::text; perform public.put_task('catalogue', 'policies', 'Write your delivery and returns rules', 'Buyers, Google and payment companies all look for them.', 'settings'); end if;
    end if;
    perform public.finish_run('catalogue', k, 'Every homestay is complete'); end if;

  -- Bikram: who sleeps where
  rooms := exists (select 1 from public.staff where id = 'stock' and enabled);
  if exists (select 1 from public.staff where id = 'stock' and enabled and (p_only is null or p_only = id)) then k := '{}';
    for r in select distinct on (x.stay_id) x.*, s.name stay, s.max_guests from (select b.stay_id, b.check_in + i night, sum(b.guests)::int total from public.stay_bookings b cross join lateral generate_series(0, b.nights - 1) i where b.status = 'confirmed' and b.check_in + i >= d group by 1, 2) x join public.stays s on s.id = x.stay_id where x.total > s.max_guests order by x.stay_id, x.night loop
      k := k || ('full:' || r.stay_id);
      perform public.put_task('stock', 'full:' || r.stay_id, 'Too many guests at ' || r.stay, r.total || ' guests are confirmed for the night of ' || public.d_mon(r.night) || ', and it takes ' || r.max_guests || '. Move one booking to another homestay.', 'stays');
    end loop;
    for r in select b.*, s.name stay, s.max_guests, public.stay_taken(b.stay_id, b.check_in, b.nights, b.id) taken from public.stay_bookings b join public.stays s on s.id = b.stay_id where b.status = 'asked' and b.check_in >= d and s.max_guests is not null order by b.created_at limit 50 loop
      if r.taken + r.guests > r.max_guests then k := k || ('noroom:' || r.id);
        perform public.put_task('stock', 'noroom:' || r.id, 'No room for ' || r.guest_name || ' at ' || r.stay, 'It takes ' || public.n_of(r.max_guests, 'guest') || case when r.taken > 0 then ', ' || r.taken || ' already booked on those nights,' else '' end || ' and they are ' || r.guests || ', from ' || public.d_mon(r.check_in) || '. Offer another homestay or other dates. Code ' || r.code || '.', 'stays', r.phone, public.hello(r.guest_name) || r.stay || ' does not have enough room from ' || public.d_mon(r.check_in) || '. Shall I look for another homestay close by, or would other dates work for you?'); end if;
    end loop;
    for r in select b.*, s.name stay, s.owner_name, s.owner_phone from public.stay_bookings b join public.stays s on s.id = b.stay_id where b.status = 'confirmed' and b.check_in between d and d + 2 order by b.check_in limit 50 loop
      k := k || ('arrive:' || r.id); m := case r.check_in - d when 0 then 'today' when 1 then 'tomorrow' else 'on ' || public.d_mon(r.check_in) end;
      perform public.put_task('stock', 'arrive:' || r.id, r.guest_name || ' arrives at ' || r.stay || ' ' || m, public.n_of(r.guests, 'guest') || ', ' || public.n_of(r.nights, 'night') || '. Remind the homestay, so that the room and the food are ready. Code ' || r.code || '.', 'stays', r.owner_phone, public.hello(r.owner_name, 'Namaste') || 'A reminder: ' || split_part(r.guest_name, ' ', 1) || ' arrives ' || m || ' with ' || public.n_of(r.guests, 'guest') || ' in all, for ' || public.n_of(r.nights, 'night') || '. Booking code ' || r.code || '. Is everything ready?');
    end loop;
    if shop then for r in select * from public.products where status = 'live' and stock_qty <= low_stock_at loop
      k := k || ('stock:' || r.id || ':' || (r.stock_qty = 0)::text);
      perform public.put_task('stock', 'stock:' || r.id || ':' || (r.stock_qty = 0)::text, case when r.stock_qty = 0 then r.name || ' is sold out' else r.name || ' is running low' end, r.stock_qty || ' left. You asked to be told at ' || r.low_stock_at || '.' || (public.who_to_call(r.id, r.name)->>'detail'), 'products', public.who_to_call(r.id, r.name)->>'phone', public.who_to_call(r.id, r.name)->>'message');
    end loop; end if;
    perform public.finish_run('stock', k, 'No dates clash'); end if;

  -- Tenzing: every request gets an answer, and every guest gets their details
  if exists (select 1 from public.staff where id = 'orders' and enabled and (p_only is null or p_only = id)) then k := '{}';
    for r in select b.*, s.name stay, s.max_guests from public.stay_bookings b join public.stays s on s.id = b.stay_id where b.status = 'asked' order by b.created_at limit 50 loop
      if r.check_in < d then k := k || ('past:' || r.id);
        perform public.put_task('orders', 'past:' || r.id, 'The dates of ' || r.guest_name || ' have passed', 'They asked for ' || r.stay || ' from ' || public.d_mon(r.check_in) || '. Ask if they still want to come, or cancel it. Code ' || r.code || '.', 'stays', r.phone, public.hello(r.guest_name) || 'You asked about ' || r.stay || ' from ' || public.d_mon(r.check_in) || '. Would you still like to come on other dates?');
      elsif rooms and r.max_guests is not null and public.stay_taken(r.stay_id, r.check_in, r.nights, r.id) + r.guests > r.max_guests then null; -- Bikram tells you about this one
      else k := k || ('stay:' || r.id);
        perform public.put_task('orders', 'stay:' || r.id, r.guest_name || ' wants to stay at ' || r.stay, case when r.created_at < now() - interval '1 day' then 'Waiting since ' || public.d_mon((r.created_at at time zone 'Asia/Kolkata')::date) || '. ' else '' end || public.d_mon(r.check_in) || ', ' || public.n_of(r.nights, 'night') || ', ' || public.n_of(r.guests, 'guest') || '. Ask the homestay if there is room, then answer. Code ' || r.code || '.', 'stays');
      end if;
    end loop;
    for r in select * from public.trip_requests where status = 'asked' or (status = 'planning' and status_at < now() - interval '3 days') order by created_at limit 50 loop
      k := k || ('trip:' || r.id);
      perform public.put_task('orders', 'trip:' || r.id, case when r.status = 'asked' then r.guest_name || ' sent a trip plan' else r.guest_name || ' still waits for a trip plan' end, public.d_mon(r.start_on) || ', ' || public.n_of(r.nights, 'night') || ', ' || r.people || case when r.people = 1 then ' person' else ' people' end || '. ' || r.places || '. Ask the homestays and a driver, then answer. Code ' || r.code || '.', 'trips');
    end loop;
    for r in select b.*, s.name stay from public.stay_bookings b join public.stays s on s.id = b.stay_id where b.status = 'confirmed' and b.shared_at is null and b.check_in between d and d + 3 order by b.check_in limit 50 loop
      k := k || ('share:' || r.id);
      perform public.put_task('orders', 'share:' || r.id, 'Send ' || r.guest_name || ' the homestay details', 'They arrive at ' || r.stay || ' ' || case r.check_in - d when 0 then 'today' when 1 then 'tomorrow' else 'on ' || public.d_mon(r.check_in) end || '. Press Share details on the booking. Code ' || r.code || '.', 'stays');
    end loop;
    for r in select * from public.trip_requests where status = 'confirmed' and start_on between d and d + 5 and (driver_id is null or (shared_at is null and start_on <= d + 3)) order by start_on limit 50 loop
      k := k || ('travel:' || r.id);
      perform public.put_task('orders', 'travel:' || r.id, case when r.driver_id is null then 'No driver yet for the trip of ' || r.guest_name else 'Send ' || r.guest_name || ' the trip details' end, 'They start on ' || public.d_mon(r.start_on) || '. ' || r.places || '. Code ' || r.code || '.', 'trips');
    end loop;
    if shop then for r in select * from public.orders where (status = 'new' and created_at < now() - interval '12 hours') or (status = 'confirmed' and status_at < now() - interval '1 day') or (status = 'packed' and status_at < now() - interval '2 days') or (status = 'sent' and status_at < now() - interval '7 days') loop
      k := k || ('order:' || r.id || ':' || r.status);
      perform public.put_task('orders', 'order:' || r.id || ':' || r.status, 'Order ' || r.number || case r.status when 'new' then ' needs confirming' when 'confirmed' then ' needs packing' when 'packed' then ' is packed but not sent' else ' was sent over a week ago' end, r.customer_name || ', ₹' || to_char(r.total, 'FM999999990'), 'orders', r.phone,
        case r.status when 'sent' then 'Hello ' || r.customer_name || ', did your Kalimpahar order ' || r.number || ' reach you?' else '' end);
    end loop; end if;
    perform public.finish_run('orders', k, 'Every request has an answer'); end if;

  -- Anju: guests during and after the stay, and everyone who wrote
  if exists (select 1 from public.staff where id = 'care' and enabled and (p_only is null or p_only = id)) then k := '{}';
    for r in select b.*, s.name stay from public.stay_bookings b join public.stays s on s.id = b.stay_id where b.status = 'confirmed' and b.check_in < d and b.check_in + b.nights > d order by b.check_in limit 50 loop
      k := k || ('arrived:' || r.id);
      perform public.put_task('care', 'arrived:' || r.id, 'Did ' || r.guest_name || ' reach ' || r.stay || '?', 'They were due on ' || public.d_mon(r.check_in) || ' and stay until ' || public.d_mon(r.check_in + r.nights) || '. Code ' || r.code || '.', 'stays', r.phone, public.hello(r.guest_name) || 'Did you reach ' || r.stay || ' well? How is your stay so far?');
    end loop;
    for r in select b.*, s.name stay from public.stay_bookings b join public.stays s on s.id = b.stay_id where b.status in ('stayed','paid') and b.check_in + b.nights between d - 14 and d - 1 and not exists (select 1 from public.reviews v where v.stay_id = b.stay_id and v.phone = b.phone) order by b.check_in limit 50 loop
      k := k || ('how:' || r.id);
      perform public.put_task('care', 'how:' || r.id, 'Ask ' || r.guest_name || ' how ' || r.stay || ' was', 'They left on ' || public.d_mon(r.check_in + r.nights) || '. Save their own words under Guests, Reviews.', 'people', r.phone, public.hello(r.guest_name) || 'I hope you enjoyed ' || r.stay || '. How was it, good or bad? One or two lines help the family and the next guests.');
    end loop;
    for r in select * from public.trip_requests where status in ('travelled','paid') and start_on + nights between d - 14 and d - 1 order by start_on limit 50 loop
      k := k || ('triphow:' || r.id);
      perform public.put_task('care', 'triphow:' || r.id, 'Ask ' || r.guest_name || ' how the trip was', r.places || '. They came back on ' || public.d_mon(r.start_on + r.nights) || '.', 'trips', r.phone, public.hello(r.guest_name) || 'I hope the hills were good to you. How was the trip? Good or bad, I would love to know.');
    end loop;
    for r in select o.id, o.name, count(*)::int n, (array_agg(x.body order by x.id desc))[1] body from public.owner_messages x join public.stay_owners o on o.id = x.owner_id where x.from_owner and x.seen_at is null and not o.blocked group by o.id, o.name having min(x.created_at) < now() - interval '2 hours' limit 30 loop
      k := k || ('owner:' || r.id);
      perform public.put_task('care', 'owner:' || r.id, r.name || ' wrote to you' || case when r.n > 1 then ', ' || r.n || ' messages' else '' end, '“' || left(regexp_replace(r.body, '\s+', ' ', 'g'), 160) || '”', 'messages');
    end loop;
    select count(*) into a from public.wa_chats where needs_you;
    if a > 0 then k := k || 'whatsapp'::text; perform public.put_task('care', 'whatsapp', a || case when a = 1 then ' WhatsApp chat needs' else ' WhatsApp chats need' end || ' you', 'The automatic reply left these for you.', 'whatsapp'); end if;
    if shop then
      for r in select l.* from public.leads l where l.status = 'given' and l.status_at < now() - interval '2 days' and not exists (select 1 from public.reviews v where v.lead_id = l.id) order by l.status_at limit 50 loop
        k := k || ('ask:' || r.id);
        perform public.put_task('care', 'ask:' || r.id, 'Ask ' || r.name || ' about the tea', 'Got a sample on ' || to_char(r.status_at at time zone 'Asia/Kolkata', 'DD Mon') || '. No review yet.', 'samples', r.phone, 'Hello ' || r.name || ', this is Naveen from Kalimpahar. Did you try the Kalimpong tea? I would love to know what you thought, good or bad. You can write it here: https://kalimpahar.com/reviews');
      end loop;
      for r in select * from public.leads where status = 'new' and created_at < now() - interval '1 day' order by created_at limit 50 loop
        k := k || ('give:' || r.id);
        perform public.put_task('care', 'give:' || r.id, r.name || ' is waiting for a sample', 'Signed up on ' || to_char(r.created_at at time zone 'Asia/Kolkata', 'DD Mon') || case when r.area is not null then ', ' || r.area else '' end || '. Code ' || r.code || '.', 'samples', r.phone, 'Hello ' || r.name || ', this is Naveen from Kalimpahar. Your free tea sample is ready. When can I give it to you?');
      end loop;
      select count(*) into a from public.prebookings where status = 'new';
      if a > 0 then k := k || 'prebook'::text; perform public.put_task('care', 'prebook', a || case when a = 1 then ' new pre-booking' else ' new pre-bookings' end || ' to answer', 'Thank each person on WhatsApp, then change them from New to Messaged.', 'prebook'); end if;
      for r in select p.id, p.name, count(*) n from public.products p join public.interests i on p.id = any(i.items) where p.status = 'live' and p.stock_qty > 0 group by p.id, p.name loop
        k := k || ('open:' || r.id);
        perform public.put_task('care', 'open:' || r.id, 'Tell ' || r.n || case when r.n = 1 then ' person ' else ' people ' end || r.name || ' is open', 'They asked to be told. Their numbers are in the waiting list.', 'waiting');
      end loop;
    end if;
    perform public.finish_run('care', k, 'No one is waiting for you'); end if;

  -- Dorji: the commission, from the bill to the payment
  if exists (select 1 from public.staff where id = 'accounts' and enabled and (p_only is null or p_only = id)) then k := '{}';
    for r in select b.*, s.name stay, s.owner_name, s.owner_phone from public.stay_bookings b join public.stays s on s.id = b.stay_id where b.status = 'confirmed' and b.check_in + b.nights <= d order by b.check_in limit 50 loop
      k := k || ('bill:' || r.id);
      perform public.put_task('accounts', 'bill:' || r.id, 'Ask ' || r.stay || ' for the bill of ' || r.guest_name, 'The stay ended on ' || public.d_mon(r.check_in + r.nights) || '. Enter the bill and change it to Stayed, and your commission is worked out. Code ' || r.code || '.', 'stays', r.owner_phone, public.hello(r.owner_name, 'Namaste') || 'Thank you for hosting ' || split_part(r.guest_name, ' ', 1) || ' (booking ' || r.code || '). What was the total bill, with food?');
    end loop;
    for r in select t.*, v.name driver, v.phone driver_phone from public.trip_requests t left join public.drivers v on v.id = t.driver_id where t.status = 'confirmed' and t.start_on + t.nights < d order by t.start_on limit 50 loop
      k := k || ('ridebill:' || r.id);
      perform public.put_task('accounts', 'ridebill:' || r.id, case when r.driver is null then 'Close the trip of ' || r.guest_name else 'Ask ' || r.driver || ' for the bill of trip ' || r.code end, 'The trip of ' || r.guest_name || ' ended on ' || public.d_mon(r.start_on + r.nights) || '. Change it to Travelled' || case when r.driver is null then '.' else ' and enter the driver’s bill.' end, 'trips', r.driver_phone, case when r.driver is not null then public.hello(r.driver, 'Namaste') || 'Thank you for trip ' || r.code || '. What was the total bill?' end);
    end loop;
    for r in select b.*, s.name stay, s.owner_name, s.owner_phone from public.stay_bookings b join public.stays s on s.id = b.stay_id where b.status = 'stayed' and b.commission > 0 and b.status_at < now() - interval '3 days' order by b.status_at limit 50 loop
      k := k || ('commission:' || r.id);
      perform public.put_task('accounts', 'commission:' || r.id, r.stay || ' owes you ₹' || to_char(r.commission, 'FM999999990'), 'Commission for ' || r.guest_name || ', booking ' || r.code || '.', 'stays', r.owner_phone, public.hello(r.owner_name, 'Namaste') || 'A small reminder that the commission of ₹' || to_char(r.commission, 'FM999999990') || ' for booking ' || r.code || ' (' || split_part(r.guest_name, ' ', 1) || ') is still to be paid. Thank you.');
    end loop;
    for r in select t.*, v.name driver, v.phone driver_phone from public.trip_requests t join public.drivers v on v.id = t.driver_id where t.status = 'travelled' and t.commission > 0 and t.status_at < now() - interval '3 days' order by t.status_at limit 50 loop
      k := k || ('ridepay:' || r.id);
      perform public.put_task('accounts', 'ridepay:' || r.id, r.driver || ' owes you ₹' || to_char(r.commission, 'FM999999990'), 'Commission for trip ' || r.code || '.', 'trips', r.driver_phone, public.hello(r.driver, 'Namaste') || 'A small reminder that the commission of ₹' || to_char(r.commission, 'FM999999990') || ' for trip ' || r.code || ' is still to be paid. Thank you.');
    end loop;
    for r in select * from public.stays where status = 'live' and commission_pct = 0 order by sort limit 30 loop
      k := k || ('rate:' || r.id);
      perform public.put_task('accounts', 'rate:' || r.id, r.name || ' has no commission set', 'You earn nothing from its bookings. Open it and write the rate you agreed.', 'homes');
    end loop;
    if shop then
      for r in select * from public.orders where status = 'delivered' and not paid loop
        k := k || ('unpaid:' || r.id);
        perform public.put_task('accounts', 'unpaid:' || r.id, 'Order ' || r.number || ' is delivered but not paid', r.customer_name || ' owes ₹' || to_char(r.total, 'FM999999990') || '.', 'orders', r.phone, 'Hello ' || r.customer_name || ', a small reminder that ₹' || to_char(r.total, 'FM999999990') || ' for Kalimpahar order ' || r.number || ' is still to be paid. Thank you.');
      end loop;
      for r in select * from public.products where status in ('soon','live') and price is not null and (cost_price is null or cost_price > price * 0.65) loop
        k := k || ('margin:' || r.id || ':' || (r.cost_price is null)::text);
        perform public.put_task('accounts', 'margin:' || r.id || ':' || (r.cost_price is null)::text, case when r.cost_price is null then 'Add what ' || r.name || ' costs you' else r.name || ' leaves a thin profit' end, case when r.cost_price is null then 'Without it, your profit cannot be worked out.' else 'It costs ₹' || to_char(r.cost_price,'FM999990') || ' and sells for ₹' || to_char(r.price,'FM999990') || ', before delivery and GST.' end, 'products');
      end loop;
    end if;
    perform public.finish_run('accounts', k, 'No commission is waiting'); end if;

  -- Prerna: the website, Google and AI
  if exists (select 1 from public.staff where id = 'website' and enabled and (p_only is null or p_only = id)) then k := '{}';
    select coalesce(sum(visits) filter (where day > d - 7),0), coalesce(sum(visits) filter (where day <= d - 7),0) into a, b from public.page_stats where day > d - 14;
    if b >= 20 and a < b * 0.7 then k := k || ('drop:' || to_char(d,'IYYY-IW')); perform public.put_task('website', 'drop:' || to_char(d,'IYYY-IW'), 'Visits fell this week', a || ' visits, down from ' || b || ' the week before.', 'growth'); end if;
    select string_agg(x->>'name', ', '), count(*) into m, a from (select jsonb_array_elements(results) x from (select results from public.site_checks order by checked_at desc limit 1) z) y where not (x->>'ok')::boolean;
    if a > 0 then k := k || 'checks'::text; perform public.put_task('website', 'checks', a || case when a = 1 then ' website check' else ' website checks' end || ' did not pass', 'Not passing: ' || m || '.', 'growth'); end if;
    if coalesce((select value from public.settings where key = 'google_since' and value ~ '^\d{4}-\d\d-\d\d$')::date, d - 8) <= d - 7 and not exists (select 1 from public.ai_checks where checked_on > d - 31) then k := k || ('ai:' || to_char(d,'YYYY-MM')); perform public.put_task('website', 'ai:' || to_char(d,'YYYY-MM'), 'See what AI says about your homestays', 'Ask ChatGPT, Claude, Gemini, Perplexity and Google the 7 questions, and note if they name you. Once a month.', 'growth'); end if;
    if coalesce((select value from public.settings where key = 'google_since' and value ~ '^\d{4}-\d\d-\d\d$')::date, d - 8) <= d - 7 and not exists (select 1 from public.search_stats where week > d - 14) then k := k || ('search:' || to_char(d,'IYYY-IW')); perform public.put_task('website', 'search:' || to_char(d,'IYYY-IW'), 'Add your Google Search numbers', 'Copy clicks and impressions from Search Console. It takes a minute.', 'growth'); end if;
    perform public.finish_run('website', k, 'The website is healthy'); end if;

  delete from public.staff_log where ran_at < now() - interval '60 days';
end $$;

/* ---------- the morning check of the website ---------- */
alter table public.site_requests drop constraint if exists site_requests_kind_check;
create or replace function public.start_site_check() returns void language plpgsql security definer set search_path = '' as $$
declare u text := rtrim((select value from public.settings where key = 'site_url'), '/'); r record;
begin
  if not (public.is_admin() or (auth.uid() is null and session_user in ('postgres','supabase_admin'))) then raise exception 'not allowed'; end if;
  if u !~ '^https://[a-z0-9.-]+$' then raise exception 'Set your website address in Settings first.'; end if;
  if exists (select 1 from public.site_requests where sent_at > now() - interval '30 seconds') then return; end if;
  delete from public.site_requests where id is not null;
  insert into public.site_requests (id, kind) select net.http_get(url := u || '/', timeout_milliseconds := 8000), 'home';
  insert into public.site_requests (id, kind) select net.http_get(url := u || '/robots.txt', timeout_milliseconds := 8000), 'robots';
  insert into public.site_requests (id, kind) select net.http_get(url := u || '/sitemap.xml', timeout_milliseconds := 8000), 'sitemap';
  insert into public.site_requests (id, kind) select net.http_get(url := u || '/build.json', timeout_milliseconds := 8000), 'build';
  insert into public.site_requests (id, kind) select net.http_get(url := u || '/dashboard', timeout_milliseconds := 8000), 'dashboard';
  for r in select x from unnest(array['/plan','/viewpoints','/partner'] || case when public.stays_open() and exists (select 1 from public.stays where status = 'live') then array['/stays'] else '{}' end) x loop
    insert into public.site_requests (id, kind, ref) select net.http_get(url := u || r.x, timeout_milliseconds := 8000), 'page', r.x;
  end loop;
  for r in select x from unnest(array['OAI-SearchBot','Claude-SearchBot','PerplexityBot','Googlebot','bingbot']) x loop
    insert into public.site_requests (id, kind, ref) select net.http_get(url := u || '/', headers := jsonb_build_object('User-Agent', 'Mozilla/5.0 (compatible; ' || r.x || '/1.0)'), timeout_milliseconds := 8000), 'bot', r.x;
  end loop;
  -- each homestay guests should see, and a few that they should not
  for r in (select id, 'stay' kind from public.stays where status = 'live' and public.stays_open() order by sort limit 80) union all (select id, 'gone' from public.stays where status = 'paused' order by updated_at desc limit 15) loop
    insert into public.site_requests (id, kind, ref) select net.http_get(url := u || '/stay/' || r.id, timeout_milliseconds := 8000), r.kind, r.id;
  end loop;
  if public.shop_on() then for r in select id from public.products where status in ('soon','live') order by sort limit 60 loop
    insert into public.site_requests (id, kind, ref) select net.http_get(url := u || '/products/' || r.id, timeout_milliseconds := 8000), 'product', r.id;
  end loop; end if;
end $$;

create or replace function public.finish_site_check() returns json language plpgsql security definer set search_path = '' as $$
declare o jsonb := '[]'; m text; b jsonb; t text; n int; waiting int; done record; shop boolean := public.shop_on();
begin
  if not (public.is_admin() or (auth.uid() is null and session_user in ('postgres','supabase_admin'))) then raise exception 'not allowed'; end if;
  if not exists (select 1 from public.site_requests) then return json_build_object('status','none'); end if;
  select count(*) into waiting from public.site_requests q left join net._http_response x on x.id = q.id where x.id is null;
  if waiting > 0 and (select min(sent_at) from public.site_requests) > now() - interval '60 seconds' then return json_build_object('status','waiting','left',waiting); end if;

  create temp table pg_temp.r on commit drop as select q.kind, q.ref, coalesce(x.status_code,0) code, coalesce(x.content,'') body, coalesce(x.headers,'{}'::jsonb) h from public.site_requests q left join net._http_response x on x.id = q.id;

  o := o || jsonb_build_object('name','The home page opens','ok',(select code = 200 from pg_temp.r where kind='home'),'detail','');
  select string_agg(ref, ', ') into m from pg_temp.r where kind='page' and code <> 200;
  o := o || jsonb_build_object('name','Stays, trip planner, viewpoints and owner page open','ok',m is null,'detail',coalesce('Not opening: ' || m,''));
  select string_agg(s.name, ', ') into m from pg_temp.r r join public.stays s on s.id = r.ref where r.kind='stay' and r.code <> 200;
  o := o || jsonb_build_object('name','Every homestay page opens','ok',m is null,'detail',coalesce('Not opening: ' || m || '. Press Publish now in Settings.',''));
  select string_agg(s.name, ', ') into m from pg_temp.r r join public.stays s on s.id = r.ref where r.kind='stay' and r.code = 200 and not (r.body like '%<h1>' || replace(replace(s.name,'&','&amp;'),'<','&lt;') || '</h1>%' and replace(r.body, ',', '') like '%₹' || (s.price_pp::float8)::text || '</b>%');
  o := o || jsonb_build_object('name','Names and prices can be read without JavaScript','ok',m is null,'detail',coalesce('Check: ' || m,''));
  select string_agg(s.name, ', ') into m from pg_temp.r r join public.stays s on s.id = r.ref where r.kind='gone' and (r.code = 200 or exists (select 1 from pg_temp.r z where z.kind in ('home','page') and z.body like '%"/stay/' || s.id || '"%'));
  o := o || jsonb_build_object('name','Inactive homestays are not on the website','ok',m is null,'detail',coalesce('Still showing: ' || m || '. Press Publish now in Settings.',''));
  begin select body::jsonb into b from pg_temp.r where kind='build' and code=200; exception when others then b := null; end;
  select string_agg(s.name, ', ') into m from public.stays s where s.status = 'live' and public.stays_open() and (b->'stays'->>s.id) is distinct from public.stay_print(s);
  if m is null and shop then select string_agg(p.name, ', ') into m from public.products p where p.status in ('soon','live') and (b->'products'->>p.id) is distinct from public.product_print(p); end if;
  if m is null and b is not null and (b->'settings') is distinct from (select jsonb_object_agg(key, value) from public.settings where is_public) then m := 'your settings'; end if;
  o := o || jsonb_build_object('name','The website shows your latest details','ok',b is not null and m is null,'detail',case when b is null then 'The website could not be read.' when m is not null then 'Changed since the last publish: ' || m || '.' else '' end);
  select body into t from pg_temp.r where kind='sitemap' and code=200;
  select count(*) into n from public.stays s where s.status = 'live' and public.stays_open() and coalesce(t,'') not like '%/stay/' || s.id || '<%';
  o := o || jsonb_build_object('name','The sitemap lists every homestay','ok',t is not null and n = 0,'detail',case when t is null then 'No sitemap found.' when n > 0 then n || ' missing.' else '' end);
  select body into t from pg_temp.r where kind='robots' and code=200;
  o := o || jsonb_build_object('name','Search engines and AI are allowed in','ok',t is not null and t !~* '(^|\n)disallow:\s*/\s*(\n|$)' and t ~* 'sitemap:','detail','');
  select string_agg(ref, ', ') into m from pg_temp.r where kind='bot' and code <> 200;
  o := o || jsonb_build_object('name','No search or AI bot is blocked','ok',m is null,'detail',coalesce('Blocked: ' || m,''));
  select count(*) into n from pg_temp.r where (kind in ('home','stay','product') or kind = 'page' and ref <> '/partner') and code=200 and not (body ~ '<title>[^<]{10,}' and body ~ '<meta name="description" content="[^"]{30,}' and body ~ '<link rel="canonical" href="https://');
  o := o || jsonb_build_object('name','Pages have a title, a description and one address','ok',n = 0 and exists (select 1 from pg_temp.r where kind='home' and code=200),'detail',case when n > 0 then n || ' pages need fixing.' else '' end);
  select string_agg(s.name, ', ') into m from pg_temp.r r join public.stays s on s.id = r.ref where r.kind='stay' and r.code=200 and not (r.body like '%"LodgingBusiness"%' and r.body like '%"BreadcrumbList"%');
  o := o || jsonb_build_object('name','Homestay facts are marked up for Google','ok',m is null,'detail',coalesce('Check: ' || m,''));
  o := o || jsonb_build_object('name','This dashboard is hidden from search','ok',(select coalesce(h->>'x-robots-tag', h->>'X-Robots-Tag','') ilike '%noindex%' or body like '%name="robots" content="noindex"%' from pg_temp.r where kind='dashboard'),'detail','');
  if shop then
    select string_agg(p.name, ', ') into m from pg_temp.r r join public.products p on p.id = r.ref where r.kind='product' and not (r.code = 200 and r.body like '%<h1>' || replace(replace(p.name,'&','&amp;'),'<','&lt;') || '</h1>%' and (p.status <> 'live' or r.body like '%"price": "' || p.price || '"%' and r.body like '%"@type": "Product"%'));
    o := o || jsonb_build_object('name','Product pages open, with their names and prices','ok',m is null,'detail',coalesce('Check: ' || m,''));
  end if;

  select count(*) filter (where (x->>'ok')::boolean) a, count(*) c into done from jsonb_array_elements(o) x;
  insert into public.site_checks (passed, total, results) values (done.a, done.c, o);
  delete from public.site_checks where checked_at < now() - interval '180 days';
  delete from public.site_requests where id is not null; drop table pg_temp.r;
  return json_build_object('status','done','passed',done.a,'total',done.c);
end $$;

/* ---------- someone in the team sees tea pre-bookings and samples only while the shop is on ---------- */
do $$ declare f text := pg_get_functiondef('public.helper_home(uuid)'::regprocedure); g text := f;
begin
  f := replace(f, 'from public.prebookings b where b.status = ''new'' order by', 'from public.prebookings b where b.status = ''new'' and public.shop_on() order by');
  f := replace(f, 'from public.leads l where l.status = ''new'' order by', 'from public.leads l where l.status = ''new'' and public.shop_on() order by');
  if length(f) <> length(g) + 2 * length(' and public.shop_on()') then raise exception 'helper_home has changed'; end if;
  execute f;
end $$;

-- the tea steps are over, and everyone starts on homestays now
update public.tasks set status = 'done', closed_at = now() where staff_id = 'growth' and status <> 'done';
select public.run_staff();
