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

To make the picture of the staff again after a change in `src/scene.source.js`: `npm i three@0.188 esbuild`, then `npx esbuild src/scene.source.js --bundle --minify --format=iife --outfile=site/scene.js`.

## Where it is published

- kalimpahar.com runs on Cloudflare, which builds this repository on every push to `master`, with `node build.mjs`.
- admin.kalimpahar.com is the same project. It is where everyone logs in, and where the dashboard and the owners' page are. `src/cloudflare.js` decides which page an address shows, and sends the older addresses (`/dashboard`, `/admin` on kalimpahar.com) there. kalimpahar.com/partner is the page to share with homestay owners: what Kalimpahar does, what it costs and how to join. Its button leads to `/signup`.
- The Netlify project `kalimpahar` stays, because the first labels have a QR code to kalimpahar.netlify.app, which forwards to kalimpahar.com. Do not rename or delete it.
- On Cloudflare the settings are in `wrangler.jsonc`. All three addresses must stay in its `routes`. Only the paths in `run_worker_first` go through `src/cloudflare.js`, which also shows the general product page for a product that has no page of its own yet.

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

## The AI workers

- Six workers follow fixed rules inside the database: `run_staff()` in `supabase/30_homestay_workers.sql`, five times a day. They look after the homestays, the dates, the bookings, the guests, the commission and the website. They only make tasks for Naveen and never message anyone.
- Prerna also does two jobs beyond those rules (`supabase/35_google_and_ai.sql`). Every Wednesday the function in `supabase/functions/google` reads the numbers of the finished week from Search Console, with a key kept in the vault. Search Console often refuses new service accounts, so while connecting, the account proves with `/google….html` that it belongs to the website and becomes an owner. `src/cloudflare.js` shows that file, and only the exact name in the setting `gsc_file`. On the 3rd of each month a scheduled task with Claude asks the seven questions and saves the answers with `ai_finish()`. `ai_questions()` and `QS` in `src/dash.js` are the same list. ChatGPT, Gemini, Perplexity and Google AI can only be added by hand.
- `RULES` and `duty()` in `src/dash.js` say the same rules in plain words. Change both together.
- Pema (Instagram), Asha (growth) and Sonam (journal) use Claude, from three scheduled tasks. What they may read and write is in `supabase/31_homestay_agents.sql` and `supabase/34_journal_writer.sql`. They see only homestays that are on the website, and never one with "test" in its name.
- The setting `shop_on` brings back the tea and coffee pages and checks. Nothing of the shop was deleted.
- `known_homes` is the private list of homestays to call, under Contacts. An owner who joins with the same number moves to Joined by themselves. Never put this list in the repository. Each homestay is one line: `phone` is its first number and `others` the rest. `website` is its own website, and `site_ok` is false when that address does not work any more. Homestays with the same name in different villages stay apart.

## Suppliers (tea and coffee)

- `supply_choices` holds the one supplier chosen for each product, and for pouches, packing and delivery. The page Suppliers has a drop-down for each. `choose_supplier()` keeps the supplier's status in step, and the stock keeper's task uses the chosen one.

## Logging in

- There is one log-in page for everyone: `src/login.html`, and `src/signup.html` for a new homestay owner. Both use `src/door.js` and `src/door.css`. Naveen and his team go on to `/dashboard` (`src/dash.js`), owners to `/homestay` (`src/homestay.html`, `src/partner.js`).
- A number belongs to an owner. An email is tried as Naveen or his team first, and then as an owner. The two sides are kept apart in the browser as `kp-team` and `kp-homestay`.
- The dashboard and the owners' page have no log-in form of their own. They send people to `/login` with a short note (`kp-door` in the session storage), and someone who is already logged in goes straight to their own page.
- An owner's account at Supabase is made from their number, never from their email. An email is only a second name for the account (`stay_owners.email`), and nobody checks that it is theirs. The function `homestay` looks it up, gives the same answer for an unknown email and a wrong password, and `login_try()` in `supabase/33_one_log_in.sql` limits the tries.
- The first visit to the dashboard sets the cookie `kp-owner` for kalimpahar.com, so that the website does not count visits of the people who work here.

## Homestay owners

- An owner signs up at `/signup` with a name, a WhatsApp number, a password and an email if they like. Then they fill in their homestay and see their bookings at `/homestay`.
- An owner can read no table. They use only `owner_home()` and `owner_save()` in `supabase/27_homestay_owners.sql`. Nothing reaches the website until Naveen approves it in the dashboard, under Homestays, Owners (`owner_accept()`).
- `supabase/functions/homestay` makes the accounts and the one-time password links. Each number gets a made-up address at homestays.kalimpahar.com, and nothing is ever emailed to it.
- Owners do nothing to check their number. Naveen is asked if he has talked to them when he approves, and bookings show only after that. Certificates are in the private bucket `home-papers`.

## The Instagram agent

- Claude plans, writes and improves the posts once a day, from a scheduled task. It works only through three database functions: `ig_brief`, `ig_agent_save` and `ig_agent_finish`.
- `supabase/functions/instagram` draws the pictures, posts what is due with its story, answers comments and messages, and reads the numbers. It runs every ten minutes and has no advertising permission.
- `supabase/functions/team` makes the one-time sign-in link for someone in the team, and takes their sign-in away. Only the owner can call it. A helper can read no table: `helper_home()` in `supabase/16_team_access.sql` gives them their tasks and the chats, and nothing about money.
- Common comments get a fixed answer from `ig_answers`. Claude answers the rest at its next check, and complaints go to the owner. Under a homestay post there are no fixed answers except a thank you: the question goes to the owner.
- A post can invite up to 3 collaborators. Instagram asks each of them first. A post the owner made himself is never changed by the agent. The message menu uses the WhatsApp words in `wa_replies`.
- Instagram cannot use the website's photo files, so the open dashboard makes an upright JPG of each homestay's best photos once (`igFill()` in `src/dash.js`) and lists them in `ig_files`. A post that names an inactive homestay waits.
- A post waits while a finished 48-hour result has not been read, so the agent can improve it first.
- `site/ig` holds the backgrounds and fonts the pictures are made from. The logo on the pictures is drawn by `mark()` in `supabase/functions/instagram/design.js`.

## The journal

- Articles are in the table `notes`. Sonam, a scheduled task with Claude, leaves one draft a week, on Saturday at 10:36 India time. Nothing goes on the website until Naveen reads it under Journal in the dashboard and presses Publish. When the day changes, change `WRITES` in `src/dash.js` too.
- She works only through `journal_brief`, `journal_facts`, `journal_save` and `journal_finish`. The database refuses outside links, phone numbers, homestays that are hidden, pages and photos that do not exist, and an article without sources. At most three drafts wait at a time.
- Her facts are the ones of the website. The build writes them to `/facts.json` (every viewpoint with its photo, and the hours and fares of the trip planner), and the morning check of the website copies them to the table `facts`. After a change in `src/views.json` or `src/trips.json` nothing else is needed.
- An article is plain text: `## ` heading, `- ` list, `1. ` list, `| table |`, `> ` box, `**bold**`, links to our own pages, and a line such as `photo: view:tiger-hill` or `photo: stay:gokul-farmstay/its-file-name` for a photo. `prose()` in `src/render.js` turns it into the page, and the dashboard shows the draft with the same code.
- The menu, the home page and the sitemap show the journal only when at least one article is on the website.
- What Naveen types under "What should she write about next?" is the setting `journal_note`.

## The growth agent

- Claude runs it once a day from a scheduled task. It works only through `growth_brief` and `growth_finish` in `supabase/31_homestay_agents.sql`.
- It reads the numbers and leaves one to three small tasks. It cannot message anyone or change homestays, prices or settings. Articles are Sonam's job.
- A review shows only when the person said yes.

## The logo

- It is the K of Kalimpahar: its leg is a mountain, with the sun next to it. Gray `#46525E` or white, and the sun `#FFD02E`. The drawing is in `MARK` in `src/build.py`, in `src/login.html`, `src/signup.html`, `src/homestay.html`, `src/dash.js`, `site/img/icon.svg` and in the Instagram function. Change all of them together.
- `site/img/share-hills.jpg` is the picture WhatsApp shows with a link. Give a new one a new file name, because WhatsApp keeps the old one for a long time.
- The pictures of the tea packs still have the first logo. The shop is resting, so they stay until new packs are made.

## Keep it safe

This repository is public. Never add a Supabase secret key, a database password, a Netlify token, a build hook link, a backup file or any customer details. The key in `site/config.js` is the publishable one, and it can only read published products.
