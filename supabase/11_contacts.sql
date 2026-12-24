-- Suppliers and the people who work with you. Only you, signed in, can see or change these.
create table public.suppliers (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  name text not null check (char_length(name) between 1 and 100), contact_name text not null default '' check (char_length(contact_name) <= 80),
  phone text not null default '' check (phone ~ '^([0-9]{10,11})?$'), email text not null default '' check (char_length(email) <= 120), place text not null default '' check (char_length(place) <= 200),
  kind text not null default 'goods' check (kind in ('goods','packer','packaging','delivery','other')), products text[] not null default '{}' check (cardinality(products) <= 40),
  status text not null default 'found' check (status in ('found','talking','sample','buying','stopped')),
  price_note text not null default '' check (char_length(price_note) <= 200), min_order text not null default '' check (char_length(min_order) <= 200),
  fssai text not null default '' check (fssai ~ '^([0-9]{14})?$'), link text not null default '' check (link = '' or link ~ '^https?://'), notes text not null default '' check (char_length(notes) <= 2000));
create table public.team (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  name text not null check (char_length(name) between 1 and 80), role text not null default '' check (char_length(role) <= 80),
  phone text not null default '' check (phone ~ '^([0-9]{10,11})?$'), email text not null default '' check (char_length(email) <= 120),
  jobs text not null default '' check (char_length(jobs) <= 1000), active boolean not null default true);
alter table public.suppliers enable row level security; alter table public.team enable row level security;
revoke all on public.suppliers, public.team from anon, authenticated;
grant select, insert, update, delete on public.suppliers, public.team to authenticated;
create policy "admin only" on public.suppliers for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin only" on public.team for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));

-- what the stock keeper says when something runs low: who to call, their number, and a message ready to send
create function public.who_to_call(p_product text, p_name text) returns json language sql stable security definer set search_path = '' as $$
  select coalesce((select json_build_object('detail', ' Call ' || case when s.contact_name <> '' then s.contact_name || ' at ' else '' end || s.name || case when s.phone <> '' then ', ' || s.phone else '' end || '.', 'phone', s.phone,
      'message', case when s.phone ~ '^[6-9][0-9]{9}$' then 'Namaste' || case when s.contact_name <> '' then ' ' || s.contact_name else '' end || ', this is Naveen from Kalimpahar. I need more ' || p_name || '. What is the price today, and how soon can you send it?' else '' end)
    from public.suppliers s where s.status = 'buying' and s.kind in ('goods','packer') and p_product = any(s.products) order by (s.phone = ''), s.created_at limit 1),
    json_build_object('detail', ' No supplier is marked “Buying from” for this yet. Add one in Contacts.', 'phone', '', 'message', '')) $$;
revoke all on function public.who_to_call(text,text) from public, anon, authenticated;

do $do$
declare f text := pg_get_functiondef('public.run_staff(text)'::regprocedure);
  a text := $a$ || case when r.supplier <> '' then ' Supplier: ' || r.supplier || '.' else '' end, 'products');$a$;
  b text := $b$ || (public.who_to_call(r.id, r.name)->>'detail'), 'products', public.who_to_call(r.id, r.name)->>'phone', public.who_to_call(r.id, r.name)->>'message');$b$;
begin
  if position(a in f) = 0 then raise exception 'the stock rule was not found'; end if;
  execute replace(f, a, b);
end $do$;
