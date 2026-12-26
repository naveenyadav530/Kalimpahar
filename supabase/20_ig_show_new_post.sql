-- A new post shows under Results at once: the next visit reads the numbers instead of waiting up to three hours.
create or replace function public.ig_step(p_id uuid, p_container text, p_media text, p_link text, p_error text) returns void language plpgsql security definer set search_path to '' as $$
begin
  if p_error <> '' then update public.ig_posts set status = 'failed', error = left(p_error, 400) where id = p_id and status = 'posting';
  elsif p_media <> '' then
    update public.ig_posts set status = 'posted', posted_at = now(), media_id = p_media, permalink = coalesce(p_link,'') where id = p_id and status = 'posting';
    if found then update public.settings set value = '' where key = 'ig_synced'; end if;
  else update public.ig_posts set container_id = p_container where id = p_id and status = 'posting'; end if;
end $$;
