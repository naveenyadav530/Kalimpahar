-- First: Supabase > Authentication > Users > Add user (your email and a password).
-- Then put that email below and run this.
insert into public.admins (user_id)
select id from auth.users where email = 'YOUR_EMAIL_HERE';
