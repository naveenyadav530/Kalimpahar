// Two addresses, one project. kalimpahar.com is the website for guests. admin.kalimpahar.com is where people log in:
// Naveen and his team go on to the dashboard, homestay owners to their own page.
// Only the paths in "run_worker_first" in wrangler.jsonc come through here. Everything else is served straight from dist/.
const SITE = 'https://kalimpahar.com', ADMIN = 'https://admin.kalimpahar.com';
// what lives at the admin address, and where the older addresses lead now
const THERE = { '/login': '/login', '/signup': '/signup', '/homestay': '/homestay', '/dashboard': '/dashboard', '/admin': '/' };

export default {
  async fetch(request, env) {
    const url = new URL(request.url), path = url.pathname.replace(/(\.html)?\/*$/, '') || '/';
    const go = to => Response.redirect(to + url.search, 302); // the part after # in a private link comes along by itself
    if (url.hostname.startsWith('admin.')) {
      if (path === '/') return env.ASSETS.fetch(new Request(new URL('/login', url), request));
      if (path === '/partner') return go(SITE + path); // what we do for homestay owners, for everyone to read. It leads to /signup
      if (path === '/admin') return go(ADMIN + THERE[path]);
      if (path.startsWith('/products/')) return go(SITE + path);
      return env.ASSETS.fetch(request);
    }
    // Google's proof that Prerna's account belongs to this website. The function "google" knows the one right name; any other is a 404
    const file = url.pathname.match(/^\/(google[0-9a-z]{8,60}\.html)$/);
    if (file) {
      const r = await fetch('https://xsmhlcbxlujxvoltmezj.supabase.co/functions/v1/google?file=' + file[1]).catch(() => null);
      return r && r.status === 200 ? new Response(await r.text(), { headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' } }) : new Response('Not found', { status: 404 });
    }
    if (Object.hasOwn(THERE, path)) return go(ADMIN + THERE[path]);
    // A product added in the dashboard has no page of its own until the next publish. Until then the general product page shows it.
    const page = await env.ASSETS.fetch(request);
    if (page.status !== 404 || !/^\/products\/[a-z0-9-]+$/.test(url.pathname)) return page;
    return env.ASSETS.fetch(new Request(new URL('/product', url), request));
  },
};
