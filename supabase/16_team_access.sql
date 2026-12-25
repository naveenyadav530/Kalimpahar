-- People who help Naveen: their own sign-in, the tasks he gives them, and the chats they may answer.
-- They cannot read any table. helper_home() hands them a short list with no prices, costs or totals in it, and the few things they may change each have one narrow function.
alter table public.team add column access boolean not null default false, add column user_id uuid unique references auth.users(id) on delete set null, add column seen_at timestamptz;
create table public.team_tasks (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
  team_id uuid not null references public.team(id) on delete cascade,
  title text not null check (char_length(title) between 1 and 160), detail text not null default '' check (char_length(detail) <= 2000), due_on date,
  done_at timestamptz, note text not null default '' check (char_length(note) <= 500));
create index team_tasks_person on public.team_tasks (team_id, done_at);
alter table public.team_tasks enable row level security;
revoke all on public.team_tasks from anon, authenticated; grant select, insert, update, delete on public.team_tasks to authenticated;
create policy "admin only" on public.team_tasks for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
-- who sent an answer, when it was not Naveen
alter table public.wa_messages add column sent_by text not null default '' check (char_length(sent_by) <= 80);
alter table public.ig_messages add column sent_by text not null default '' check (char_length(sent_by) <= 80);
alter table public.ig_comments add column sent_by text not null default '' check (char_length(sent_by) <= 80);

create function public.helper() returns public.team language sql stable security definer set search_path = '' as $$
  select t.* from public.team t where t.user_id = (select auth.uid()) and t.access and t.active limit 1 $$;
create function public.who_am_i() returns json language sql stable security definer set search_path = '' as $$
  select case when public.is_admin() then json_build_object('role', 'owner', 'name', '') else (select json_build_object('role', 'helper', 'name', h.name) from public.helper() h where h.id is not null) end $$;

create function public.helper_home(p_team uuid default null) returns json language plpgsql security definer set search_path = '' as $$
declare h public.team;
begin
  if p_team is not null then -- Naveen looking at what this person sees
    if not public.is_admin() then raise exception 'not allowed'; end if;
    select * into h from public.team where id = p_team;
  else h := public.helper(); update public.team set seen_at = now() where id = h.id; end if;
  if h.id is null then raise exception 'not allowed'; end if;
  return json_build_object('name', h.name, 'role', h.role,
    'tasks', coalesce((select json_agg(json_build_object('id', t.id, 'title', t.title, 'detail', t.detail, 'due_on', t.due_on, 'done_at', t.done_at, 'note', t.note) order by t.due_on nulls last, t.created_at)
      from public.team_tasks t where t.team_id = h.id and (t.done_at is null or t.done_at > now() - interval '7 days')), '[]'::json),
    'prebookings', coalesce((select json_agg(x order by x.at) from (select b.id, b.name, b.phone, b.updated_at as at,
        (select string_agg(q.value || ' × ' || coalesce(p.name, q.key), ', ' order by p.sort, q.key) from jsonb_each_text(b.items) q left join public.products p on p.id = q.key) as packs
      from public.prebookings b where b.status = 'new' order by b.updated_at limit 100) x), '[]'::json),
    'samples', coalesce((select json_agg(x order by x.at) from (select l.id, l.name, l.phone, coalesce(l.area, '') as area, l.code, l.created_at as at from public.leads l where l.status = 'new' order by l.created_at limit 100) x), '[]'::json),
    'wa', coalesce((select json_agg(x) from (select c.phone, c.name, c.last_in, c.last_at, c.needs_you, c.opted_out from public.wa_chats c where c.last_at > now() - interval '30 days' or c.needs_you order by c.last_at desc limit 100) x), '[]'::json),
    'wa_messages', coalesce((select json_agg(x) from (select m.id, m.phone, m.direction, m.body, m.error, m.sent_by, m.created_at from public.wa_messages m where m.created_at > now() - interval '30 days' order by m.id desc limit 600) x), '[]'::json),
    'ig', coalesce((select json_agg(x) from (select c.igsid, c.username, c.name, c.last_in, c.last_at, c.needs_you, c.opted_out from public.ig_chats c where c.last_at > now() - interval '30 days' or c.needs_you order by c.last_at desc limit 100) x), '[]'::json),
    'ig_messages', coalesce((select json_agg(x) from (select m.id, m.igsid, m.direction, m.body, m.error, m.sent_by, m.created_at from public.ig_messages m where m.created_at > now() - interval '30 days' order by m.id desc limit 600) x), '[]'::json),
    'comments', coalesce((select json_agg(x order by x.at) from (select c.id, c.username, c.body, c.at, c.kind, c.reply_idea, c.reply_error, m.permalink as link from public.ig_comments c left join public.ig_media m on m.media_id = c.media_id
      where not c.done and (c.reply = '' or c.reply_error <> '') and c.at > now() - interval '7 days' order by c.at limit 100) x), '[]'::json),
    'ready', coalesce((select json_agg(json_build_object('title', w.title, 'wa', w.reply, 'ig', case when w.insta <> '' then w.insta else replace(w.reply, 's=whatsapp', 's=instagram') end) order by w.sort) from public.wa_replies w where w.enabled and not w.to_owner and w.id not in ('welcome','stop','handoff')), '[]'::json));
end $$;

create function public.helper_task(p_id uuid, p_done boolean, p_note text default '') returns void language plpgsql security definer set search_path = '' as $$
declare h public.team := public.helper();
begin
  if h.id is null then raise exception 'not allowed'; end if;
  update public.team_tasks set done_at = case when p_done then now() end, note = left(trim(coalesce(p_note, '')), 500) where id = p_id and team_id = h.id;
  if not found then raise exception 'That task was not found.'; end if;
end $$;
-- one thing dealt with: a chat, a comment, a pre-booking they messaged, or a sample they gave
create function public.helper_done(p_what text, p_id text) returns void language plpgsql security definer set search_path = '' as $$
declare h public.team := public.helper();
begin
  if h.id is null then raise exception 'not allowed'; end if;
  if p_what = 'wa' then update public.wa_chats set needs_you = false where phone = p_id;
  elsif p_what = 'ig' then update public.ig_chats set needs_you = false where igsid = p_id; perform public.ig_tasks();
  elsif p_what = 'comment' then update public.ig_comments set done = true where id = p_id; perform public.ig_tasks();
  elsif p_what = 'prebook' then update public.prebookings set status = 'contacted' where id = p_id::uuid and status = 'new';
  elsif p_what = 'sample' then update public.leads set status = 'given' where id = p_id::uuid and status = 'new';
  else raise exception 'not allowed'; end if;
end $$;

-- the same as before, and a helper may now answer a comment too
create or replace function public.ig_answer(p_id text, p_text text) returns void language plpgsql security definer set search_path = '' as $$
declare c public.ig_comments; m text := public.ig_reply_problem(p_text); h public.team := public.helper();
begin
  if not public.is_admin() and h.id is null then raise exception 'not allowed'; end if;
  if m is not null then raise exception '%', m; end if;
  if public.ig_set('ig_reply') <> 'on' or public.ig_set('ig_on') <> 'on' then raise exception 'Turn on “Answer comments” first.'; end if;
  select * into c from public.ig_comments where id = p_id for update; if c.id is null then raise exception 'That comment was not found.'; end if;
  if c.reply_at is not null then raise exception 'That comment already has an answer.'; end if;
  if c.at < now() - interval '7 days' then raise exception 'That comment is over a week old. Answer it in the Instagram app.'; end if;
  update public.ig_comments set reply = '@' || c.username || ' ' || trim(p_text), reply_by = 'you', sent_by = case when public.is_admin() then '' else h.name end, reply_error = '', reply_lease = null where id = p_id; perform public.ig_poke();
end $$;

revoke all on function public.helper(), public.who_am_i(), public.helper_home(uuid), public.helper_task(uuid,boolean,text), public.helper_done(text,text) from public, anon, authenticated;
grant execute on function public.who_am_i(), public.helper_home(uuid), public.helper_task(uuid,boolean,text), public.helper_done(text,text) to authenticated;
