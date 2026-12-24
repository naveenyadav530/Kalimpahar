-- Your first products and staff. Prices, weights, ingredients and dates are left empty on purpose: only you can fill them in.
insert into public.settings (key, value, is_public) values ('fssai_number','',true),('instagram','',true),('seller_name','',true),('seller_address','',true),('delivery_text','',true),('returns_text','',true),('google_tag','',true),('bing_tag','',true),('site_url','https://kalimpahar.netlify.app',true);
insert into public.products (id, sku, name, category, status, short_text, description, how_to_use, form, origin_place, image_url, tint, free_sample, sort, private_notes) values
('kalimpong-black-tea','KP-TEA-KAL','Kalimpong Black Tea','tea','soon','Whole-leaf black tea from the hills of Kalimpong.',E'This is the tea Kalimpahar began with. The leaves are long and dark, and they open slowly in the cup.\n\nTry it on its own first. If you like milk in your tea, blend a little with your everyday chai.','Pour 200 ml of freshly boiled water over 2.5 g of leaves, about one heaped teaspoon. Wait 3 to 4 minutes, then strain.','Whole-leaf black tea','Kalimpong, West Bengal','/img/kalimpong-black-tea.webp','#c9dcd1',true,10,''),
('kalimpong-coffee','KP-COF-KAL','Kalimpong Coffee','coffee','soon','Coffee from hill farms around Kalimpong.',E'Kalimpong is better known for ginger, cardamom and tea. In the past ten years, farmers there have started growing coffee too, and it is still a small crop.\n\nWould you want whole beans or ground coffee? Tell us on WhatsApp, because we have not decided yet.','For a French press, use 15 g of coarse coffee and 240 ml of water just off the boil. Wait 4 minutes, then press slowly.','Coffee','Kalimpong, West Bengal','/img/kalimpong-coffee.webp','#dccbb4',false,20,''),
('dalle-paste','KP-DAL-PAS','Dalle Chilli Paste','dalle','soon','Round red chilli, ground to a paste. Very hot.',E'Dalle is the small round chilli that people in the hills eat with almost everything. Ground to a paste, it is easy to cook with.\n\nStir a little into noodles, dal, eggs or momo chutney.','Start with a quarter of a teaspoon for the whole dish. Taste, then add more.','Chilli paste in a jar','','/img/dalle-paste.webp','#f3cdbf',false,30,''),
('assam-black-tea','KP-TEA-ASM','Assam Black Tea','tea','soon','For strong milk chai.',E'Assam tea is known for being dark, strong and malty, so it stands up to milk, sugar and ginger.\n\nIf your chai tastes thin, this is the kind of tea to try.','Simmer 2 teaspoons in 150 ml of water for 2 minutes. Add 100 ml of milk, simmer for 3 more minutes and strain.','Black tea','Assam','/img/assam-black-tea.webp','#ecd0c1',false,40,''),
('dalle-pickle','KP-DAL-PIC','Dalle Chilli Pickle','dalle','soon','Whole dalle chillies, pickled. One is plenty.',E'Whole round chillies, pickled in a jar. In the hills, one sits on the side of the plate and you take small bites with dal and rice.\n\nIt is as hot as it looks.','Serve one chilli for each person beside dal and rice, thukpa or momo.','Whole pickled chillies in a jar','','/img/dalle-pickle.webp','#f0bfb0',false,50,''),
('large-cardamom','KP-SPI-CAR','Large Cardamom','pantry','soon','Smoky black pods for dal, biryani and meat.',E'You may know it as badi elaichi. The pods are much bigger than green cardamom, and they smell smoky because they are dried over heat.\n\nIt belongs in dal makhani, biryani, rajma and slow-cooked meat.','Crush one or two pods lightly and cook them in the pot. Lift them out before you eat.','Dried whole pods','','/img/large-cardamom.webp','#dccbd8',false,60,''),
('dried-shiitake','KP-MUS-SHI','Dried Shiitake','pantry','soon','Dried mushrooms with a deep, savoury taste.',E'Drying makes shiitake taste stronger, so a few go a long way in soup, noodles and fried rice.\n\nThey keep well in a closed jar, away from damp.','Soak in warm water for 20 to 30 minutes, cut off the stems, slice and cook them through. Keep the soaking water for soup.','Dried whole mushrooms','','/img/dried-shiitake.webp','#d5dcc6',false,70,''),
('darjeeling-tea','KP-TEA-DAR','Darjeeling Tea','tea','draft','','','','Loose-leaf tea','','','#f4e2b8',false,80,'Hidden from the website. Darjeeling is a protected name. Before you publish this, confirm that the tea comes from a garden registered with the Tea Board of India, and keep the proof.');
insert into public.staff (id, name, role, job, sort) values
('catalogue','Maya','Product manager','Checks that every product has a price, weight, ingredients and the other facts buyers need.',1),
('stock','Bikram','Stock keeper','Watches the shelves and tells you before something runs out.',2),
('orders','Tenzing','Orders and packing','Chases orders that are not confirmed, packed, sent or delivered.',3),
('care','Anju','Customer care','Tells you who is waiting for a sample, a review message or an opening-day message.',4),
('accounts','Dorji','Accounts','Finds unpaid orders, missing costs and thin profits.',5),
('website','Prerna','Website and search','Checks the website every morning and watches if visits go up or down.',6);
-- the sample form can now ask about Assam tea
create or replace function public.submit_lead(p_name text, p_phone text, p_email text, p_area text, p_lover text, p_tea_style text, p_knows text, p_wants text[], p_source text, p_consent boolean) returns json
language plpgsql security definer set search_path = '' as $$
declare v_code text; v_wants text[];
begin
  if p_consent is not true then raise exception 'consent required'; end if;
  if (select count(*) from public.leads where created_at > now() - interval '1 hour') >= 300 then raise exception 'too many sign-ups, try later'; end if;
  select coalesce(array_agg(distinct w), '{}') into v_wants from unnest(coalesce(p_wants, '{}')) w where w in ('coffee','darjeeling','assam','dalle','cardamom','shiitake');
  v_code := 'KP-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
  insert into public.leads (code, name, phone, email, area, lover, tea_style, knows_kalimpong, wants, source)
  values (v_code, trim(p_name), p_phone, nullif(trim(p_email), ''), nullif(trim(p_area), ''), p_lover, p_tea_style, p_knows, v_wants, coalesce(nullif(trim(p_source), ''), 'direct'))
  on conflict (phone) do nothing;
  if not found then return json_build_object('status', 'already'); end if;
  return json_build_object('status', 'ok', 'code', v_code);
end $$;
