-- Pre-booking is closed and Kalimpahar is about travel now, so the automatic answers talk about homestays, viewpoints and drivers.
-- No homestay or driver phone number is ever sent by an automatic answer.
update public.wa_replies set words = array['1','homestay','homestays','home stay','farmstay','farm stay','stay','stays','staying','gokul','room','rooms','nights','book','booking','check in','checkin','vacancy','availability','kamra','rukna'],
  reply = E'Tell us your dates and how many you are on this page, and we will ask the homestay for you.\n\nhttps://kalimpahar.com/stays?s=whatsapp', insta = '', sort = 15 where id = 'stays';
insert into public.wa_replies (id, title, words, reply, to_owner, sort) values
 ('views', 'Viewpoints', array['2','viewpoint','viewpoints','view point','sunrise','sightseeing','places','best time','weather','season','month','permit','ghumna'],
  E'Choose your month and area here. Each place has its best time, permit and map.\n\nhttps://kalimpahar.com/viewpoints?s=whatsapp', false, 18),
 ('driver', 'Driver or cab', array['4','driver','cab','cabs','taxi','car','jeep','innova','sumo','shared','pickup','transfer','gaadi','gadi'],
  E'Send us your route, dates and how many you are. Naveen will tell you what we can arrange.', true, 19);
update public.wa_replies set title = 'Trip cost', words = array['3','price','prices','rate','cost','budget','package','kitna','kitne','daam','discount'],
  reply = E'It depends on your dates, how many you are and where you go. Send us these three things and your budget, and we will work it out with you.\n\nYou pay the homestay and the driver directly.', to_owner = true, insta = '' where id = 'price';
update public.wa_replies set title = 'Tea and food', words = array['product','products','tea','chai','coffee','dalle','pickle','paste','cardamom','elaichi','shiitake','mushroom','order','buy','prebook','pre book','delivery','deliver','shipping','courier','pincode','kharidna','mangwana'],
  reply = E'Our tea, coffee and dalle are resting for now, while we build the travel side. We are not taking orders or pre-bookings at the moment.', insta = '' where id = 'products';
update public.wa_replies set enabled = false where id in ('prebook','delivery');
update public.wa_replies set reply = E'Namaste! This is Kalimpahar. We help you plan a trip to Darjeeling, Kalimpong and Sikkim.\n\nReply with a number:\n1. Homestays\n2. Viewpoints and best time\n3. Trip cost\n4. Driver or cab\n5. Talk to Naveen\n\nThis is an automatic reply.', insta = '' where id = 'welcome';
update public.wa_replies set reply = 'I am an automatic reply and I did not understand that. Naveen will read it and reply to you himself. You can also send 1 for homestays or 2 for viewpoints.', insta = '' where id = 'handoff';
-- comments on Instagram
update public.ig_answers set reply = 'It depends on your dates and how many you are. Send us a message with both and we''ll work it out with you.' where id = 'price';
update public.ig_answers set enabled = false where id = 'delivery';
update public.ig_answers set title = 'Wants to book', words = array['booking','book','how to book','how can i book','available','availability','order','buy','prebook','pre book','want to go','want to visit','jana hai'],
  reply = 'Thank you! Send us a message with your dates and how many you are, and we''ll check for you.' where id = 'buy';
-- the message buttons still said Pre-book and Delivery, so they stay off and people answer with a number
do $do$ declare r record; f text; n int := 0; begin
  for r in select p.oid from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'public' and p.prokind = 'f' and p.prosrc like '%''menu'', r.id in (''welcome'',''handoff'')%' loop
    f := pg_get_functiondef(r.oid); execute replace(f, '''menu'', r.id in (''welcome'',''handoff'')', '''menu'', false'); n := n + 1; end loop;
  if n <> 1 then raise exception 'the menu rule was found % times', n; end if;
end $do$;
-- two journal pages invited people to pre-book
update public.notes set body = replace(body, 'Ours is not on sale yet. If you would like some when it is, you can [pre-book](/prebook) and there is nothing to pay now.', 'Ours is not on sale yet.'), updated_at = now() where id = 'what-is-dalle-chilli';
update public.notes set body = replace(body, 'We are planning our Kalimpong black tea in both forms, and we would like to know which one you would use. When you [pre-book](/prebook), pick the one you want. It helps us decide how much of each to make.', 'We are planning our Kalimpong black tea in both forms. It is not on sale yet.'), updated_at = now() where id = 'loose-tea-or-tea-bags';
