// Prerna's eyes on Google: once a week this reads four numbers from Search Console. It can only read, never change anything.
// The key is a Google "service account". It is kept in the database vault, never in this file, in the dashboard or in the logs.
import { createClient } from "npm:@supabase/supabase-js@2";

const env = (k: string) => Deno.env.get(k) ?? "";
const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
const ALLOWED = ["https://admin.kalimpahar.com", "https://kalimpahar.com", "https://www.kalimpahar.com"];
// deno-lint-ignore no-explicit-any
type Any = any;
const cors = (r: Request) => { const o = r.headers.get("origin") ?? ""; return { "Access-Control-Allow-Origin": ALLOWED.includes(o) ? o : ALLOWED[0], "Access-Control-Allow-Headers": "authorization, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" }; };
const rpc = async (f: string, a: Record<string, unknown> = {}): Promise<Any> => { const { data, error } = await db.rpc(f, a); if (error) throw Error(`${f}: ${error.message}`); return data; };

// yours: something Naveen has to put right, in words he can use. Anything else is tried again the next morning
class Yours extends Error {}
const b64 = (b: Uint8Array | string) => btoa(typeof b === "string" ? b : String.fromCharCode(...b)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

async function token(k: { client_email: string; private_key: string }) {
  let key: CryptoKey;
  try {
    const der = Uint8Array.from(atob(k.private_key.replace(/-----[A-Z ]+-----|\s/g, "")), (c) => c.charCodeAt(0));
    key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  } catch { throw new Yours("The key in that file is damaged. Make a new one in Google Cloud and choose that file."); }
  const t = Math.floor(Date.now() / 1000), head = b64(JSON.stringify({ alg: "RS256", typ: "JWT" })) + "." + b64(JSON.stringify({ iss: k.client_email, scope: "https://www.googleapis.com/auth/webmasters.readonly", aud: "https://oauth2.googleapis.com/token", iat: t - 30, exp: t + 3000 }));
  const sig = new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(head)));
  const r = await fetch("https://oauth2.googleapis.com/token", { method: "POST", signal: AbortSignal.timeout(15000), body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: `${head}.${b64(sig)}` }) });
  const j = await r.json().catch(() => ({}));
  if (r.ok && j.access_token) return j.access_token as string;
  if (r.status === 400 || r.status === 401) throw new Yours("Google does not accept this key any more. Make a new one in Google Cloud and connect again.");
  throw Error(`token ${r.status}`);
}
async function g(t: string, url: string, body?: unknown): Promise<Any> {
  const r = await fetch(url, { method: body ? "POST" : "GET", signal: AbortSignal.timeout(20000), headers: { authorization: "Bearer " + t, "content-type": "application/json" }, body: body ? JSON.stringify(body) : undefined });
  const j = await r.json().catch(() => ({})); if (r.ok) return j;
  const m = String(j.error?.message ?? "");
  if (r.status === 403 && /has not been used|is disabled|SERVICE_DISABLED/i.test(m + JSON.stringify(j.error?.details ?? ""))) throw new Yours("The Search Console API is not switched on in that Google Cloud project. Press Enable there, wait 2 minutes and try again.");
  if (r.status === 403 && !/quota|rate/i.test(m)) throw new Yours("Search Console does not let this key in any more. Add its address again under Users and permissions.");
  throw Error(`${new URL(url).pathname.slice(0, 40)} ${r.status} ${m.slice(0, 120)}`);
}

// the website as Search Console knows it: the whole domain, or only its https address
async function property(t: string, site: string, who: string) {
  const host = new URL(site).hostname.replace(/^www\./, ""), have: string[] = ((await g(t, "https://www.googleapis.com/webmasters/v3/sites")).siteEntry ?? []).filter((x: Any) => x.permissionLevel !== "siteUnverifiedUser").map((x: Any) => x.siteUrl);
  const p = [`sc-domain:${host}`, `https://${host}/`, `https://www.${host}/`].find((x) => have.includes(x));
  if (!p) throw new Yours(`The key works, but Search Console does not know it yet. Add ${who} there under Settings, Users and permissions, then connect again.`);
  return p;
}

const plus = (d: string, n: number) => new Date(Date.parse(d + "T00:00:00Z") + n * 864e5).toISOString().slice(0, 10);
// how many pages of the sitemap are on Google. Nothing is better than a number that is only half counted
async function indexed(t: string, prop: string, site: string) {
  try {
    const r = await fetch(site + "/sitemap.xml", { signal: AbortSignal.timeout(15000) }); if (!r.ok) return null;
    const list = [...(await r.text()).matchAll(/<loc>\s*([^<\s]+)\s*<\/loc>/g)].map((m) => m[1]); if (!list.length || list.length > 500) return null;
    const end = Date.now() + 80000; let n = 0, i = 0, bad = 0;
    await Promise.all(Array.from({ length: 8 }, async () => {
      while (i < list.length && !bad) {
        const u = list[i++]; if (Date.now() > end) { bad++; return; }
        try { const x = await g(t, "https://searchconsole.googleapis.com/v1/urlInspection/index:inspect", { inspectionUrl: u, siteUrl: prop }); if (x.inspectionResult?.indexStatusResult?.verdict === "PASS") n++; } catch (e) { bad++; console.error("indexed", (e as Error).message); }
      }
    }));
    return bad ? null : n;
  } catch (e) { console.error("indexed", (e as Error).message); return null; }
}
// full weeks only, Monday to Sunday. Google needs about three days to finish a day
async function numbers(t: string, prop: string, site: string, since: string) {
  const today = new Date(Date.now() + 198e5).toISOString().slice(0, 10), d = plus(today, -9), last = plus(d, -((new Date(d + "T00:00:00Z").getUTCDay() + 6) % 7)), weeks = [];
  for (let i = 0; i < 5; i++) {
    const w = plus(last, -7 * i); if (i && since && plus(w, 6) < since) break;
    const r = (await g(t, `https://www.googleapis.com/webmasters/v3/sites/${encodeURIComponent(prop)}/searchAnalytics/query`, { startDate: w, endDate: plus(w, 6) })).rows?.[0];
    weeks.push({ week: w, clicks: Math.round(r?.clicks ?? 0), impressions: Math.round(r?.impressions ?? 0), position: r?.impressions ? Math.round(r.position * 10) / 10 : null, indexed: null as number | null });
  }
  weeks[0].indexed = await indexed(t, prop, site);
  await rpc("gsc_save_numbers", { p: weeks }); return weeks[0];
}
const settings = async () => { const { data, error } = await db.from("settings").select("key,value").in("key", ["site_url", "gsc_site", "google_since"]); if (error) throw error; const s = Object.fromEntries(data.map((x) => [x.key, x.value])); return { site: (s.site_url || "https://kalimpahar.com").replace(/\/$/, ""), prop: s.gsc_site ?? "", since: s.google_since ?? "" }; };
async function read() {
  const s = await settings(), k = await rpc("gsc_key"); if (!k || !s.prop) throw new Yours("Connect Google first.");
  try { return await numbers(await token(JSON.parse(k)), s.prop, s.site, s.since); } catch (e) { if (e instanceof Yours) await rpc("gsc_failed", { p: e.message }); throw e; }
}

Deno.serve(async (req: Request) => {
  const J = (o: unknown, status = 200) => Response.json(o, { status, headers: cors(req) });
  if (req.method === "OPTIONS") return new Response(null, { headers: cors(req) });
  if (req.method !== "POST") return J({ error: "not allowed" }, 405);
  const raw = await req.text(); if (raw.length > 8000) return J({ error: "bad request" }, 400);
  let b: Any; try { b = JSON.parse(raw); } catch { return J({ error: "bad request" }, 400); }
  try {
    const key = req.headers.get("x-agent-key"); // the timetable
    if (key) { if (!/^[0-9a-f]{64}$/.test(key) || await rpc("ig_key_ok", { p: key }) !== true) return J({ error: "not allowed" }, 403); return J({ ok: true, ...(await read()) }); }
    const auth = req.headers.get("authorization"); if (!auth) return J({ error: "not allowed" }, 403);
    const { data: who } = await createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), { global: { headers: { Authorization: auth } } }).rpc("who_am_i");
    if (who?.role !== "owner") return J({ error: "not allowed" }, 403);
    if (b.action === "connect") {
      const k = { client_email: String(b.client_email ?? ""), private_key: String(b.private_key ?? "") };
      if (!/^[a-z0-9-]+@[a-z0-9.-]+\.iam\.gserviceaccount\.com$/.test(k.client_email) || !k.private_key.includes("PRIVATE KEY")) throw new Yours("That is not the key file from Google Cloud. It ends with .json.");
      const s = await settings(), t = await token(k), prop = await property(t, s.site, k.client_email);
      await rpc("gsc_save", { p_key: JSON.stringify(k), p_site: prop, p_user: k.client_email });
      return J({ ok: true, ...(await numbers(t, prop, s.site, s.since)) });
    }
    if (b.action === "disconnect") { await rpc("gsc_forget"); return J({ ok: true }); }
    if (b.action === "numbers") return J({ ok: true, ...(await read()) });
    return J({ error: "bad request" }, 400);
  } catch (e) {
    if (e instanceof Yours) return J({ error: e.message }, 400);
    console.error(b?.action ?? "tick", (e as Error).message); return J({ error: "Google did not answer properly. Try again in a few minutes." }, 502);
  }
});
