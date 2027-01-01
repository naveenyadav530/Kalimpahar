-- One line for each homestay to call, with every number it has and its website. Before this a homestay with three numbers was on the list three times.
-- The list itself (names and numbers) is private and was loaded apart from this file.
alter table public.known_homes
  add column others text[] not null default '{}' check (cardinality(others) <= 12 and array_to_string(others, ',', '?') ~ '^([6-9][0-9]{9}(,[6-9][0-9]{9})*)?$'),
  add column website text not null default '' check (website = '' or (char_length(website) <= 300 and website ~* '^https?://[a-z0-9-]+(\.[a-z0-9-]+)+([/?#][^\s<>"'']*)?$')),
  -- false when the address was there once and does not work any more
  add column site_ok boolean,
  add column contact text not null default '' check (char_length(contact) <= 120);
grant update (others, website, site_ok) on public.known_homes to authenticated;
-- an owner can join with any of the numbers
create or replace function public.owner_joined() returns trigger language plpgsql security definer set search_path = '' as $$
begin update public.known_homes set status = 'joined' where (phone = new.phone or new.phone = any(others)) and status <> 'joined'; return null; end $$;
do $$ declare f text := pg_get_functiondef('public.owner_home()'::regprocedure); a text := 'from public.known_homes k where k.phone = o.phone)'; b text := 'from public.known_homes k where k.phone = o.phone or o.phone = any(k.others) order by k.phone = o.phone desc limit 1)';
begin if (length(f) - length(replace(f, a, ''))) <> length(a) then raise exception 'owner_home has changed'; end if; execute replace(f, a, b); end $$;
-- Asha also hears how many have no website that works, because Naveen can make one for them
do $$ declare f text := pg_get_functiondef('public.growth_brief()'::regprocedure); a text := '''called_last_7_days'', (select count(*) from public.known_homes where tried_at > now() - interval ''7 days'')'; b text := a || ', ''no_working_website'', (select count(*) from public.known_homes where website = '''' or site_ok is false)';
begin if (length(f) - length(replace(f, a, ''))) <> length(a) then raise exception 'growth_brief has changed'; end if; execute replace(f, a, b); end $$;
