-- Pre-bookings: people say what they want, nothing is paid. Only you can read them.
create table public.prebookings (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  name text not null check (char_length(name) between 1 and 60),
  phone text not null unique check (phone ~ '^[6-9][0-9]{9}$'),
  pincode text not null check (pincode ~ '^[1-9][0-9]{5}$'),
  items jsonb not null check (jsonb_typeof(items) = 'object' and items <> '{}'::jsonb),
  source text not null default 'website' check (char_length(source) <= 40),
  status text not null default 'new' check (status in ('new','contacted','ordered','cancelled')),
  consent_at timestamptz not null default now()
);
create index prebookings_updated_idx on public.prebookings (updated_at desc);
alter table public.prebookings enable row level security;
revoke all on public.prebookings from anon, authenticated;
grant select, delete on public.prebookings to authenticated;
grant update (status) on public.prebookings to authenticated;
create policy "admin reads prebookings"   on public.prebookings for select to authenticated using ((select public.is_admin()));
create policy "admin updates prebookings" on public.prebookings for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin deletes prebookings" on public.prebookings for delete to authenticated using ((select public.is_admin()));

-- p_items is {"product-id": packs}. Booking again with the same number replaces the earlier choice.
create function public.submit_prebooking(p_name text, p_phone text, p_pincode text, p_items jsonb, p_source text, p_consent boolean)
returns json language plpgsql security definer set search_path = '' as $$
declare v_items jsonb;
begin
  if p_consent is not true then raise exception 'consent required'; end if;
  if (select count(*) from public.prebookings where updated_at > now() - interval '1 hour') >= 300 then raise exception 'too many requests, try later'; end if;
  if jsonb_typeof(p_items) is distinct from 'object' then raise exception 'choose a product'; end if;
  select jsonb_object_agg(e.key, least(e.value::int, 10)) into v_items
    from jsonb_each_text(p_items) e join public.products p on p.id = e.key and p.status in ('soon','live')
    where e.value ~ '^[1-9][0-9]?$';
  if v_items is null then raise exception 'choose a product'; end if;
  insert into public.prebookings as b (name, phone, pincode, items, source)
  values (trim(p_name), p_phone, p_pincode, v_items, left(coalesce(nullif(trim(p_source), ''), 'website'), 40))
  on conflict (phone) do update set name = excluded.name, pincode = excluded.pincode, items = excluded.items, status = 'new', updated_at = now(), consent_at = now();
  return json_build_object('status', 'ok');
end $$;
revoke all on function public.submit_prebooking(text,text,text,jsonb,text,boolean) from public;
grant execute on function public.submit_prebooking(text,text,text,jsonb,text,boolean) to anon, authenticated;

-- the discount shown on the pre-booking page. Empty means "a launch discount", without a number.
insert into public.settings (key, value, is_public) values ('prebook_percent', '', true) on conflict (key) do nothing;
