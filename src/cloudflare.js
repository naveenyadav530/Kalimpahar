// A product added in the dashboard has no page of its own until the next publish. Until then the general product page shows it, as on Netlify.
export default {
  async fetch(request, env) {
    const page = await env.ASSETS.fetch(request), url = new URL(request.url);
    if (page.status !== 404 || !/^\/products\/[a-z0-9-]+$/.test(url.pathname)) return page;
    return env.ASSETS.fetch(new Request(new URL('/product', url), request));
  },
};
