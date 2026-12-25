-- Instagram, part two: a story after each post, answers to comments, and a message menu like the one on WhatsApp.
-- Three switches, all off until you turn them on: ig_story, ig_reply, and ig_dm (off, test or on).
insert into public.settings (key, value, is_public) values ('ig_story','off',false), ('ig_reply','off',false), ('ig_dm','off',false), ('ig_testers','',false),
  ('ig_verify', encode(extensions.gen_random_bytes(16), 'hex'), false) on conflict (key) do nothing;

/* ---------- stories ---------- */
alter table public.ig_posts add column story text not null default '' check (story in ('','posting','posted','by_hand','failed')), add column story_at timestamptz, add column story_media text, add column story_error text not null default '';
-- the next post that has no story yet. It is marked first, so it can never go up twice.
create function public.ig_story_next() returns json language plpgsql security definer set search_path = '' as $$
declare r public.ig_posts;
begin
  update public.ig_posts set story = 'failed', story_error = 'It stopped before reaching Instagram. Share it from the Instagram app instead.' where story = 'posting' and story_at < now() - interval '20 minutes';
  if public.ig_set('ig_story') <> 'on' or public.ig_set('ig_on') <> 'on' or public.ig_set('ig_id') = '' then return null; end if;
  update public.ig_posts set story = 'posting', story_at = now() where id = (select id from public.ig_posts where status = 'posted' and story = '' and media_id is not null and posted_at > now() - interval '20 hours' order by posted_at limit 1 for update skip locked) returning * into r;
  if r.id is null then return null; end if;
  return json_build_object('id', r.id, 'kind', r.kind, 'goal', r.goal, 'image_url', r.image_url, 'video_url', r.video_url, 'posted_at', r.posted_at);
end $$;
create function public.ig_story_done(p_id uuid, p_state text, p_media text, p_error text) returns void language sql security definer set search_path = '' as $$
  update public.ig_posts set story = p_state, story_at = now(), story_media = nullif(p_media,''), story_error = left(p_error,300) where id = p_id and story = 'posting' $$;

/* ---------- comments ---------- */
create table public.ig_answers (
  id text primary key check (id ~ '^[a-z0-9-]{2,30}$'), title text not null check (char_length(title) between 1 and 60), words text[] not null default '{}' check (cardinality(words) <= 40),
  reply text not null check (char_length(reply) between 2 and 300), enabled boolean not null default true, until_sale boolean not null default false, sort int not null default 100);
insert into public.ig_answers (id, title, words, reply, until_sale, sort) values
  ('price','Price','{price,prices,pricing,cost,costs,mrp,"how much is","how much for","the rate","ka rate","rate kya","rate please","kitne ka","kitna ka","kitne ki",daam}','Prices aren''t fixed yet. Pre-book with nothing to pay now, and we''ll send you the price first. Link in bio.',true,10),
  ('delivery','Delivery','{delivery,deliver,delivering,shipping,ship,courier}','We''re not delivering yet. We plan to start with Gurugram and Delhi.',true,20),
  ('buy','Wants to buy','{buy,order,purchase,prebook,"pre book",preorder,"pre order",booking,"want this","want one","need this","need one","where can i get","how can i get","how to get",available,kharidna,chahiye,"lena hai",mangwana}','Thank you! Pre-booking is open, with nothing to pay now. The link is in our bio.',true,30),
  ('praise','Kind words','{nice,lovely,beautiful,love,loved,amazing,awesome,great,good,wow,superb,super,cute,congrats,congratulations,mast,badhiya,sundar,"all the best",excellent,fantastic,cool}','Thank you! So glad you like it.',false,40);

alter table public.ig_media add column comments_seen int;
alter table public.ig_comments add column parent_id text, add column reply text not null default '' check (char_length(reply) <= 340), add column reply_by text not null default '' check (reply_by in ('','auto','claude','you')),
  add column reply_at timestamptz, add column reply_lease timestamptz, add column reply_media text, add column reply_error text not null default '';

-- picks one of the fixed answers, or nothing. Anything unclear, negative or about health is left for Claude or Naveen.
create function public.ig_answer_for(p text) returns text language plpgsql stable security definer set search_path = '' as $$
declare b text := regexp_replace(coalesce(p,''), '[@#][^[:space:]]+', ' ', 'g'); t text := ' ' || trim(regexp_replace(lower(b), '[^[:alnum:]]+', ' ', 'g')) || ' '; n int; r public.ig_answers; sale boolean := exists (select 1 from public.products where status = 'live');
begin
  if trim(t) = '' then -- only emojis
    if b ~ '[❤♥😍🔥👏🙌👍💚😊🤩💯☕🍵🥰]' and b !~ '[👎😡🤮🤢💩😠🤬]' then select a.id into r.id from public.ig_answers a where a.id = 'praise' and a.enabled; return r.id; end if;
    return null; end if;
  n := cardinality(string_to_array(trim(t), ' '));
  if n > 18 or char_length(b) > 160 then return null; end if;
  if t ~ '\m(not|no|never|dont|don|cant|won|isnt|nahi|nahin|mat|bad|worst|fake|fraud|scam|cheat\w*|refund|complain\w*|problem|damaged|expired|overpriced|expensive|costly|mehnga|mehenga|bakwas|ghatiya|sick|insect\w*|but|why|copy|copied|hate|waste|allerg\w*|pregnan\w*|doctor|medicine|sugar|diabet\w*|weight|health\w*|safe|wholesale|bulk|collab\w*)\M' then return null; end if;
  for r in select * from public.ig_answers a where a.enabled and not (a.until_sale and sale) order by a.sort loop
    if r.id = 'praise' and (n > 6 or p like '%?%' or t ~ '\m(maybe|should|could|would|bigger|smaller|change|add|more|less|better|font|label|colou?r|how|what|when|where|which|who|if)\M') then continue; end if;
    if exists (select 1 from unnest(r.words) z where z ~ '\S' and position(' ' || lower(trim(z)) || ' ' in t) > 0) or (r.id = 'price' and n <= 4 and t like '% how much %') then return r.id; end if;
  end loop;
  return null;
end $$;

-- the same word rules as posts, plus no outside links, for every reply that is not one of the fixed ones
create function public.ig_reply_problem(t text) returns text language plpgsql stable security definer set search_path = '' as $$
begin
  if char_length(trim(coalesce(t,''))) not between 2 and 300 then return 'A reply needs 2 to 300 letters.'; end if;
  if regexp_replace(lower(t), 'kalimpahar\.com[a-z0-9/?=_-]*', '', 'g') ~ '(https?:|www\.|\.com|\.in\M|\.net|\.org|wa\.me|bit\.ly)' then return 'Only kalimpahar.com links are allowed in a reply.'; end if;
  if t ~ '\d{8,}' then return 'No phone numbers in a reply.'; end if;
  return public.ig_problem(jsonb_populate_record(null::public.ig_posts, jsonb_build_object('kind','reel','caption',t,'alt','','design','{}'::jsonb,'plan','{}'::jsonb)));
end $$;

create function public.ig_seen() returns jsonb language sql stable security definer set search_path = '' as $$ select coalesce(jsonb_object_agg(media_id, comments_seen) filter (where comments_seen is not null), '{}') from public.ig_media $$;
create function public.ig_save_comments(p jsonb) returns int language plpgsql security definer set search_path = '' as $$
declare m jsonb; c jsonb; a text; w text; k int := 0; got text; me text := lower(public.ig_set('ig_user'));
begin
  for m in select * from jsonb_array_elements(coalesce(p->'media','[]')) loop
    insert into public.ig_media as x (media_id, post_id, kind, caption, permalink, thumb_url, posted_at, comments_seen)
      values (m->>'id', (select id from public.ig_posts where media_id = m->>'id'), case when m->>'type' = 'REELS' then 'reel' else 'picture' end, left(coalesce(m->>'caption',''),2200), coalesce(m->>'permalink',''), coalesce(m->>'thumb',''), (m->>'at')::timestamptz, (m->>'count')::int)
      on conflict (media_id) do update set comments_seen = excluded.comments_seen;
    for c in select * from jsonb_array_elements(coalesce(m->'list','[]')) loop
      if lower(coalesce(c->>'username','')) = me then continue; end if;
      insert into public.ig_comments (id, media_id, username, body, at, parent_id) values (c->>'id', m->>'id', left(coalesce(c->>'username',''),60), left(coalesce(c->>'text',''),1000), (c->>'timestamp')::timestamptz, c->>'parent') on conflict (id) do nothing returning id into got;
      if coalesce((c->>'answered')::boolean, false) then -- someone at Kalimpahar has already replied under it
        update public.ig_comments set done = true, reply_at = coalesce(reply_at, now()), reply_by = case when reply_by = '' then 'you' else reply_by end, reply_error = '', kind = case when kind = '' then 'other' else kind end where id = c->>'id' and (reply_at is null or reply_error <> '');
        continue; end if;
      if got is null then continue; end if;
      k := k + 1; w := null;
      -- a fixed answer only for a fresh comment written straight under the post, and never many times to one person
      if public.ig_set('ig_reply') = 'on' and c->>'parent' is null and coalesce(c->>'username','') <> '' and (c->>'timestamp')::timestamptz > now() - interval '2 days'
        and (select count(*) from public.ig_comments where username = c->>'username' and reply_by = 'auto' and at > now() - interval '1 day') < 3
        and (select count(*) from public.ig_comments where reply_by = 'auto' and coalesce(reply_at, now()) > now() - interval '1 day') < 60 then
        a := public.ig_answer_for(c->>'text'); select reply into w from public.ig_answers where id = a; end if;
      if w is not null then update public.ig_comments set reply = '@' || username || ' ' || w, reply_by = 'auto', reply_idea = w, kind = case when a = 'praise' then 'praise' else 'question' end where id = got; end if;
    end loop;
  end loop;
  return k;
end $$;
create function public.ig_reply_next() returns json language plpgsql security definer set search_path = '' as $$ -- marked before sending, so nobody is answered twice
declare r public.ig_comments;
begin
  update public.ig_comments set reply_error = 'It stopped before reaching Instagram.', done = false where reply_lease < now() - interval '30 minutes' and reply_at is null and reply_error = '';
  if public.ig_set('ig_reply') <> 'on' or public.ig_set('ig_on') <> 'on' then return null; end if;
  update public.ig_comments set reply_lease = now() where id = (select id from public.ig_comments where reply <> '' and reply_at is null and reply_lease is null and reply_error = '' and at > now() - interval '7 days' order by at limit 1 for update skip locked) returning * into r;
  if r.id is null then return null; end if; return json_build_object('id', r.id, 'to', coalesce(r.parent_id, r.id), 'reply', r.reply);
end $$;
create function public.ig_replied(p_id text, p_media text, p_error text) returns void language sql security definer set search_path = '' as $$
  update public.ig_comments set reply_at = case when p_error = '' then now() end, reply_media = nullif(p_media,''), reply_error = left(p_error,300), done = (p_error = ''), kind = case when p_error <> '' and kind not in ('question','complaint') then 'question' else kind end where id = p_id $$;
-- you approve or write an answer from the dashboard
create function public.ig_answer(p_id text, p_text text) returns void language plpgsql security definer set search_path = '' as $$
declare c public.ig_comments; m text := public.ig_reply_problem(p_text);
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  if m is not null then raise exception '%', m; end if;
  if public.ig_set('ig_reply') <> 'on' or public.ig_set('ig_on') <> 'on' then raise exception 'Turn on “Answer comments” first.'; end if;
  select * into c from public.ig_comments where id = p_id for update; if c.id is null then raise exception 'That comment was not found.'; end if;
  if c.reply_at is not null then raise exception 'That comment already has an answer.'; end if;
  if c.at < now() - interval '7 days' then raise exception 'That comment is over a week old. Answer it in the Instagram app.'; end if;
  update public.ig_comments set reply = '@' || c.username || ' ' || trim(p_text), reply_by = 'you', reply_error = '', reply_lease = null where id = p_id; perform public.ig_poke();
end $$;

/* ---------- messages: the same menu and words as WhatsApp ---------- */
alter table public.wa_replies add column insta text not null default '' check (char_length(insta) <= 900); -- other words for Instagram, or empty to use the same ones
grant update (insta) on public.wa_replies to authenticated;
update public.wa_replies set insta = E'Our prices are not fixed yet. If you pre-book, we send you the price on WhatsApp first, and then you decide. Pre-bookers get a launch discount.\n\nhttps://kalimpahar.com/prebook?s=instagram' where id = 'price';
create table public.ig_chats (igsid text primary key check (igsid ~ '^[0-9]{5,30}$'), username text not null default '', name text not null default '', last_in timestamptz, last_at timestamptz not null default now(), needs_you boolean not null default false, quiet_until timestamptz, opted_out boolean not null default false);
create table public.ig_messages (id bigint generated always as identity primary key, mid text unique, igsid text not null references public.ig_chats(igsid) on delete cascade, direction text not null check (direction in ('in','auto','me')), body text not null check (char_length(body) <= 2000), reply_id text, error text, created_at timestamptz not null default now());
create index ig_messages_who on public.ig_messages (igsid, created_at desc);
do $$ declare t text; begin
  foreach t in array array['ig_answers','ig_chats','ig_messages'] loop
    execute format('alter table public.%I enable row level security', t); execute format('revoke all on public.%I from anon, authenticated', t); execute format('grant select on public.%I to authenticated', t);
    execute format('create policy "admin only" on public.%I for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()))', t); end loop; end $$;
grant update (words, reply, enabled, until_sale) on public.ig_answers to authenticated;
grant update (needs_you) on public.ig_chats to authenticated; grant delete on public.ig_chats to authenticated;

create function public.ig_verify_ok(p text) returns boolean language sql stable security definer set search_path = '' as $$ select char_length(coalesce(p,'')) = 32 and extensions.digest(p, 'sha256') = extensions.digest(public.ig_set('ig_verify'), 'sha256') $$;
create function public.ig_chat_known(p_igsid text) returns boolean language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.ig_chats where igsid = p_igsid and username <> '') $$;
-- saves a message once and says what to answer, or nothing for "leave it to Naveen"
create function public.ig_dm_in(p_mid text, p_igsid text, p_username text, p_name text, p_body text, p_story boolean) returns json language plpgsql security definer set search_path = '' as $$
declare c public.ig_chats; r public.wa_replies; t text; got bigint; say text; k bigint; mode text := public.ig_set('ig_dm');
begin
  insert into public.ig_chats as x (igsid, username, name, last_in, last_at) values (p_igsid, left(coalesce(p_username,''),60), left(coalesce(p_name,''),80), now(), now())
    on conflict (igsid) do update set username = case when excluded.username <> '' then excluded.username else x.username end, name = case when excluded.name <> '' then excluded.name else x.name end, last_in = now(), last_at = now() returning * into c;
  insert into public.ig_messages (mid, igsid, direction, body) values (p_mid, p_igsid, 'in', left(coalesce(nullif(p_body,''),'(empty)'),2000)) on conflict (mid) do nothing returning id into got;
  if got is null then return null; end if;
  -- off, a stranger while testing, Naveen is already talking to them, or too many answers in an hour: stay quiet and flag it
  if mode not in ('test','on') or public.ig_set('ig_on') <> 'on' or (mode = 'test' and not (c.username <> '' and lower(c.username) = any(regexp_split_to_array(lower(public.ig_set('ig_testers')), '[^a-z0-9._]+')))) or c.quiet_until > now()
    or (select count(*) from public.ig_messages where igsid = p_igsid and direction = 'auto' and created_at > now() - interval '1 hour') >= 8 then
    update public.ig_chats set needs_you = true where igsid = p_igsid; return null; end if;
  t := ' ' || trim(regexp_replace(lower(coalesce(p_body,'')), '[^[:alnum:]]+', ' ', 'g')) || ' ';
  if t in (' stop ',' unsubscribe ') then update public.ig_chats set opted_out = true where igsid = p_igsid; select * into r from public.wa_replies where id = 'stop';
  elsif c.opted_out and t <> ' start ' then update public.ig_chats set needs_you = true where igsid = p_igsid; return null;
  else
    if c.opted_out then update public.ig_chats set opted_out = false where igsid = p_igsid; end if;
    select * into r from public.wa_replies w where w.enabled and w.id not in ('stop','handoff') and (t !~ '^ [1-9] $' or trim(t) = any(w.words)) and exists (select 1 from unnest(w.words) z where z ~ '\S' and (t ~ '^ [1-9] $' or z !~ '^[0-9]+$') and position(' ' || lower(trim(z)) || ' ' in t) > 0) order by w.sort limit 1;
    if r.id is null and p_story then update public.ig_chats set needs_you = true where igsid = p_igsid; return null; end if; -- a reply to a story with no question in it is for Naveen
    if r.id is null and not exists (select 1 from public.ig_messages where igsid = p_igsid and direction in ('auto','me') and created_at > now() - interval '24 hours') then select * into r from public.wa_replies where id = 'welcome' and enabled; if r.id is not null then update public.ig_chats set needs_you = true where igsid = p_igsid; end if; end if;
    if r.id is null then if c.needs_you then return null; end if; select * into r from public.wa_replies where id = 'handoff' and enabled; update public.ig_chats set needs_you = true where igsid = p_igsid; end if;
  end if;
  if r.id is null then return null; end if;
  if r.to_owner then update public.ig_chats set needs_you = true, quiet_until = case when r.id = 'owner' then now() + interval '12 hours' else quiet_until end where igsid = p_igsid; end if;
  say := left(case when r.insta <> '' then r.insta else replace(r.reply, 's=whatsapp', 's=instagram') end, 900);
  insert into public.ig_messages (igsid, direction, body, reply_id) values (p_igsid, 'auto', say, r.id) returning id into k; -- saved before sending, so its echo is not mistaken for you
  return json_build_object('k', k, 'reply', say, 'menu', r.id in ('welcome','handoff'));
end $$;
create function public.ig_dm_sent(p_k bigint, p_mid text, p_error text) returns void language plpgsql security definer set search_path = '' as $$
begin update public.ig_messages set mid = coalesce(nullif(p_mid,''), mid), error = nullif(left(p_error,300),'') where id = p_k; if p_error <> '' then update public.ig_chats set needs_you = true where igsid = (select igsid from public.ig_messages where id = p_k); end if; end $$;
-- a message you sent, from the Instagram app or the dashboard: automatic answers stay quiet for 12 hours
create function public.ig_dm_mine(p_mid text, p_igsid text, p_body text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.ig_messages where mid = p_mid or (igsid = p_igsid and direction = 'auto' and body = p_body and created_at > now() - interval '10 minutes')) then return; end if;
  insert into public.ig_chats (igsid) values (p_igsid) on conflict (igsid) do nothing;
  insert into public.ig_messages (mid, igsid, direction, body) values (p_mid, p_igsid, 'me', left(coalesce(nullif(p_body,''),'(sent something)'),2000)) on conflict (mid) do nothing;
  update public.ig_chats set last_at = now(), needs_you = false, quiet_until = now() + interval '12 hours' where igsid = p_igsid;
end $$;
create function public.ig_dm_open(p_igsid text) returns boolean language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.ig_chats where igsid = p_igsid and last_in > now() - interval '24 hours') $$;

/* ---------- small changes to the agent's own functions ---------- */
do $do$ declare d text; n text; begin
  -- Claude sees who asked, under which post, and what the fixed answers already say
  d := pg_get_functiondef('public.ig_brief(text)'::regprocedure);
  n := replace(d, $a$(select id, media_id, body, at from public.ig_comments where kind = '' order by at desc limit 60) x)$a$,
    $b$(select c.id, c.media_id, c.username, c.body, c.at, c.parent_id is not null as is_reply_in_thread, (select body from public.ig_comments o where o.id = c.parent_id) as thread_started_with, left(m.caption, 200) as under_post from public.ig_comments c join public.ig_media m using (media_id) where c.kind = '' and not c.done order by c.at desc limit 60) x), 'comment_replies', json_build_object('on', public.ig_set('ig_reply') = 'on', 'fixed_answers', (select json_agg(json_build_object('about', title, 'says', reply) order by sort) from public.ig_answers where enabled))$b$);
  if n = d then raise exception 'ig_brief was not changed'; end if; execute n;
  -- Claude's answers are checked by the same word rules, then sent by the posting function
  d := pg_get_functiondef('public.ig_agent_finish(jsonb)'::regprocedure);
  n := replace(d, $a$done = x->>'kind' in ('spam','other') where id = x->>'id'; end loop;$a$,
    $b$done = x->>'kind' in ('spam','other') where id = x->>'id';
    if coalesce(x->>'reply','') <> '' and x->>'kind' in ('question','praise','other') and public.ig_set('ig_reply') = 'on' then
      if public.ig_reply_problem(x->>'reply') is null then update public.ig_comments set reply = '@' || username || ' ' || trim(x->>'reply'), reply_by = 'claude', done = false where id = x->>'id' and reply = '' and reply_at is null and username <> '' and at > now() - interval '7 days';
      else update public.ig_comments set reply_idea = left(x->>'reply',500), kind = 'question', done = false where id = x->>'id' and reply_at is null; end if; end if; end loop;$b$);
  if n = d then raise exception 'ig_agent_finish was not changed'; end if; execute n;
  d := pg_get_functiondef('public.ig_tasks()'::regprocedure);
  n := replace(d, $a$where kind in ('question','complaint') and not done;$a$, $b$where kind in ('question','complaint') and not done and (reply = '' or reply_error <> '');$b$);
  n := replace(n, $a$    if exists (select 1 from public.ig_runs where finished_at is not null) and not exists$a$, $b$    select count(*) into a from public.ig_chats where needs_you; if a > 0 then k := k || 'ig:messages'::text; perform public.put_task('social','ig:messages', a || case when a = 1 then ' Instagram chat needs' else ' Instagram chats need' end || ' you','The automatic answer left these for you. Reply within 24 hours of their message.','instagram'); end if;
    if exists (select 1 from public.ig_runs where finished_at is not null) and not exists$b$);
  if n not like '%ig:messages%' or n not like '%reply_error <> ''''%' then raise exception 'ig_tasks was not changed'; end if; execute n;
end $do$;

do $$ declare f text; begin
  foreach f in array array['ig_story_next()','ig_story_done(uuid,text,text,text)','ig_answer_for(text)','ig_reply_problem(text)','ig_seen()','ig_save_comments(jsonb)','ig_reply_next()','ig_replied(text,text,text)','ig_answer(text,text)','ig_verify_ok(text)','ig_chat_known(text)','ig_dm_in(text,text,text,text,text,boolean)','ig_dm_sent(bigint,text,text)','ig_dm_mine(text,text,text)','ig_dm_open(text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated, service_role';
    if f not in ('ig_answer_for(text)','ig_reply_problem(text)','ig_answer(text,text)') then execute 'grant execute on function public.' || f || ' to service_role'; end if; end loop; end $$;
grant execute on function public.ig_answer(text,text) to authenticated;
