-- The "Check now" button: Supabase refuses a delete without a condition when it comes from the dashboard.
do $do$
declare f text; r record;
begin
  for r in select unnest(array['public.start_site_check()','public.finish_site_check()']) fn loop
    f := pg_get_functiondef(r.fn::regprocedure);
    if position('delete from public.site_requests;' in f) = 0 then raise exception 'could not find the place in %', r.fn; end if;
    execute replace(f, 'delete from public.site_requests;', 'delete from public.site_requests where id is not null;');
  end loop;
end $do$;
