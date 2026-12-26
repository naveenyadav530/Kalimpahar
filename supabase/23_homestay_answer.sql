-- Messages about homestays get their own answer, and "price" or "booking" on Instagram no longer talks only about tea.
insert into public.wa_replies (id, title, words, reply, to_owner, sort) values
('stays', 'Homestay', array['6','homestay','homestays','home stay','farmstay','farm stay','stay','stays','staying','gokul','room','rooms','nights','guest','guests','check in','checkin','vacancy','availability','kamra','rukna'],
 E'Looking for a homestay in Kalimpong? Send your dates and number of people on this page, and we''ll check for you.\n\nhttps://kalimpahar.com/stays?s=whatsapp', true, 15);
update public.wa_replies set insta = case when insta <> '' then insta else replace(reply, 's=whatsapp', 's=instagram') end
  || E'\n\nLooking for a homestay in Kalimpong? Send your dates and number of people on this page, and we''ll check for you.\n\nhttps://kalimpahar.com/stays?s=instagram' where id in ('price', 'prebook');
update public.wa_replies set insta = replace(case when insta <> '' then insta else reply end, '5. Talk to Naveen', E'5. Talk to Naveen\n6. Homestay') where id = 'welcome';
