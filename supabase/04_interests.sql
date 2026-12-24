-- Already applied to your Kalimpahar project on 24 Dec 2026. Kept here as a record.
create table public.interests (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  name text not null check (char_length(name) between 1 and 60),
  phone text not null unique check (phone ~ '^[6-9][0-9]{9}$'),
  items text[] not null default '{}' check (cardinality(items) <= 30),
  source text not null default 'website' check (char_length(source) <= 40),
  consent_at timestamptz not null default now()
);
create index interests_updated_idx on public.interests (updated_at desc);
alter table public.interests enable row level security;
revoke all on public.interests from anon, authenticated;
grant select, delete on public.interests to authenticated;
create policy "admin reads interests"   on public.interests for select to authenticated using ((select public.is_admin()));
create policy "admin deletes interests" on public.interests for delete to authenticated using ((select public.is_admin()));
create function public.submit_interest(p_name text, p_phone text, p_items text[], p_source text, p_consent boolean)
returns json language plpgsql security definer set search_path = '' as $$
declare v_items text[];
begin
  if p_consent is not true then raise exception 'consent required'; end if;
  if (select count(*) from public.interests where updated_at > now() - interval '1 hour') >= 300 then
    raise exception 'too many requests, try later';
  end if;
  select coalesce(array_agg(distinct w), '{}') into v_items
    from (select w from unnest(coalesce(p_items, '{}')) w where w ~ '^[a-z0-9-]{2,40}$' limit 20) t;
  if cardinality(v_items) = 0 then raise exception 'choose a product'; end if;
  insert into public.interests as i (name, phone, items, source)
  values (trim(p_name), p_phone, v_items, coalesce(nullif(trim(p_source), ''), 'website'))
  on conflict (phone) do update
    set items = (select array_agg(distinct w) from unnest(i.items || excluded.items) w), updated_at = now();
  return json_build_object('status', 'ok');
end $$;
revoke all on function public.submit_interest(text,text,text[],text,boolean) from public;
grant execute on function public.submit_interest(text,text,text[],text,boolean) to anon, authenticated;
