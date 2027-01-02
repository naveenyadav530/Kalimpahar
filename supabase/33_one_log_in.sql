-- One log-in page for everyone, at admin.kalimpahar.com. A homestay owner can log in with their number, or with an email if they gave one.
-- Nobody checks that an email belongs to the owner. It is only a second name for the account, so never send anything private to it.
alter table public.stay_owners add column email text constraint stay_owners_email_check check (email = lower(email) and char_length(email) <= 254 and email ~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');
create unique index stay_owners_email on public.stay_owners (email);

-- tries to log in with an email, counted so that nobody can guess passwords. "who" and "acct" are scrambled, and rows go after an hour
create table public.login_tries (at timestamptz not null default now(), who text not null, acct text not null);
create index login_tries_at on public.login_tries (at);
alter table public.login_tries enable row level security; revoke all on public.login_tries from anon, authenticated;
create function public.login_try(p_who text, p_acct text, p_ok boolean default false) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if p_ok then delete from public.login_tries where acct = p_acct; return true; end if;
  perform pg_advisory_xact_lock(727402);
  delete from public.login_tries where at < now() - interval '1 hour';
  if (select count(*) from public.login_tries where acct = p_acct and at > now() - interval '15 minutes') >= 8
    or (select count(*) from public.login_tries where who = p_who and at > now() - interval '15 minutes') >= 20
    or (select count(*) from public.login_tries) >= 300 then return false; end if;
  insert into public.login_tries (who, acct) values (p_who, p_acct); return true;
end $$;

-- an owner sees and changes their own email. Nothing sent: only look. Empty: take it away
create function public.owner_email(p_email text default null) returns text language plpgsql security definer set search_path = '' as $$
declare o public.stay_owners := public.stay_owner(); e text := nullif(lower(trim(p_email)), '');
begin
  if o.id is null then raise exception 'not allowed'; end if;
  if p_email is null or e is not distinct from o.email then return o.email; end if;
  if e is not null and (char_length(e) > 254 or e !~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$') then raise exception 'Check the email address.'; end if;
  if not public.login_try('owner', 'change:' || o.id) then raise exception 'Too many tries. Wait a few minutes, then try again.'; end if;
  begin update public.stay_owners set email = e where id = o.id; exception when unique_violation then raise exception 'Another account already uses this email.'; end;
  return e;
end $$;
revoke all on function public.login_try(text, text, boolean), public.owner_email(text) from public, anon, authenticated;
grant execute on function public.login_try(text, text, boolean) to service_role;
grant execute on function public.owner_email(text) to authenticated;

-- the new address in the functions and messages that had the old one
do $do$
declare f text; x text[];
begin
  foreach x slice 1 in array array[
    array['owner_home()', $a$'phone', o.phone,$a$, $a$'phone', o.phone, 'email', o.email,$a$],
    array['run_staff(text)', $a$rtrim(coalesce((select value from public.settings where key = 'site_url'), ''), '/') || '/partner'$a$, $a$'https://admin.kalimpahar.com'$a$],
    array['start_site_check()', $a$select net.http_get(url := u || '/dashboard', timeout_milliseconds := 8000), 'dashboard';$a$, $a$select net.http_get(url := 'https://admin.kalimpahar.com/dashboard', timeout_milliseconds := 8000), 'dashboard';
  insert into public.site_requests (id, kind, ref) select net.http_get(url := 'https://admin.kalimpahar.com' || x, timeout_milliseconds := 8000), 'page', x from unnest(array['/login','/signup']) x;$a$],
    array['start_site_check()', $a$array['/plan','/viewpoints','/partner']$a$, $a$array['/plan','/viewpoints']$a$],
    array['finish_site_check()', $a$where kind='page' and code <> 200;$a$, $a$where kind='page' and (code <> 200 or ref = '/login' and body not like '%<h1>Log in</h1>%' or ref = '/signup' and body not like '%<h1>Sign up</h1>%');$a$],
    array['finish_site_check()', 'viewpoints and owner page open', 'viewpoints, log-in and sign-up open'],
    array['finish_site_check()', $a$ref <> '/partner'$a$, $a$ref not in ('/login','/signup')$a$]] loop
    f := pg_get_functiondef(('public.' || x[1])::regprocedure);
    if (length(f) - length(replace(f, x[2], ''))) <> length(x[2]) then raise exception '% is not as expected: %', x[1], x[2]; end if;
    execute replace(f, x[2], x[3]);
  end loop;
end $do$;
update public.wa_replies set reply = regexp_replace(reply, 'https://kalimpahar\.com/partner(\?s=\w+)?', 'https://admin.kalimpahar.com/signup', 'g'), insta = regexp_replace(insta, 'https://kalimpahar\.com/partner(\?s=\w+)?', 'https://admin.kalimpahar.com/signup', 'g') where reply || insta like '%kalimpahar.com/partner%';
update public.tasks set message = regexp_replace(message, 'https://kalimpahar\.com/partner(\?s=\w+)?', 'https://admin.kalimpahar.com/signup', 'g') where message like '%kalimpahar.com/partner%';
