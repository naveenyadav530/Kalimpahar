-- the name of the small file that proves to Google that Prerna's account belongs to the website. Only the function "google" writes it
create function public.gsc_proof(p text) returns void language sql security definer set search_path = '' as $$
  insert into public.settings (key, value, is_public) values ('gsc_file', left(p, 80), false) on conflict (key) do update set value = excluded.value, is_public = false $$;
revoke all on function public.gsc_proof(text) from public, anon, authenticated;
grant execute on function public.gsc_proof(text) to service_role;
