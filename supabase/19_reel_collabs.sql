-- Reels you make yourself: invite up to 3 collaborators, talk about a homestay, and keep the agent's hands off them.
alter table public.ig_posts add column collaborators text[] not null default '{}' check (array_to_string(collaborators, ',') ~ '^([a-z0-9._]{1,30}(,[a-z0-9._]{1,30}){0,2})?$');
grant insert (collaborators), update (collaborators) on public.ig_posts to authenticated;

do $do$
declare f text; r record;
begin
  for r in select * from (values
    -- the posting function is told whom to invite, and which moment of the reel to use as its cover
    ('public.ig_take_due()', $a$'trial', r.trial);$a$, $b$'trial', r.trial, 'collaborators', r.collaborators, 'cover_ms', case when r.plan->>'cover_ms' ~ '^\d{1,6}$' then r.plan->>'cover_ms' end);$b$),
    -- a homestay post may give the homestay's own price, and only that
    ('public.ig_problem(public.ig_posts)', $a$  if w ~ '(₹|\mrs\.?) ?\d' and not exists$a$, $b$  if p.topic = 'homestay' then
    if exists (select 1 from regexp_matches(w, '(?:₹|\mrs\.?) ?(\d[\d,]*)', 'g') x where not exists (select 1 from public.stays s where s.price_pp = replace(x[1], ',', '')::numeric)) then return 'The price must be the same as the homestay''s price in Stays.'; end if;
  elsif w ~ '(₹|\mrs\.?) ?\d' and not exists$b$),
    -- the ready answers are about tea, so questions under a homestay post wait for you
    ('public.ig_save_comments(jsonb)', $a$        a := public.ig_answer_for(c->>'text'); select reply$a$, $b$        a := public.ig_answer_for(c->>'text');
        if a <> 'praise' and exists (select 1 from public.ig_posts q where q.media_id = m->>'id' and q.topic = 'homestay') then update public.ig_comments set kind = 'question' where id = got; a := null; end if;
        select reply$b$),
    -- a story can be 60 seconds at most
    ('public.ig_story_next()', $a$and media_id is not null and posted_at$a$, $b$and media_id is not null and coalesce(plan->>'seconds','') !~ '^(6[1-9]|[7-9]\d|\d{3,})$' and posted_at$b$),
    ('public.ig_agent_save(jsonb)', $a$  if char_length(coalesce(p->>'why','')) < 5 then$a$, $b$  if o.made_by = 'you' then raise exception 'Naveen made this one himself. Leave it as it is.'; end if;
  if char_length(coalesce(p->>'why','')) < 5 then$b$)
  ) v(fn, a, b) loop
    f := pg_get_functiondef(r.fn::regprocedure);
    if position(r.a in f) = 0 then raise exception 'could not find the place in %', r.fn; end if;
    execute replace(f, r.a, r.b);
  end loop;
end $do$;
