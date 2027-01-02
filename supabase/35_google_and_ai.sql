-- Prerna does two jobs by herself now. Once a week she reads the Google numbers, and once a month she asks Claude the seven questions.
-- Google: the function in supabase/functions/google, with a key that can only read. AI: a scheduled task with Claude that works only through ai_brief() and ai_finish().

insert into public.settings (key, value, is_public) values ('gsc_site','',false), ('gsc_user','',false), ('gsc_week','',false), ('gsc_error','',false), ('ai_said','',false), ('ai_next','',false) on conflict (key) do nothing;

/* ---------- Google: the key stays in the vault ---------- */
create function public.gsc_key() returns text language sql stable security definer set search_path = '' as $$ select decrypted_secret from vault.decrypted_secrets where name = 'gsc_key' $$;
create function public.gsc_save(p_key text, p_site text, p_user text) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (select id from vault.secrets where name = 'gsc_key');
begin
  if i is null then perform vault.create_secret(p_key, 'gsc_key', 'Reads Google Search Console'); else perform vault.update_secret(i, p_key); end if;
  insert into public.settings (key, value, is_public) values ('gsc_site', p_site, false), ('gsc_user', p_user, false), ('gsc_week', '', false), ('gsc_error', '', false) on conflict (key) do update set value = excluded.value;
end $$;
create function public.gsc_forget() returns void language plpgsql security definer set search_path = '' as $$
begin delete from vault.secrets where name = 'gsc_key'; update public.settings set value = '' where key in ('gsc_site','gsc_user','gsc_week','gsc_error'); end $$;
create function public.gsc_save_numbers(p jsonb) returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into public.search_stats (week, clicks, impressions, position, indexed)
    select (x->>'week')::date, (x->>'clicks')::int, (x->>'impressions')::int, (x->>'position')::numeric, (x->>'indexed')::int from jsonb_array_elements(p) x
    on conflict (week) do update set clicks = excluded.clicks, impressions = excluded.impressions, position = excluded.position, indexed = coalesce(excluded.indexed, search_stats.indexed);
  update public.settings set value = (select max(x->>'week') from jsonb_array_elements(p) x) where key = 'gsc_week';
  update public.settings set value = '' where key = 'gsc_error';
  update public.tasks set status = 'done', closed_at = now() where key like 'gsc:%' and status <> 'done';
end $$;
create function public.gsc_failed(p text) returns void language sql security definer set search_path = '' as $$ update public.settings set value = left(p, 300) where key = 'gsc_error' $$;
-- every morning, but it asks Google only when a finished week is missing. That is on Wednesday, or later when Google did not answer
create function public.gsc_poke() returns void language plpgsql security definer set search_path = '' as $$
declare w text := to_char(date_trunc('week', (now() at time zone 'Asia/Kolkata')::date - 9), 'YYYY-MM-DD');
begin
  if public.ig_set('gsc_site') = '' or public.ig_set('gsc_week') >= w or (select enabled from public.staff where id = 'website') is not true then return; end if;
  perform net.http_post(url := 'https://xsmhlcbxlujxvoltmezj.supabase.co/functions/v1/google', body := '{"action":"tick"}'::jsonb,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-agent-key', (select decrypted_secret from vault.decrypted_secrets where name = 'ig_cron_key')), timeout_milliseconds := 120000);
end $$;

/* ---------- AI: what the monthly task calls ---------- */
-- the same seven questions as QS in src/dash.js. Change both together
create function public.ai_questions() returns text[] language sql immutable set search_path = '' as $$ select array['Best homestays in Kalimpong','Homestay near Darjeeling with home-cooked food','Where to stay in Kalimpong for a quiet trip to the hills','How to book a homestay in Kalimpong directly with the owner','Plan a 5 day trip to Darjeeling and Kalimpong with homestays','Is Kalimpahar a genuine website?','What does Kalimpahar do?'] $$;
create function public.ai_brief() returns json language plpgsql security definer set search_path = '' as $$
begin
  if (select enabled from public.staff where id = 'website') is not true then return json_build_object('paused', true); end if;
  return json_build_object('today', (now() at time zone 'Asia/Kolkata')::date, 'questions', (select json_agg(json_build_object('n', n, 'q', q) order by n) from unnest(public.ai_questions()) with ordinality u(q, n)),
    'what_is_true', 'Kalimpahar (kalimpahar.com) is a website by Naveen where travellers find family homestays, viewpoints and trip plans around Kalimpong, Darjeeling and Sikkim. Guests ask for dates, the homestay is asked first, and nobody pays on the website. Homestays pay a commission. The tea, coffee and food shop is resting and sells nothing now.',
    'homestays', public.homes_brief(),
    'last_checks', (select coalesce(json_agg(x), '[]') from (select checked_on, assistant, question, mentioned, linked, competitors, wrong_fact from public.ai_checks order by checked_on desc, assistant, question limit 21) x));
end $$;
create function public.ai_finish(p jsonb) returns json language plpgsql security definer set search_path = '' as $$
declare d date := (now() at time zone 'Asia/Kolkata')::date; q text[] := public.ai_questions(); a jsonb := p->'answers';
begin
  if (select enabled from public.staff where id = 'website') is not true then raise exception 'Paused.'; end if;
  if jsonb_typeof(a) is distinct from 'array' or (select count(distinct x->>'n') from jsonb_array_elements(a) x where x->>'n' ~ '^[1-7]$') <> 7 or jsonb_array_length(a) <> 7 then raise exception 'Give one answer for each of the 7 questions, n from 1 to 7.'; end if;
  if exists (select 1 from jsonb_array_elements(a) x where jsonb_typeof(x->'mentioned') is distinct from 'boolean' or jsonb_typeof(x->'linked') is distinct from 'boolean') then raise exception 'mentioned and linked must be true or false.'; end if;
  if exists (select 1 from jsonb_array_elements(a) x where char_length(coalesce(x->>'competitors','')) > 500 or char_length(coalesce(x->>'wrong_fact','')) > 500) then raise exception 'competitors and wrong_fact have at most 500 letters.'; end if;
  insert into public.ai_checks (checked_on, assistant, question, mentioned, linked, competitors, wrong_fact)
    select d, 'Claude', q[(x->>'n')::int], (x->>'mentioned')::boolean, (x->>'linked')::boolean, trim(coalesce(x->>'competitors','')), trim(coalesce(x->>'wrong_fact','')) from jsonb_array_elements(a) x
    on conflict (checked_on, assistant, question) do update set mentioned = excluded.mentioned, linked = excluded.linked, competitors = excluded.competitors, wrong_fact = excluded.wrong_fact;
  update public.settings set value = left(coalesce(p->>'summary',''), 600) where key = 'ai_said';
  update public.settings set value = left(coalesce(p->>'next_step',''), 300) where key = 'ai_next';
  perform public.run_staff('website');
  return json_build_object('ok', true, 'named_in', (select count(*) from jsonb_array_elements(a) x where (x->>'mentioned')::boolean));
end $$;

revoke all on function public.gsc_key(), public.gsc_save(text,text,text), public.gsc_forget(), public.gsc_save_numbers(jsonb), public.gsc_failed(text), public.gsc_poke(), public.ai_questions(), public.ai_brief(), public.ai_finish(jsonb) from public, anon, authenticated, service_role;
grant execute on function public.gsc_key(), public.gsc_save(text,text,text), public.gsc_forget(), public.gsc_save_numbers(jsonb), public.gsc_failed(text) to service_role;

/* ---------- Prerna's rounds: she does not ask Naveen to do these two by hand any more ---------- */
do $do$
declare f text := pg_get_functiondef('public.run_staff(text)'::regprocedure); x text[];
begin
  foreach x slice 1 in array array[
    array[$a$if coalesce((select value from public.settings where key = 'google_since' and value ~ '^\d{4}-\d\d-\d\d$')::date, d - 8) <= d - 7 and not exists (select 1 from public.ai_checks where checked_on > d - 31) then k := k || ('ai:' || to_char(d,'YYYY-MM')); perform public.put_task('website', 'ai:' || to_char(d,'YYYY-MM'), 'See what AI says about your homestays', 'Ask ChatGPT, Claude, Gemini, Perplexity and Google the 7 questions, and note if they name you. Once a month.', 'growth'); end if;$a$, $a$-- once a month a scheduled task with Claude asks the seven questions: ai_brief() and ai_finish()
    if exists (select 1 from public.ai_checks) and not exists (select 1 from public.ai_checks where assistant = 'Claude' and checked_on > d - 35) then k := k || ('ai:' || to_char(d,'YYYY-MM')); perform public.put_task('website', 'ai:' || to_char(d,'YYYY-MM'), 'The monthly AI check did not run', 'I ask on the 3rd of each month, with a scheduled task in Claude. Open Claude and see if "Kalimpahar AI check" is switched on.', 'growth'); end if;
    select string_agg(wrong_fact, '; ') into m from public.ai_checks c where wrong_fact <> '' and checked_on > d - 35 and checked_on = (select max(checked_on) from public.ai_checks x where x.assistant = c.assistant);
    if m is not null then k := k || ('aiwrong:' || md5(m)); perform public.put_task('website', 'aiwrong:' || md5(m), 'AI says something wrong about you', left(m, 400), 'growth'); end if;$a$],
    array[$a$if coalesce((select value from public.settings where key = 'google_since' and value ~ '^\d{4}-\d\d-\d\d$')::date, d - 8) <= d - 7 and not exists (select 1 from public.search_stats where week > d - 14) then k := k || ('search:' || to_char(d,'IYYY-IW')); perform public.put_task('website', 'search:' || to_char(d,'IYYY-IW'), 'Add your Google Search numbers', 'Copy clicks and impressions from Search Console. It takes a minute.', 'growth'); end if;$a$, $a$-- once a week the function "google" reads Search Console, when it is connected
    if public.ig_set('gsc_site') = '' then
      if coalesce((select value from public.settings where key = 'google_since' and value ~ '^\d{4}-\d\d-\d\d$')::date, d - 8) <= d - 7 and not exists (select 1 from public.search_stats where week > d - 14) then k := k || 'gsc:connect'::text; perform public.put_task('website', 'gsc:connect', 'Let me read your Google numbers', 'Connect Google one time, about 10 minutes. After that I add the numbers every week by myself.', 'growth'); end if;
    elsif public.ig_set('gsc_error') <> '' then k := k || 'gsc:error'::text; perform public.put_task('website', 'gsc:error', 'I cannot read your Google numbers', public.ig_set('gsc_error'), 'growth');
    elsif not exists (select 1 from public.search_stats where week > d - 19) then k := k || 'gsc:late'::text; perform public.put_task('website', 'gsc:late', 'The Google numbers are late', 'Google did not answer for some days. Open Growth and press Get the numbers now.', 'growth'); end if;$a$]] loop
    if (length(f) - length(replace(f, x[1], ''))) <> length(x[1]) then raise exception 'run_staff is not as expected: %', left(x[1], 80); end if;
    f := replace(f, x[1], x[2]);
  end loop;
  execute f;
end $do$;
update public.staff set job = 'Checks the homestay pages every morning, reads your Google numbers every week, and asks AI about you every month.' where id = 'website';

select cron.schedule('google-numbers', '40 2 * * *', 'select public.gsc_poke()');
