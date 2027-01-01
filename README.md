# Kalimpahar

The website, dashboard and database of Kalimpahar: viewpoints, homestays and trips in Darjeeling, Kalimpong and Sikkim. The tea and food shop is resting since 30 December 2026, and pre-booking is closed.

## How it publishes

- A push to the `master` branch makes Cloudflare run `build.mjs` and put the result online.
- `build.mjs` reads the products from Supabase, so prices and stock are never typed in the code.
- **Publish now** in the dashboard runs the same build without a push. It also runs once a night if something changed.
- If the build finds a problem, it stops and the old website stays online.

## What is where

| Folder | What it holds |
|---|---|
| `src/` | The files to edit: pages, styles, dashboard, 3D staff scene |
| `site/` | Ready files made from `src/`, copied online as they are |
| `supabase/` | Database changes in the order they were applied |

## Where it is published

- kalimpahar.com runs on Cloudflare, which builds this repository on every push to `master`, with `node build.mjs`.
- The Netlify project `kalimpahar` stays, because the first labels have a QR code to kalimpahar.netlify.app, which forwards to kalimpahar.com. Do not rename or delete it.
- On Cloudflare the settings are in `wrangler.jsonc`. `src/cloudflare.js` shows the general product page for a product that has no page of its own yet.

## Viewpoints

- `src/views.json` holds the viewpoints. Each has `months` (1 to 12) for the month filter, `kinds` for the "I want to see" filter, `map` for the words Google Maps searches, and `at` for exact coordinates when they are known.
- `photo` is the name of a file on Wikimedia Commons. The build looks up its photographer and licence, uses it only if the licence is free, and prints the credit under it. With no photo, the page shows a drawing.
- For your own photo, put the file in `site/img/views-own/` and set `pic` to its address and `by` to nothing.
- The filters are in the address, for example `/viewpoints?month=1&area=gangtok`, so a post can link straight to them.
- After a change, run `src/build.py` to make `site/kit.json` again.

## Trip planner and drivers

- `/plan` is made by `src/trip.js` from `src/trips.json`: places to stay, day plans, road hours, fares, permits and opening hours. It uses fixed rules and no AI, and the answers are in the address, so a plan can be shared as a link. When fares or road rules change, edit `src/trips.json`.
- A plan is sent with `submit_trip()` in `supabase/25_trips_drivers.sql` and shows in the dashboard under Trips. Drivers are in the same section. Only the owner can read either table.
- Names of homestays and drivers may show. Their phone numbers must never be on the website or in a plan. The guest gets them only after the booking is confirmed, when the owner presses **Share details** in the dashboard (`share()` in `src/dash.js`). `shared_at` keeps when that was.
- The commission rate of a driver is copied to a trip when the driver is chosen, so a later change does not touch old trips.

## Suppliers

- `supply_choices` holds the one supplier chosen for each product, and for pouches, packing and delivery. Contacts, My suppliers has a drop-down for each. `choose_supplier()` keeps the supplier's status in step, and the stock keeper's task uses the chosen one.

## Homestay owners

- `/partner` (`src/partner.*`) is where an owner joins with a mobile number and password, fills in their homestay and sees their bookings. It has its own sign-in, apart from the dashboard.
- An owner can read no table. They use only `owner_home()` and `owner_save()` in `supabase/27_homestay_owners.sql`. Nothing reaches the website until `owner_approve()` is called from the dashboard, under Stays, Owners.
- `supabase/functions/homestay` makes the accounts and the one-time password links. Each number gets a made-up address at homestays.kalimpahar.com, and nothing is ever emailed to it.
- Owners do nothing to check their number. Naveen is asked if he has talked to them when he approves, and bookings show only after that. Certificates are in the private bucket `home-papers`.

## The Instagram agent

- Claude plans, writes and improves the posts once a day, from a scheduled task. It works only through three database functions: `ig_brief`, `ig_agent_save` and `ig_agent_finish`.
- `supabase/functions/instagram` draws the pictures, posts what is due with its story, answers comments and messages, and reads the numbers. It runs every ten minutes and has no advertising permission.
- `supabase/functions/team` makes the one-time sign-in link for someone in the team, and takes their sign-in away. Only the owner can call it. A helper can read no table: `helper_home()` in `supabase/16_team_access.sql` gives them their tasks and the chats, and nothing about money.
- Common comments get a fixed answer from `ig_answers`. Claude answers the rest at its next check, and complaints go to the owner. Under a homestay post there are no fixed answers except a thank you: the question goes to the owner.
- A post can invite up to 3 collaborators. Instagram asks each of them first. A post the owner made himself is never changed by the agent. The message menu uses the WhatsApp words in `wa_replies`.
- A post waits while a finished 48-hour result has not been read, so the agent can improve it first.
- `site/ig` holds the backgrounds and fonts the pictures are made from.

## The growth agent

- Claude runs it once a day from a scheduled task. It works only through `growth_brief`, `growth_note` and `growth_finish` in `supabase/18_reviews_journal_growth.sql`.
- It writes the journal (`notes`), checks reviews, finds reviews on Instagram and leaves small tasks. It cannot message anyone or change prices, products or settings.
- A review shows only when the person said yes.

## Keep it safe

This repository is public. Never add a Supabase secret key, a database password, a Netlify token, a build hook link, a backup file or any customer details. The key in `site/config.js` is the publishable one, and it can only read published products.
