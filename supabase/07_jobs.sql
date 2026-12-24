-- Photo storage, the website checker and the daily timetable.
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('products','products',true,5242880,array['image/webp','image/jpeg','image/png']);
create policy "admin adds product photos" on storage.objects for insert to authenticated with check (bucket_id = 'products' and (select public.is_admin()));
create policy "admin sees product photos" on storage.objects for select to authenticated using (bucket_id = 'products' and (select public.is_admin()));
create policy "admin removes product photos" on storage.objects for delete to authenticated using (bucket_id = 'products' and (select public.is_admin()));

create table public.site_requests (id bigint primary key, sent_at timestamptz not null default now(), kind text not null, ref text not null default '');
alter table public.site_requests enable row level security;
revoke all on public.site_requests from anon, authenticated;
create policy "admin only" on public.site_requests for select to authenticated using ((select public.is_admin()));

create function public.start_site_check() returns void language plpgsql security definer set search_path = '' as $$
declare u text := rtrim((select value from public.settings where key = 'site_url'), '/'); r record;
begin
  if not (public.is_admin() or (auth.uid() is null and session_user in ('postgres','supabase_admin'))) then raise exception 'not allowed'; end if;
  if u !~ '^https://[a-z0-9.-]+$' then raise exception 'Set your website address in Settings first.'; end if;
  if exists (select 1 from public.site_requests where sent_at > now() - interval '30 seconds') then return; end if;
  delete from public.site_requests;
  insert into public.site_requests (id, kind) select net.http_get(url := u || '/', timeout_milliseconds := 8000), 'home';
  insert into public.site_requests (id, kind) select net.http_get(url := u || '/robots.txt', timeout_milliseconds := 8000), 'robots';
  insert into public.site_requests (id, kind) select net.http_get(url := u || '/sitemap.xml', timeout_milliseconds := 8000), 'sitemap';
  insert into public.site_requests (id, kind) select net.http_get(url := u || '/build.json', timeout_milliseconds := 8000), 'build';
  insert into public.site_requests (id, kind) select net.http_get(url := u || '/dashboard', timeout_milliseconds := 8000), 'dashboard';
  for r in select x from unnest(array['OAI-SearchBot','Claude-SearchBot','PerplexityBot','Googlebot','bingbot']) x loop
    insert into public.site_requests (id, kind, ref) select net.http_get(url := u || '/', headers := jsonb_build_object('User-Agent', 'Mozilla/5.0 (compatible; ' || r.x || '/1.0)'), timeout_milliseconds := 8000), 'bot', r.x;
  end loop;
  for r in select id from public.products where status in ('soon','live') order by sort limit 60 loop
    insert into public.site_requests (id, kind, ref) select net.http_get(url := u || '/products/' || r.id, timeout_milliseconds := 8000), 'product', r.id;
  end loop;
end $$;

create function public.finish_site_check() returns json language plpgsql security definer set search_path = '' as $$
declare o jsonb := '[]'; m text; b jsonb; t text; n int; waiting int; done record;
begin
  if not (public.is_admin() or (auth.uid() is null and session_user in ('postgres','supabase_admin'))) then raise exception 'not allowed'; end if;
  if not exists (select 1 from public.site_requests) then return json_build_object('status','none'); end if;
  select count(*) into waiting from public.site_requests q left join net._http_response x on x.id = q.id where x.id is null;
  if waiting > 0 and (select min(sent_at) from public.site_requests) > now() - interval '60 seconds' then return json_build_object('status','waiting','left',waiting); end if;

  create temp table pg_temp.r on commit drop as select q.kind, q.ref, coalesce(x.status_code,0) code, coalesce(x.content,'') body, coalesce(x.headers,'{}'::jsonb) h from public.site_requests q left join net._http_response x on x.id = q.id;

  o := o || jsonb_build_object('name','The home page opens','ok',(select code = 200 from pg_temp.r where kind='home'),'detail','');
  select string_agg(p.name, ', ') into m from pg_temp.r r join public.products p on p.id = r.ref where r.kind='product' and r.code <> 200;
  o := o || jsonb_build_object('name','Every product page opens','ok',m is null,'detail',coalesce('Not opening: ' || m,''));
  select string_agg(p.name, ', ') into m from pg_temp.r r join public.products p on p.id = r.ref where r.kind='product' and r.code = 200 and not (r.body like '%<h1>' || replace(replace(p.name,'&','&amp;'),'<','&lt;') || '</h1>%' and (p.status <> 'live' or r.body like '%"price": "' || p.price || '"%'));
  o := o || jsonb_build_object('name','Names and prices can be read without JavaScript','ok',m is null and exists (select 1 from pg_temp.r where kind='product' and code=200),'detail',coalesce('Check: ' || m,''));
  begin select body::jsonb into b from pg_temp.r where kind='build' and code=200; exception when others then b := null; end;
  select string_agg(p.name, ', ') into m from public.products p where p.status in ('soon','live') and (b->'products'->>p.id) is distinct from public.product_print(p);
  if m is null then select string_agg(k, ', ') into m from jsonb_object_keys(coalesce(b->'products','{}')) k where not exists (select 1 from public.products p where p.id = k and p.status in ('soon','live')); end if;
  if m is null and b is not null and (b->'settings') is distinct from (select jsonb_object_agg(key, value) from public.settings where is_public) then m := 'your settings'; end if;
  o := o || jsonb_build_object('name','The website files match your products','ok',b is not null and m is null,'detail',case when b is null then 'Upload the newest website files.' when m is not null then 'Changed since your last upload: ' || m else '' end);
  select body into t from pg_temp.r where kind='sitemap' and code=200;
  select count(*) into n from public.products p where p.status in ('soon','live') and coalesce(t,'') not like '%/products/' || p.id || '<%';
  o := o || jsonb_build_object('name','The sitemap lists every product','ok',t is not null and n = 0,'detail',case when t is null then 'No sitemap found.' when n > 0 then n || ' missing.' else '' end);
  select body into t from pg_temp.r where kind='robots' and code=200;
  o := o || jsonb_build_object('name','Search engines and AI are allowed in','ok',t is not null and t !~* '(^|\n)disallow:\s*/\s*(\n|$)' and t ~* 'sitemap:','detail','');
  select string_agg(ref, ', ') into m from pg_temp.r where kind='bot' and code <> 200;
  o := o || jsonb_build_object('name','No search or AI bot is blocked','ok',m is null,'detail',coalesce('Blocked: ' || m,''));
  select count(*) into n from pg_temp.r where kind in ('home','product') and code=200 and not (body ~ '<title>[^<]{10,}' and body ~ '<meta name="description" content="[^"]{30,}' and body ~ '<link rel="canonical" href="https://');
  o := o || jsonb_build_object('name','Pages have a title, a description and one address','ok',n = 0 and exists (select 1 from pg_temp.r where kind='home' and code=200),'detail',case when n > 0 then n || ' pages need fixing.' else '' end);
  select string_agg(p.name, ', ') into m from pg_temp.r r join public.products p on p.id = r.ref where r.kind='product' and r.code=200 and not (r.body like '%"BreadcrumbList"%' and (p.status <> 'live' or r.body like '%"@type": "Product"%'));
  o := o || jsonb_build_object('name','Product facts are marked up for Google','ok',m is null and exists (select 1 from pg_temp.r where kind='product' and code=200),'detail',coalesce('Check: ' || m,''));
  o := o || jsonb_build_object('name','This dashboard is hidden from search','ok',(select coalesce(h->>'x-robots-tag', h->>'X-Robots-Tag','') ilike '%noindex%' or body like '%name="robots" content="noindex"%' from pg_temp.r where kind='dashboard'),'detail','');

  select count(*) filter (where (x->>'ok')::boolean) a, count(*) c into done from jsonb_array_elements(o) x;
  insert into public.site_checks (passed, total, results) values (done.a, done.c, o);
  delete from public.site_checks where checked_at < now() - interval '180 days';
  delete from public.site_requests; drop table pg_temp.r;
  return json_build_object('status','done','passed',done.a,'total',done.c);
end $$;
revoke all on function public.start_site_check(), public.finish_site_check() from public, anon, authenticated;
grant execute on function public.start_site_check(), public.finish_site_check() to authenticated;

-- times are UTC: 02:20 UTC is 7:50 in the morning in India
select cron.schedule('website-check-start', '20 2 * * *', 'select public.start_site_check()');
select cron.schedule('website-check-finish', '23 2 * * *', 'select public.finish_site_check()');
select cron.schedule('staff-rounds', '30 2,5,8,11,14 * * *', 'select public.run_staff()');
select cron.schedule('job-log-cleanup', '0 1 * * 0', $$delete from cron.job_run_details where end_time < now() - interval '7 days'$$);
