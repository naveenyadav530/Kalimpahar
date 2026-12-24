# Kalimpahar

The website, shop dashboard and database of Kalimpahar.

## How it publishes

- A push to the `master` branch makes Netlify run `build.mjs` and put the result online.
- `build.mjs` reads the products from Supabase, so prices and stock are never typed in the code.
- **Publish now** in the dashboard runs the same build without a push. It also runs once a night if something changed.
- If the build finds a problem, it stops and the old website stays online.

## What is where

| Folder | What it holds |
|---|---|
| `src/` | The files to edit: pages, styles, dashboard, 3D staff scene |
| `site/` | Ready files made from `src/`, copied online as they are |
| `supabase/` | Database changes in the order they were applied |

## Keep it safe

This repository is public. Never add a Supabase secret key, a database password, a Netlify token, a build hook link, a backup file or any customer details. The key in `site/config.js` is the publishable one, and it can only read published products.
