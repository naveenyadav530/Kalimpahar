-- Kalimpahar: sample sign-ups. Paste all of this into Supabase > SQL Editor > Run.
create table public.leads (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  code text not null unique,
  name text not null check (char_length(name) between 1 and 60),
  phone text not null unique check (phone ~ '^[6-9][0-9]{9}$'),
  email text check (char_length(email) <= 100),
  area text check (char_length(area) <= 60),
  lover text not null check (lover in ('chai','coffee','both')),
  tea_style text not null check (tea_style in ('milk','black','both','none')),
  knows_kalimpong text not null check (knows_kalimpong in ('visited','heard','new')),
  wants text[] not null default '{}',
  source text not null default 'direct' check (char_length(source) <= 40),
  consent_at timestamptz not null default now(),
  status text not null default 'new' check (status in ('new','given','reviewed','customer')),
  notes text check (char_length(notes) <= 1000)
);
create index leads_created_idx on public.leads (created_at desc);

-- Only people listed here can see the dashboard, even if someone else signs up.
create table public.admins (user_id uuid primary key references auth.users(id) on delete cascade);

create function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.admins where user_id = (select auth.uid())) $$;
revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;

alter table public.leads enable row level security;
alter table public.admins enable row level security;
revoke all on public.leads, public.admins from anon, authenticated;
grant select, delete on public.leads to authenticated;
grant update (status, notes) on public.leads to authenticated;
create policy "admin reads leads"   on public.leads for select to authenticated using ((select public.is_admin()));
create policy "admin updates leads" on public.leads for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "admin deletes leads" on public.leads for delete to authenticated using ((select public.is_admin()));

-- The public form can call only this. It can add one lead per number and read nothing.
create function public.submit_lead(
  p_name text, p_phone text, p_email text, p_area text, p_lover text,
  p_tea_style text, p_knows text, p_wants text[], p_source text, p_consent boolean
) returns json
language plpgsql security definer set search_path = '' as $$
declare
  v_code text;
  v_wants text[];
begin
  if p_consent is not true then raise exception 'consent required'; end if;
  if (select count(*) from public.leads where created_at > now() - interval '1 hour') >= 300 then
    raise exception 'too many sign-ups, try later';
  end if;
  select coalesce(array_agg(distinct w), '{}') into v_wants
    from unnest(coalesce(p_wants, '{}')) w
    where w in ('coffee','darjeeling','dalle','cardamom','shiitake');
  v_code := 'KP-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
  insert into public.leads (code, name, phone, email, area, lover, tea_style, knows_kalimpong, wants, source)
  values (v_code, trim(p_name), p_phone, nullif(trim(p_email), ''), nullif(trim(p_area), ''),
          p_lover, p_tea_style, p_knows, v_wants, coalesce(nullif(trim(p_source), ''), 'direct'))
  on conflict (phone) do nothing;
  if not found then return json_build_object('status', 'already'); end if;
  return json_build_object('status', 'ok', 'code', v_code);
end $$;
revoke all on function public.submit_lead(text,text,text,text,text,text,text,text[],text,boolean) from public;
grant execute on function public.submit_lead(text,text,text,text,text,text,text,text[],text,boolean) to anon, authenticated;
