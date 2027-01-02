-- The functions on the server work as "service_role". In this project a new table gives nobody any rights by itself, so each thing the server needs is named here.
-- Without these, "Give a log-in", "Stop" and "Let them log in" ended with an error. Only what the code reads or writes, nothing more.
grant select (id, name, owner_name, owner_phone) on public.stays to service_role;
grant select (user_id) on public.admins to service_role;
grant select (id, name, email, active, user_id), update (access, user_id) on public.team to service_role;
-- who in the team wrote a reply
grant select (mid), update (sent_by) on public.ig_messages to service_role;
grant select (wamid), update (sent_by) on public.wa_messages to service_role;
