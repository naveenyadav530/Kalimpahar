-- Each homestay gets its own page, with photos and words for the rooms, the house, the food and the surroundings.
-- photo_info says where a photo shows and what it shows: {"photo address": {"k": "food", "t": "Breakfast in the garden"}}
alter table public.stays add column photo_info jsonb not null default '{}', add column section_text jsonb not null default '{}',
  add constraint stays_photo_info_check check (jsonb_typeof(photo_info) = 'object' and char_length(photo_info::text) <= 12000),
  add constraint stays_section_text_check check (jsonb_typeof(section_text) = 'object' and char_length(section_text::text) <= 5000);
alter table public.stays drop constraint stays_photos_check, drop constraint stays_meals_check;
alter table public.stays add constraint stays_photos_check check (cardinality(photos) <= 24 and array_to_string(photos, ' ') ~ '^((https://[^ ]+|/img/[^ ]+)( |$))*$'),
  -- "food" means food is included, but which meals is not settled yet
  add constraint stays_meals_check check (meals <@ array['food','breakfast','lunch','snacks','dinner']);
grant select (photo_info, section_text) on public.stays to anon;

create or replace function public.stay_print(s public.stays) returns text language sql stable set search_path = '' as $$
  select md5(concat_ws('|', s.id, s.name, s.area, s.place, s.price_pp, s.meals::text, s.rooms, s.max_guests, s.short_text, s.description, s.wifi, s.road, s.getting_there, s.good_to_know, s.photos::text, s.visited_on, s.sort, s.photo_info::text, s.section_text::text)) $$;

create or replace function public.site_data() returns json language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'products', (select coalesce(json_agg(to_jsonb(p) - '{cost_price,supplier,private_notes,low_stock_at,created_at}'::text[] order by p.sort, p.id), '[]') from public.products p where p.status in ('soon','live')),
    'prints', (select coalesce(json_object_agg(p.id, public.product_print(p)), '{}') from public.products p where p.status in ('soon','live')),
    'stays', (select coalesce(json_agg(json_build_object('id', s.id, 'name', s.name, 'area', s.area, 'place', s.place, 'price_pp', s.price_pp, 'meals', s.meals, 'rooms', s.rooms, 'max_guests', s.max_guests, 'short_text', s.short_text, 'description', s.description, 'wifi', s.wifi, 'road', s.road, 'getting_there', s.getting_there, 'good_to_know', s.good_to_know, 'photos', s.photos, 'photo_info', s.photo_info, 'section_text', s.section_text, 'visited_on', s.visited_on, 'sort', s.sort, 'updated_at', s.updated_at) order by s.sort, s.name), '[]') from public.stays s where s.status = 'live' and public.stays_open()),
    'stay_prints', (select coalesce(json_object_agg(s.id, public.stay_print(s)), '{}') from public.stays s where s.status = 'live' and public.stays_open()),
    'settings', (select json_object_agg(key, value) from public.settings where is_public)) $$;
