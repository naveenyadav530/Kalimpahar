-- WhatsApp automatic replies. The words are fixed replies you can edit, so there is no AI cost. Only you can read the chats.
create table public.wa_replies (
  id text primary key check (id ~ '^[a-z0-9-]{2,30}$'), title text not null check (char_length(title) between 1 and 60),
  words text[] not null default '{}' check (cardinality(words) <= 40), reply text not null check (char_length(reply) between 1 and 1500),
  to_owner boolean not null default false, enabled boolean not null default true, sort int not null default 100);
create table public.wa_chats (
  phone text primary key check (phone ~ '^[0-9]{8,15}$'), name text not null default '', last_in timestamptz, last_at timestamptz not null default now(),
  needs_you boolean not null default false, quiet_until timestamptz, opted_out boolean not null default false);
create table public.wa_messages (
  id bigint generated always as identity primary key, wamid text unique, phone text not null references public.wa_chats(phone) on delete cascade,
  direction text not null check (direction in ('in','auto','me')), body text not null check (char_length(body) <= 4096), reply_id text, error text, created_at timestamptz not null default now());
create index wa_messages_phone_idx on public.wa_messages (phone, created_at desc);
alter table public.wa_replies enable row level security; alter table public.wa_chats enable row level security; alter table public.wa_messages enable row level security;
revoke all on public.wa_replies, public.wa_chats, public.wa_messages from anon, authenticated;
grant select on public.wa_replies, public.wa_chats, public.wa_messages to authenticated;
grant delete on public.wa_chats to authenticated;
grant select on public.wa_chats, public.settings to service_role; -- the whatsapp function reads these before sending a dashboard reply
grant update (title, words, reply, enabled) on public.wa_replies to authenticated;
grant update (needs_you) on public.wa_chats to authenticated;
create policy "admin only" on public.wa_replies for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.wa_chats for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.wa_messages for select to authenticated using ((select public.is_admin()));

insert into public.wa_replies (id, title, words, reply, to_owner, sort) values
('stop','Stop messages','{stop,unsubscribe}',E'Okay, no more automatic messages from us. Send START if you want them again.',false,1),
('owner','Talk to Naveen','{5,naveen,human,call,talk,complaint,problem,refund,damaged,wholesale,bulk,cafe}',E'Thank you. Naveen will read this and reply to you himself.',true,10),
('price','Price','{3,price,prices,rate,cost,kitna,kitne,daam,discount,offer}',E'Our prices are not fixed yet. If you pre-book, we send you the price here first, and then you decide. Pre-bookers get a launch discount.\n\nhttps://kalimpahar.com/prebook?s=whatsapp',false,20),
('delivery','Delivery','{4,delivery,deliver,shipping,courier,pincode}',E'We are not delivering yet. We plan to start with Gurugram and Delhi. Pre-book with your PIN code and we will tell you when we reach you.\n\nhttps://kalimpahar.com/prebook?s=whatsapp',false,30),
('prebook','Pre-book','{1,book,booking,prebook,"pre book",order,buy,kharidna,mangwana}',E'You can pre-book here. It takes a minute and there is nothing to pay now.\n\nhttps://kalimpahar.com/prebook?s=whatsapp',false,40),
('products','Products','{2,product,products,tea,chai,coffee,dalle,pickle,paste,cardamom,elaichi,shiitake,mushroom,list,menu,catalogue}',E'We are starting with Kalimpong black tea, Assam tea, Kalimpong coffee, dalle chilli paste and pickle, large cardamom and dried shiitake.\n\nSee them here: https://kalimpahar.com/shop?s=whatsapp',false,50),
('welcome','Welcome message','{start,hi,hii,hello,hey,namaste,hlo}',E'Namaste! This is Kalimpahar, tea, coffee and dalle from the eastern hills. We are opening soon.\n\nReply with a number:\n1. Pre-book\n2. Products\n3. Price\n4. Delivery\n5. Talk to Naveen\n\nThis is an automatic reply.',false,60),
('handoff','When it does not understand','{}',E'I am an automatic reply and I did not understand that. Naveen will read it and reply to you himself. You can also send 1 to pre-book or 2 to see our products.',true,900);
insert into public.settings (key, value, is_public) values ('wa_auto','on',false),('wa_phone_id','',false) on conflict (key) do nothing;

-- called by the WhatsApp function for each message. Saves it once and says what to reply, or null for "leave it to Naveen".
create function public.wa_incoming(p_wamid text, p_phone text, p_name text, p_body text, p_phone_id text default null) returns json language plpgsql security definer set search_path = '' as $$
declare c public.wa_chats; r public.wa_replies; t text; got bigint;
begin
  insert into public.wa_chats as x (phone, name, last_in, last_at) values (p_phone, left(coalesce(p_name,''),80), now(), now())
    on conflict (phone) do update set name = case when excluded.name <> '' then excluded.name else x.name end, last_in = now(), last_at = now() returning * into c;
  insert into public.wa_messages (wamid, phone, direction, body) values (p_wamid, p_phone, 'in', left(coalesce(nullif(p_body,''),'(empty)'),4096)) on conflict (wamid) do nothing returning id into got;
  if got is null then return json_build_object('reply', null); end if;
  if p_phone_id ~ '^[0-9]{5,25}$' then update public.settings set value = p_phone_id where key = 'wa_phone_id' and value is distinct from p_phone_id; end if;
  t := ' ' || trim(regexp_replace(lower(coalesce(p_body,'')), '[^[:alnum:]]+', ' ', 'g')) || ' ';
  if t = ' stop ' or t = ' unsubscribe ' then update public.wa_chats set opted_out = true where phone = p_phone; select * into r from public.wa_replies where id = 'stop'; return json_build_object('reply', r.reply, 'id', r.id); end if;
  if c.opted_out then if t = ' start ' then update public.wa_chats set opted_out = false where phone = p_phone; else update public.wa_chats set needs_you = true where phone = p_phone; return json_build_object('reply', null); end if; end if;
  -- off, Naveen is already talking to them, or too many automatic replies in an hour: stay quiet and flag it
  if (select value from public.settings where key = 'wa_auto') is distinct from 'on' or c.quiet_until > now() or (select count(*) from public.wa_messages where phone = p_phone and direction = 'auto' and created_at > now() - interval '1 hour') >= 8 then
    update public.wa_chats set needs_you = true where phone = p_phone; return json_build_object('reply', null); end if;
  select * into r from public.wa_replies w where w.enabled and w.id not in ('stop','handoff') and exists (select 1 from unnest(w.words) z where z ~ '\S' and position(' ' || lower(trim(z)) || ' ' in t) > 0)
    and (t !~ '^ [1-9] $' or trim(t) = any(w.words)) and (t ~ '^ [1-9] $' or exists (select 1 from unnest(w.words) z where z !~ '^[0-9]+$' and z ~ '\S' and position(' ' || lower(trim(z)) || ' ' in t) > 0)) order by w.sort limit 1;
  if r.id is null and not exists (select 1 from public.wa_messages where phone = p_phone and direction in ('auto','me') and created_at > now() - interval '24 hours') then select * into r from public.wa_replies where id = 'welcome' and enabled; if r.id is not null then update public.wa_chats set needs_you = true where phone = p_phone; end if; end if;
  if r.id is null then if c.needs_you then return json_build_object('reply', null); end if; select * into r from public.wa_replies where id = 'handoff' and enabled; update public.wa_chats set needs_you = true where phone = p_phone; end if;
  if r.id is null then return json_build_object('reply', null); end if;
  if r.to_owner then update public.wa_chats set needs_you = true, quiet_until = case when r.id = 'owner' then now() + interval '12 hours' else quiet_until end where phone = p_phone; end if;
  return json_build_object('reply', r.reply, 'id', r.id);
end $$;
create function public.wa_sent(p_phone text, p_body text, p_reply_id text, p_wamid text, p_error text, p_me boolean) returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into public.wa_messages (wamid, phone, direction, body, reply_id, error) values (p_wamid, p_phone, case when p_me then 'me' else 'auto' end, left(p_body,4096), p_reply_id, left(p_error,300)) on conflict (wamid) do nothing;
  update public.wa_chats set last_at = now(), needs_you = case when p_error is not null then true when p_me then false else needs_you end, quiet_until = case when p_me and p_error is null then now() + interval '12 hours' else quiet_until end where phone = p_phone;
end $$;
revoke all on function public.wa_incoming(text,text,text,text,text), public.wa_sent(text,text,text,text,text,boolean) from public, anon, authenticated;
grant execute on function public.wa_incoming(text,text,text,text,text), public.wa_sent(text,text,text,text,text,boolean) to service_role;

-- the staff now watch pre-bookings and WhatsApp too, and the Google and AI checks start a week after Google was connected
insert into public.settings (key, value, is_public) values ('google_since','2026-12-24',false) on conflict (key) do nothing;
create or replace function public.run_staff(p_only text default null) returns void language plpgsql security definer set search_path = '' as $$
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
    select count(*) into a from public.prebookings where status = 'new';
    if a > 0 then k := k || 'prebook'::text; perform public.put_task('care', 'prebook', a || case when a = 1 then ' new pre-booking' else ' new pre-bookings' end || ' to answer', 'Thank each person on WhatsApp, then change them from New to Messaged.', 'people'); end if;
    select count(*) into a from public.wa_chats where needs_you;
    if a > 0 then k := k || 'whatsapp'::text; perform public.put_task('care', 'whatsapp', a || case when a = 1 then ' WhatsApp chat needs' else ' WhatsApp chats need' end || ' you', 'The automatic reply left these for you.', 'whatsapp'); end if;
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
    if coalesce((select value from public.settings where key = 'google_since' and value ~ '^\d{4}-\d\d-\d\d$')::date, d - 8) <= d - 7 and not exists (select 1 from public.ai_checks where checked_on > d - 31) then k := k || ('ai:' || to_char(d,'YYYY-MM')); perform public.put_task('website', 'ai:' || to_char(d,'YYYY-MM'), 'Do this month''s AI check', 'Ask ChatGPT, Claude, Gemini, Perplexity and Google the 7 questions, and note if they mention you.', 'growth'); end if;
    if coalesce((select value from public.settings where key = 'google_since' and value ~ '^\d{4}-\d\d-\d\d$')::date, d - 8) <= d - 7 and not exists (select 1 from public.search_stats where week > d - 14) then k := k || ('search:' || to_char(d,'IYYY-IW')); perform public.put_task('website', 'search:' || to_char(d,'IYYY-IW'), 'Add your Google Search numbers', 'Copy clicks and impressions from Search Console. It takes a minute.', 'growth'); end if;
    perform public.finish_run('website', k, 'The website is healthy'); end if;

  delete from public.staff_log where ran_at < now() - interval '60 days';
end $$;
