-- One chosen supplier for each thing Naveen buys. The stock keeper contacts that one.
create table public.supply_choices (
  item text primary key check (char_length(item) between 1 and 80), -- a product id, or packaging, packer, delivery
  supplier_id uuid not null references public.suppliers(id) on delete cascade, chosen_at timestamptz not null default now());
create index supply_choices_supplier on public.supply_choices (supplier_id);
alter table public.supply_choices enable row level security;
revoke all on public.supply_choices from anon, authenticated;
grant select on public.supply_choices to authenticated;
create policy "admin only" on public.supply_choices for select to authenticated using ((select public.is_admin()));

-- keeps the choices true when a supplier is edited: one that is no longer "My supplier" supplies nothing
create function public.supplier_changed() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status <> 'buying' then delete from public.supply_choices where supplier_id = new.id; return new; end if;
  delete from public.supply_choices c where c.supplier_id = new.id and c.item not in ('packaging','packer','delivery') and not (c.item = any(new.products));
  if coalesce(current_setting('kp.choosing', true), '') <> 'yes' then -- marked by hand: it gets everything it sells that has no supplier yet
    insert into public.supply_choices (item, supplier_id) select i, new.id from unnest(new.products || case when new.kind in ('packaging','packer','delivery') then array[new.kind] else '{}'::text[] end) i where i <> '' on conflict do nothing;
  end if;
  return new;
end $$;
revoke all on function public.supplier_changed() from public, anon, authenticated;
create trigger supplier_changed after insert or update of status, products, kind on public.suppliers for each row execute function public.supplier_changed();

-- the drop-down in Contacts: pick a supplier for one thing, or none
create function public.choose_supplier(p_item text, p_supplier uuid) returns void language plpgsql security definer set search_path = '' as $$
declare old uuid; extra boolean := p_item in ('packaging','packer','delivery');
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  if not extra and not exists (select 1 from public.products where id = p_item) then raise exception 'That product does not exist.'; end if;
  select supplier_id into old from public.supply_choices where item = p_item;
  if old is not distinct from p_supplier then return; end if;
  perform set_config('kp.choosing', 'yes', true);
  if p_supplier is null then delete from public.supply_choices where item = p_item;
  else
    update public.suppliers set status = 'buying', products = case when extra or p_item = any(products) then products else products || p_item end where id = p_supplier;
    if not found then raise exception 'That supplier does not exist.'; end if;
    insert into public.supply_choices (item, supplier_id) values (p_item, p_supplier) on conflict (item) do update set supplier_id = excluded.supplier_id, chosen_at = now();
  end if;
  if old is not null and not exists (select 1 from public.supply_choices where supplier_id = old) then update public.suppliers set status = 'talking' where id = old and status = 'buying'; end if;
  perform set_config('kp.choosing', '', true);
end $$;
revoke all on function public.choose_supplier(text,uuid) from public, anon, authenticated;
grant execute on function public.choose_supplier(text,uuid) to authenticated;

-- anyone already marked keeps their products
insert into public.supply_choices (item, supplier_id) select distinct on (i) i, s.id from public.suppliers s cross join lateral unnest(s.products || case when s.kind in ('packaging','packer','delivery') then array[s.kind] else '{}'::text[] end) i where s.status = 'buying' and i <> '' order by i, (s.phone = ''), s.created_at on conflict do nothing;

create or replace function public.who_to_call(p_product text, p_name text) returns json language sql stable security definer set search_path = '' as $$
  select coalesce((select json_build_object('detail', ' Call ' || case when s.contact_name <> '' then s.contact_name || ' at ' else '' end || s.name || case when s.phone <> '' then ', ' || s.phone else '' end || '.', 'phone', s.phone,
      'message', case when s.phone ~ '^[6-9][0-9]{9}$' then 'Namaste' || case when s.contact_name <> '' then ' ' || s.contact_name else '' end || ', this is Naveen from Kalimpahar. I need more ' || p_name || '. What is the price today, and how soon can you send it?' else '' end)
    from public.supply_choices c join public.suppliers s on s.id = c.supplier_id where c.item = p_product),
    json_build_object('detail', ' No supplier is chosen for this yet. Choose one in Contacts.', 'phone', '', 'message', '')) $$;
