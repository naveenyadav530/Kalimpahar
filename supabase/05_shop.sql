-- Kalimpahar: products, stock, orders, money, growth and staff.
alter table public.leads add column if not exists status_at timestamptz not null default now();
create or replace function public.touch_lead() returns trigger language plpgsql set search_path = '' as
$$ begin if new.status is distinct from old.status then new.status_at := now(); end if; return new; end $$;
create trigger leads_status_at before update on public.leads for each row execute function public.touch_lead();

create table public.settings (key text primary key check (key ~ '^[a-z_]{2,40}$'), value text not null default '' check (char_length(value) <= 4000), is_public boolean not null default false);

create table public.products (
  id text primary key check (id ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(id) between 3 and 60),
  sku text not null unique check (sku ~ '^[A-Z0-9-]{3,24}$'),
  name text not null check (char_length(name) between 2 and 80),
  category text not null check (category in ('tea','coffee','dalle','pantry','other')),
  status text not null default 'draft' check (status in ('draft','soon','live','archived')),
  price numeric(10,2) check (price > 0),
  mrp numeric(10,2) check (mrp > 0),
  net_weight_g integer check (net_weight_g between 1 and 50000),
  stock_qty integer not null default 0,
  low_stock_at integer not null default 5 check (low_stock_at >= 0),
  short_text text not null default '' check (char_length(short_text) <= 160),
  description text not null default '' check (char_length(description) <= 3000),
  how_to_use text not null default '' check (char_length(how_to_use) <= 1000),
  form text not null default '', origin_place text not null default '', ingredients text not null default '',
  tasting_notes text not null default '', harvest text not null default '', storage text not null default '', best_before text not null default '',
  brew_temp_c integer check (brew_temp_c between 1 and 100), brew_time_min text not null default '', cups_per_pack integer check (cups_per_pack between 1 and 1000),
  caffeine_note text not null default '', batch_note text not null default '' check (char_length(batch_note) <= 2000), packed_by text not null default '',
  gtin text not null default '' check (gtin = '' or gtin ~ '^[0-9]{8,14}$'),
  image_url text not null default '' check (image_url = '' or image_url ~ '^(/img/|https://)'),
  tint text not null default '#dfe8e2' check (tint ~ '^#[0-9a-f]{6}$'),
  free_sample boolean not null default false,
  sort integer not null default 100,
  cost_price numeric(10,2) check (cost_price >= 0),
  supplier text not null default '', private_notes text not null default '',
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  constraint ready_to_sell check (status <> 'live' or (price is not null and net_weight_g is not null and ingredients <> '' and origin_place <> '' and short_text <> '')),
  constraint price_within_mrp check (mrp is null or price is null or price <= mrp)
);
create function public.products_guard() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'live' and coalesce((select value from public.settings where key = 'fssai_number'), '') !~ '^[0-9]{14}$' then
    raise exception 'Add your 14-digit FSSAI number in Settings before you put food on sale.';
  end if;
  if tg_op = 'UPDATE' and (to_jsonb(new) - '{stock_qty,updated_at,cost_price,supplier,private_notes,low_stock_at}'::text[]) is distinct from (to_jsonb(old) - '{stock_qty,updated_at,cost_price,supplier,private_notes,low_stock_at}'::text[]) then new.updated_at := now(); end if;
  return new;
end $$;
create trigger products_guard before insert or update on public.products for each row execute function public.products_guard();

-- changes whenever something a visitor can see changes, so the dashboard knows when the website files are out of date
create function public.product_print(p public.products) returns text language sql stable set search_path = '' as $$
  select md5(concat_ws('|', p.id, p.sku, p.name, p.category, p.status, p.price, p.mrp, p.net_weight_g, (p.stock_qty > 0)::text, p.short_text, p.description, p.how_to_use, p.form, p.origin_place, p.ingredients, p.tasting_notes, p.harvest, p.storage, p.best_before, p.brew_temp_c, p.brew_time_min, p.cups_per_pack, p.caffeine_note, p.batch_note, p.packed_by, p.gtin, p.image_url, p.tint, p.free_sample::text, p.sort)) $$;

create table public.orders (
  id uuid primary key default gen_random_uuid(),
  number integer generated always as identity (start with 1001),
  created_at timestamptz not null default now(), status_at timestamptz not null default now(),
  customer_name text not null check (char_length(customer_name) between 1 and 80),
  phone text not null default '' check (phone = '' or phone ~ '^[6-9][0-9]{9}$'),
  address text not null default '' check (char_length(address) <= 400), pincode text not null default '' check (pincode = '' or pincode ~ '^[1-9][0-9]{5}$'),
  channel text not null default 'whatsapp' check (channel in ('whatsapp','website','instagram','shop','in person')),
  status text not null default 'new' check (status in ('new','confirmed','packed','sent','delivered','cancelled')),
  paid boolean not null default false, pay_method text not null default '', tracking text not null default '',
  delivery_fee numeric(10,2) not null default 0 check (delivery_fee >= 0), discount numeric(10,2) not null default 0 check (discount >= 0),
  total numeric(10,2) not null default 0 check (total >= 0), notes text not null default '' check (char_length(notes) <= 1000)
);
create table public.order_items (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id) on delete cascade,
  product_id text not null references public.products(id), name text not null, qty integer not null check (qty between 1 and 1000),
  unit_price numeric(10,2) not null check (unit_price >= 0), unit_cost numeric(10,2)
);
create table public.stock_moves (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  product_id text not null references public.products(id) on delete cascade, qty integer not null check (qty <> 0),
  reason text not null check (reason in ('received','sold','sample','damaged','count','returned')), note text not null default '' check (char_length(note) <= 200),
  order_id uuid references public.orders(id) on delete set null
);
create table public.expenses (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(), spent_on date not null default current_date,
  category text not null check (category in ('stock','packing','delivery','licences','ads','travel','website','other')), amount numeric(10,2) not null check (amount > 0), note text not null default '' check (char_length(note) <= 200)
);
create table public.reviews (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  lead_id uuid references public.leads(id) on delete cascade, name text not null check (char_length(name) between 1 and 60), product_id text references public.products(id) on delete set null,
  rating integer not null check (rating between 1 and 5), would_buy boolean, comment text not null default '' check (char_length(comment) <= 2000)
);
create table public.page_stats (day date not null, path text not null, source text not null, views integer not null default 0, visits integer not null default 0, primary key (day, path, source));
create table public.site_checks (id uuid primary key default gen_random_uuid(), checked_at timestamptz not null default now(), passed integer not null, total integer not null, results jsonb not null default '[]');
create table public.ai_checks (
  id uuid primary key default gen_random_uuid(), checked_on date not null default current_date, assistant text not null check (assistant in ('ChatGPT','Claude','Gemini','Perplexity','Google AI')),
  question text not null check (char_length(question) <= 200), mentioned boolean not null default false, linked boolean not null default false,
  competitors text not null default '' check (char_length(competitors) <= 500), wrong_fact text not null default '' check (char_length(wrong_fact) <= 500), unique (checked_on, assistant, question)
);
create table public.search_stats (week date primary key, clicks integer not null default 0 check (clicks >= 0), impressions integer not null default 0 check (impressions >= 0), position numeric(5,1) check (position >= 1), indexed integer check (indexed >= 0));

create table public.staff (id text primary key, name text not null check (char_length(name) between 1 and 30), role text not null, job text not null, enabled boolean not null default true, last_run_at timestamptz, last_result text not null default 'Has not started yet', sort integer not null default 0);
create table public.staff_log (id bigint generated always as identity primary key, staff_id text not null references public.staff(id) on delete cascade, ran_at timestamptz not null default now(), result text not null);
create table public.tasks (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(), staff_id text not null references public.staff(id) on delete cascade,
  key text not null unique, title text not null, detail text not null default '', section text not null default '', phone text not null default '', message text not null default '',
  status text not null default 'open' check (status in ('open','done','dismissed')), closed_at timestamptz
);
create index orders_created_idx on public.orders (created_at desc); create index order_items_order_idx on public.order_items (order_id); create index order_items_product_idx on public.order_items (product_id);
create index stock_moves_product_idx on public.stock_moves (product_id, created_at desc); create index stock_moves_order_idx on public.stock_moves (order_id); create index reviews_lead_idx on public.reviews (lead_id); create index reviews_product_idx on public.reviews (product_id);
create index staff_log_idx on public.staff_log (staff_id, ran_at desc); create index tasks_open_idx on public.tasks (staff_id, status);

-- stock only ever changes through a recorded move
create function public.apply_move() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  update public.products set stock_qty = stock_qty + new.qty where id = new.product_id;
  if (select stock_qty from public.products where id = new.product_id) < 0 then raise exception 'Not enough stock of %', (select name from public.products where id = new.product_id); end if;
  return new;
end $$;
create trigger stock_moves_apply after insert on public.stock_moves for each row execute function public.apply_move();

create function public.order_status() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status is distinct from old.status then
    if old.status = 'cancelled' then raise exception 'A cancelled order cannot be reopened. Add a new order instead.'; end if;
    new.status_at := now();
    if new.status = 'cancelled' then
      insert into public.stock_moves (product_id, qty, reason, order_id, note) select product_id, qty, 'returned', new.id, 'Order ' || new.number || ' cancelled' from public.order_items where order_id = new.id;
    end if;
  end if;
  return new;
end $$;
create trigger orders_status before update on public.orders for each row execute function public.order_status();

create function public.create_order(p jsonb) returns json language plpgsql security definer set search_path = '' as $$
declare o public.orders; i jsonb; pr public.products; n int; pc numeric; s numeric := 0;
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  if jsonb_typeof(p->'items') is distinct from 'array' or jsonb_array_length(p->'items') = 0 then raise exception 'Add at least one product.'; end if;
  insert into public.orders (customer_name, phone, address, pincode, channel, paid, pay_method, delivery_fee, discount, notes)
  values (trim(p->>'customer_name'), coalesce(p->>'phone',''), coalesce(p->>'address',''), coalesce(p->>'pincode',''), coalesce(p->>'channel','whatsapp'), coalesce((p->>'paid')::boolean,false), coalesce(p->>'pay_method',''), coalesce((p->>'delivery_fee')::numeric,0), coalesce((p->>'discount')::numeric,0), coalesce(p->>'notes','')) returning * into o;
  for i in select * from jsonb_array_elements(p->'items') loop
    select * into pr from public.products where id = i->>'product_id' for update;
    if pr.id is null then raise exception 'Unknown product'; end if;
    n := (i->>'qty')::int; pc := coalesce((i->>'unit_price')::numeric, pr.price);
    if pc is null then raise exception 'Set a price for %', pr.name; end if;
    insert into public.order_items (order_id, product_id, name, qty, unit_price, unit_cost) values (o.id, pr.id, pr.name, n, pc, pr.cost_price);
    insert into public.stock_moves (product_id, qty, reason, order_id, note) values (pr.id, -n, 'sold', o.id, 'Order ' || o.number);
    s := s + pc * n;
  end loop;
  if s + o.delivery_fee - o.discount < 0 then raise exception 'The discount is larger than the order.'; end if;
  update public.orders set total = s + o.delivery_fee - o.discount where id = o.id;
  return json_build_object('id', o.id, 'number', o.number, 'total', s + o.delivery_fee - o.discount);
end $$;

-- anonymous visit counter: no cookies, no IP addresses, only totals per day
create function public.track_view(p_path text, p_source text, p_new boolean) returns void language plpgsql security definer set search_path = '' as $$
declare d date := (now() at time zone 'Asia/Kolkata')::date; s text := lower(coalesce(p_source,'direct'));
begin
  if p_path is null or p_path !~ '^/[a-z0-9/-]{0,80}$' then return; end if;
  if s !~ '^[a-z0-9 .-]{2,30}$' then s := 'other'; end if;
  if (select count(*) from public.page_stats where day = d) >= 600 and not exists (select 1 from public.page_stats where day = d and path = p_path and source = s) then return; end if;
  insert into public.page_stats as t (day, path, source, views, visits) values (d, p_path, s, 1, case when p_new then 1 else 0 end)
  on conflict (day, path, source) do update set views = least(t.views + 1, 100000), visits = least(t.visits + excluded.visits, 100000);
end $$;

/* ---------- staff: fixed rules, no AI cost ---------- */
create function public.put_task(p_staff text, p_key text, p_title text, p_detail text, p_section text, p_phone text default '', p_message text default '') returns void language sql security definer set search_path = '' as $$
  insert into public.tasks as t (staff_id, key, title, detail, section, phone, message) values (p_staff, p_key, p_title, p_detail, p_section, coalesce(p_phone,''), coalesce(p_message,''))
  on conflict (key) do update set title = excluded.title, detail = excluded.detail, section = excluded.section, phone = excluded.phone, message = excluded.message,
    created_at = case when t.status = 'done' then now() else t.created_at end, closed_at = case when t.status = 'done' then null else t.closed_at end, status = case when t.status = 'done' then 'open' else t.status end $$;
create function public.finish_run(p_staff text, p_keys text[], p_none text) returns void language plpgsql security definer set search_path = '' as $$
declare n int; r text;
begin
  update public.tasks set status = 'done', closed_at = now() where staff_id = p_staff and status in ('open','dismissed') and not (key = any(p_keys));
  delete from public.tasks where staff_id = p_staff and status = 'done' and not (key = any(p_keys)) and closed_at < now() - interval '30 days';
  select count(*) into n from public.tasks where staff_id = p_staff and status = 'open';
  r := case when n = 0 then p_none when n = 1 then 'Left 1 thing for you' else 'Left ' || n || ' things for you' end;
  update public.staff set last_run_at = now(), last_result = r where id = p_staff;
  insert into public.staff_log (staff_id, result) values (p_staff, r);
end $$;
create function public.run_staff(p_only text default null) returns void language plpgsql security definer set search_path = '' as $$
declare k text[]; r record; a int; b int; m text; d date := (now() at time zone 'Asia/Kolkata')::date;
begin
  if not (public.is_admin() or (auth.uid() is null and session_user in ('postgres','supabase_admin'))) then raise exception 'not allowed'; end if;

  if exists (select 1 from public.staff where id = 'stock' and enabled and (p_only is null or p_only = id)) then k := '{}';
    for r in select * from public.products where status = 'live' and stock_qty <= low_stock_at loop
      k := k || ('stock:' || r.id || ':' || (r.stock_qty = 0)::text);
      perform public.put_task('stock', 'stock:' || r.id || ':' || (r.stock_qty = 0)::text, case when r.stock_qty = 0 then r.name || ' is sold out' else r.name || ' is running low' end, r.stock_qty || ' left. You asked to be told at ' || r.low_stock_at || '.' || case when r.supplier <> '' then ' Supplier: ' || r.supplier || '.' else '' end, 'products');
    end loop; perform public.finish_run('stock', k, 'All stock is fine'); end if;

  if exists (select 1 from public.staff where id = 'orders' and enabled and (p_only is null or p_only = id)) then k := '{}';
    for r in select * from public.orders where (status = 'new' and created_at < now() - interval '12 hours') or (status = 'confirmed' and status_at < now() - interval '1 day') or (status = 'packed' and status_at < now() - interval '2 days') or (status = 'sent' and status_at < now() - interval '7 days') loop
      k := k || ('order:' || r.id || ':' || r.status);
      perform public.put_task('orders', 'order:' || r.id || ':' || r.status, 'Order ' || r.number || case r.status when 'new' then ' needs confirming' when 'confirmed' then ' needs packing' when 'packed' then ' is packed but not sent' else ' was sent over a week ago' end, r.customer_name || ', ₹' || to_char(r.total, 'FM999999990'), 'orders', r.phone,
        case r.status when 'sent' then 'Hello ' || r.customer_name || ', did your Kalimpahar order ' || r.number || ' reach you?' else '' end);
    end loop; perform public.finish_run('orders', k, 'No orders are waiting'); end if;

  if exists (select 1 from public.staff where id = 'care' and enabled and (p_only is null or p_only = id)) then k := '{}';
    for r in select l.* from public.leads l where l.status = 'given' and l.status_at < now() - interval '2 days' and not exists (select 1 from public.reviews v where v.lead_id = l.id) order by l.status_at limit 50 loop
      k := k || ('ask:' || r.id);
      perform public.put_task('care', 'ask:' || r.id, 'Ask ' || r.name || ' about the tea', 'Got a sample on ' || to_char(r.status_at at time zone 'Asia/Kolkata', 'DD Mon') || '. No review yet.', 'people', r.phone, 'Hello ' || r.name || ', this is Naveen from Kalimpahar. Did you try the Kalimpong tea? I would love to know what you thought, good or bad.');
    end loop;
    for r in select * from public.leads where status = 'new' and created_at < now() - interval '1 day' order by created_at limit 50 loop
      k := k || ('give:' || r.id);
      perform public.put_task('care', 'give:' || r.id, r.name || ' is waiting for a sample', 'Signed up on ' || to_char(r.created_at at time zone 'Asia/Kolkata', 'DD Mon') || case when r.area is not null then ', ' || r.area else '' end || '. Code ' || r.code || '.', 'people', r.phone, 'Hello ' || r.name || ', this is Naveen from Kalimpahar. Your free tea sample is ready. When can I give it to you?');
    end loop;
    for r in select p.id, p.name, count(*) n from public.products p join public.interests i on p.id = any(i.items) where p.status = 'live' and p.stock_qty > 0 group by p.id, p.name loop
      k := k || ('open:' || r.id);
      perform public.put_task('care', 'open:' || r.id, 'Tell ' || r.n || case when r.n = 1 then ' person ' else ' people ' end || r.name || ' is open', 'They asked to be told. Their numbers are in People, Waiting list.', 'people');
    end loop; perform public.finish_run('care', k, 'No one is waiting for you'); end if;

  if exists (select 1 from public.staff where id = 'accounts' and enabled and (p_only is null or p_only = id)) then k := '{}';
    for r in select * from public.orders where status = 'delivered' and not paid loop
      k := k || ('unpaid:' || r.id);
      perform public.put_task('accounts', 'unpaid:' || r.id, 'Order ' || r.number || ' is delivered but not paid', r.customer_name || ' owes ₹' || to_char(r.total, 'FM999999990') || '.', 'orders', r.phone, 'Hello ' || r.customer_name || ', a small reminder that ₹' || to_char(r.total, 'FM999999990') || ' for Kalimpahar order ' || r.number || ' is still to be paid. Thank you.');
    end loop;
    for r in select * from public.products where status in ('soon','live') and price is not null and (cost_price is null or cost_price > price * 0.65) loop
      k := k || ('margin:' || r.id || ':' || (r.cost_price is null)::text);
      perform public.put_task('accounts', 'margin:' || r.id || ':' || (r.cost_price is null)::text, case when r.cost_price is null then 'Add what ' || r.name || ' costs you' else r.name || ' leaves a thin profit' end, case when r.cost_price is null then 'Without it, your profit cannot be worked out.' else 'It costs ₹' || to_char(r.cost_price,'FM999990') || ' and sells for ₹' || to_char(r.price,'FM999990') || ', before delivery and GST.' end, 'products');
    end loop; perform public.finish_run('accounts', k, 'The books look right'); end if;

  if exists (select 1 from public.staff where id = 'catalogue' and enabled and (p_only is null or p_only = id)) then k := '{}';
    a := 0; m := null;
    for r in select p.*, array_remove(array[case when price is null then 'price' end, case when net_weight_g is null then 'weight' end, case when ingredients = '' then 'ingredients' end, case when origin_place = '' then 'where it is from' end, case when best_before = '' then 'best before' end, case when storage = '' then 'storage' end, case when tasting_notes = '' then 'taste' end], null) miss from public.products p where status in ('soon','live') order by sort loop
      if cardinality(r.miss) > 0 then
        if r.status = 'live' then k := k || ('facts:' || r.id);
          perform public.put_task('catalogue', 'facts:' || r.id, r.name || ' needs ' || cardinality(r.miss) || case when cardinality(r.miss) = 1 then ' fact' else ' facts' end || ' from you', 'Missing: ' || array_to_string(r.miss, ', ') || '.', 'products');
        else a := a + 1; if m is null then m := r.name || ': ' || array_to_string(r.miss, ', '); end if; end if; end if;
    end loop;
    -- products that are not on sale yet share one line, so the list stays short
    if a > 0 then k := k || 'facts'::text; perform public.put_task('catalogue', 'facts', a || case when a = 1 then ' product needs' else ' products need' end || ' facts before going on sale', 'Start with ' || m || '.', 'products'); end if;
    if coalesce((select value from public.settings where key = 'fssai_number'),'') = '' then k := k || 'fssai'::text; perform public.put_task('catalogue', 'fssai', 'Add your FSSAI number', 'Nothing can go on sale until it is in Settings.', 'settings'); end if;
    if coalesce((select value from public.settings where key = 'delivery_text'),'') = '' or coalesce((select value from public.settings where key = 'returns_text'),'') = '' then k := k || 'policies'::text; perform public.put_task('catalogue', 'policies', 'Write your delivery and returns rules', 'Buyers, Google and payment companies all look for them.', 'settings'); end if;
    perform public.finish_run('catalogue', k, 'Every product is complete'); end if;

  if exists (select 1 from public.staff where id = 'website' and enabled and (p_only is null or p_only = id)) then k := '{}';
    select coalesce(sum(visits) filter (where day > d - 7),0), coalesce(sum(visits) filter (where day <= d - 7),0) into a, b from public.page_stats where day > d - 14;
    if b >= 20 and a < b * 0.7 then k := k || ('drop:' || to_char(d,'IYYY-IW')); perform public.put_task('website', 'drop:' || to_char(d,'IYYY-IW'), 'Visits fell this week', a || ' visits, down from ' || b || ' the week before.', 'growth'); end if;
    select string_agg(x->>'name', ', '), count(*) into m, a from (select jsonb_array_elements(results) x from (select results from public.site_checks order by checked_at desc limit 1) z) y where not (x->>'ok')::boolean;
    if a > 0 then k := k || 'checks'::text; perform public.put_task('website', 'checks', a || case when a = 1 then ' website check' else ' website checks' end || ' did not pass', 'Not passing: ' || m || '.', 'growth'); end if;
    if not exists (select 1 from public.ai_checks where checked_on > d - 31) then k := k || ('ai:' || to_char(d,'YYYY-MM')); perform public.put_task('website', 'ai:' || to_char(d,'YYYY-MM'), 'Do this month''s AI check', 'Ask ChatGPT, Claude, Gemini, Perplexity and Google the 7 questions, and note if they mention you.', 'growth'); end if;
    if not exists (select 1 from public.search_stats where week > d - 14) then k := k || ('search:' || to_char(d,'IYYY-IW')); perform public.put_task('website', 'search:' || to_char(d,'IYYY-IW'), 'Add your Google Search numbers', 'Copy clicks and impressions from Search Console. It takes a minute.', 'growth'); end if;
    perform public.finish_run('website', k, 'The website is healthy'); end if;

  delete from public.staff_log where ran_at < now() - interval '60 days';
end $$;

/* ---------- who can do what ---------- */
do $$ declare t text; begin
  foreach t in array array['settings','products','orders','order_items','stock_moves','expenses','reviews','page_stats','site_checks','ai_checks','search_stats','staff','staff_log','tasks'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy "admin only" on public.%I for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()))', t);
  end loop; end $$;
grant insert, update, delete on public.settings, public.expenses, public.reviews, public.ai_checks, public.search_stats to authenticated;
grant insert on public.stock_moves to authenticated;
grant update (status, paid, pay_method, tracking, notes, address, pincode, phone, customer_name) on public.orders to authenticated;
grant update (name, enabled) on public.staff to authenticated;
grant update (status, closed_at) on public.tasks to authenticated;
grant delete on public.products to authenticated;
grant insert (id, sku, name, category, status, price, mrp, net_weight_g, low_stock_at, short_text, description, how_to_use, form, origin_place, ingredients, tasting_notes, harvest, storage, best_before, brew_temp_c, brew_time_min, cups_per_pack, caffeine_note, batch_note, packed_by, gtin, image_url, tint, free_sample, sort, cost_price, supplier, private_notes) on public.products to authenticated;
grant update (sku, name, category, status, price, mrp, net_weight_g, low_stock_at, short_text, description, how_to_use, form, origin_place, ingredients, tasting_notes, harvest, storage, best_before, brew_temp_c, brew_time_min, cups_per_pack, caffeine_note, batch_note, packed_by, gtin, image_url, tint, free_sample, sort, cost_price, supplier, private_notes) on public.products to authenticated;
-- visitors: published products only, and never cost, supplier or notes
grant select (id, sku, name, category, status, price, mrp, net_weight_g, stock_qty, short_text, description, how_to_use, form, origin_place, ingredients, tasting_notes, harvest, storage, best_before, brew_temp_c, brew_time_min, cups_per_pack, caffeine_note, batch_note, packed_by, gtin, image_url, tint, free_sample, sort, updated_at) on public.products to anon;
create policy "visitors see published" on public.products for select to anon using (status in ('soon','live'));
grant select on public.settings to anon;
create policy "visitors see public settings" on public.settings for select to anon using (is_public);
revoke all on function public.create_order(jsonb), public.run_staff(text), public.put_task(text,text,text,text,text,text,text), public.finish_run(text,text[],text), public.track_view(text,text,boolean), public.products_guard(), public.apply_move(), public.order_status(), public.touch_lead(), public.product_print(public.products) from public, anon, authenticated;
grant execute on function public.create_order(jsonb), public.run_staff(text), public.product_print(public.products) to authenticated;
grant execute on function public.track_view(text,text,boolean) to anon, authenticated;
