-- Publishing: Netlify rebuilds the website from this database, by button or by itself at night.
insert into public.settings (key, value, is_public) values ('build_hook','',false),('auto_publish','on',false);
create table public.publishes (id bigint generated always as identity primary key, at timestamptz not null default now(), by_itself boolean not null default false, print text not null default '');
alter table public.publishes enable row level security;
revoke all on public.publishes from anon, authenticated;
grant select on public.publishes to authenticated;
create policy "admin only" on public.publishes for select to authenticated using ((select public.is_admin()));

-- what the website build reads: published products and public settings, nothing else
create function public.site_data() returns json language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'products', (select coalesce(json_agg(to_jsonb(p) - '{cost_price,supplier,private_notes,low_stock_at,created_at}'::text[] order by p.sort, p.id), '[]') from public.products p where p.status in ('soon','live')),
    'prints', (select coalesce(json_object_agg(p.id, public.product_print(p)), '{}') from public.products p where p.status in ('soon','live')),
    'settings', (select json_object_agg(key, value) from public.settings where is_public)) $$;

create function public.publish_site(p_auto boolean default false) returns json language plpgsql security definer set search_path = '' as $$
declare hook text := (select value from public.settings where key = 'build_hook'); fp text; n int;
begin
  if not (public.is_admin() or (auth.uid() is null and session_user in ('postgres','supabase_admin'))) then raise exception 'not allowed'; end if;
  if coalesce(hook,'') = '' then if p_auto then return json_build_object('status','skip'); end if; raise exception 'Connect Netlify in Settings first.'; end if;
  if hook !~ '^https://api\.netlify\.com/build_hooks/[A-Za-z0-9]{10,60}$' then raise exception 'The Netlify link in Settings does not look right.'; end if;
  select md5(coalesce((select string_agg(public.product_print(p), ',' order by p.id) from public.products p where status in ('soon','live')),'') || coalesce((select string_agg(key || '=' || value, ',' order by key) from public.settings where is_public),'')) into fp;
  if exists (select 1 from public.publishes where at > now() - interval '3 minutes') then return json_build_object('status','wait'); end if;
  if p_auto then
    -- at most 12 a month by itself, so there are always free Netlify credits left for you
    if (select value from public.settings where key = 'auto_publish') is distinct from 'on' or fp = (select print from public.publishes order by at desc limit 1) or (select count(*) from public.publishes where by_itself and at > date_trunc('month', now())) >= 12 then return json_build_object('status','skip'); end if;
  end if;
  perform net.http_post(url := hook || '?trigger_title=' || case when p_auto then 'Nightly+update' else 'Published+from+the+dashboard' end, body := '{}'::jsonb);
  insert into public.publishes (by_itself, print) values (p_auto, fp);
  select count(*) into n from public.publishes where at > date_trunc('month', now());
  return json_build_object('status','ok','month',n);
end $$;
revoke all on function public.site_data(), public.publish_site(boolean) from public, anon, authenticated;
grant execute on function public.site_data() to anon, authenticated;
grant execute on function public.publish_site(boolean) to authenticated;
-- 20:00 UTC is 1:30 at night in India
select cron.schedule('nightly-publish', '0 20 * * *', 'select public.publish_site(true)');
