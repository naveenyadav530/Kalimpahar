-- when the owner shared the driver's and homestay's details with a guest, from the dashboard, after confirming
alter table public.trip_requests add column shared_at timestamptz;
alter table public.stay_bookings add column shared_at timestamptz;
