-- The commission agreement with each homestay: when it was made, when it was signed, and photos or a PDF of the signed paper. Only Naveen sees it.
create table public.stay_agreements (
  id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  stay_id text unique references public.stays(id) on delete set null, -- empty for an owner who is not in the list yet
  homestay text not null check (char_length(homestay) between 2 and 120), owner_name text not null default '' check (char_length(owner_name) <= 80),
  phone text not null default '' check (char_length(phone) <= 20), address text not null default '' check (char_length(address) <= 300),
  pct numeric(4,1) check (pct between 0 and 50), days integer not null default 3 check (days between 0 and 60),
  made_on date, signed_on date, files text[] not null default '{}' check (cardinality(files) <= 8)
);
alter table public.stay_agreements enable row level security; revoke all on public.stay_agreements from anon, authenticated;
grant select, insert, update, delete on public.stay_agreements to authenticated;
create policy "admin only" on public.stay_agreements for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
-- signed papers go into the private store, in their own folder. Reading and removing is already for the admin only
create policy "admin adds signed agreements" on storage.objects for insert to authenticated with check (bucket_id = 'home-papers' and (storage.foldername(name))[1] = 'agreements' and (select public.is_admin()));
