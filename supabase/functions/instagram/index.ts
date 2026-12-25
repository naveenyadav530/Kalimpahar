// The hands of the Instagram agent: draws the pictures, posts what is due and reads the numbers.
// Claude decides what to post. This function never decides anything, and it has no advertising permission.
// The Instagram key is kept in the database vault. It is never in this file, in the dashboard or in the logs.
import { createClient } from "npm:@supabase/supabase-js@2";
import { initWasm, Resvg } from "npm:@resvg/resvg-wasm@2.6.2";
import jpeg from "npm:jpeg-js@0.4.4";
import { draw, problems, SCENES } from "./design.js";

const env = (k: string) => Deno.env.get(k) ?? "";
const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
const SITE = env("IG_ART_URL") || "https://kalimpahar.com/ig/";
const API = `https://graph.facebook.com/${env("IG_VERSION") || "v26.0"}`; // Meta's "Unified Login": a business key that does not run out
const OWNER = "kalimpahar"; // the only account this agent may ever post to
const NEVER = "2099-12-31T00:00:00Z", ENDED = 190; // 190 is how Meta says a key no longer works
const ALLOWED = ["https://kalimpahar.com", "https://www.kalimpahar.com", "https://kalimpahar.netlify.app"];
// deno-lint-ignore no-explicit-any
type Any = any;
const cors = (r: Request) => { const o = r.headers.get("origin") ?? ""; return { "Access-Control-Allow-Origin": ALLOWED.includes(o) ? o : ALLOWED[0], "Access-Control-Allow-Headers": "authorization, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" }; };
const rpc = async (f: string, a: Record<string, unknown> = {}): Promise<Any> => { const { data, error } = await db.rpc(f, a); if (error) throw Error(`${f}: ${error.message}`); return data; };
const wait = (s: number) => new Promise((r) => setTimeout(r, s * 1000));

/* ---------- pictures ---------- */
const kept = new Map<string, Uint8Array>();
async function art(u: string) {
  const had = kept.get(u); if (had) return had;
  const r = await fetch(u, { signal: AbortSignal.timeout(15000) }); if (!r.ok) throw Error(`Could not open ${u} (${r.status})`);
  const b = new Uint8Array(await r.arrayBuffer()); if (b.length > 9e6) throw Error("That photo is too big."); if (kept.size < 14) kept.set(u, b); return b;
}
const b64 = (b: Uint8Array) => { let s = ""; for (let i = 0; i < b.length; i += 32768) s += String.fromCharCode(...b.subarray(i, i + 32768)); return btoa(s); };
let set: Promise<unknown> | null = null;
const mine = (u: string) => u.startsWith("https://kalimpahar.com/") || u.startsWith(env("SUPABASE_URL") + "/storage/v1/object/public/");
export async function picture(d: Any): Promise<Uint8Array> {
  const p = problems(d); if (p.length) throw Error(p.join(" "));
  let bg = "";
  if (d.layout === "scene") bg = SCENES.includes(d.scene) ? SITE + d.scene + ".jpg" : "";
  if (d.layout === "photo" || d.layout === "ready") { if (!mine(d.photo)) throw Error("Use a photo from your own list."); bg = d.photo; }
  const [back, ...fonts] = await Promise.all([bg ? art(bg) : null, ...["tiro", "mukta", "brico"].map((f) => art(SITE + f + ".ttf"))]);
  set ??= art(SITE + "resvg.wasm").then((w) => initWasm(w)); try { await set; } catch (e) { set = null; throw e; }
  const type = back && back[0] === 0x89 ? "png" : "jpeg";
  const img = new Resvg(draw(d, back ? `data:image/${type};base64,${b64(back)}` : ""), { font: { fontBuffers: fonts as Uint8Array[], defaultFontFamily: "Mukta SemiBold" } }).render();
  return jpeg.encode({ data: img.pixels as Any, width: img.width, height: img.height }, 90).data;
}
async function drawOne() {
  const t = await rpc("ig_to_draw"); if (!t) return false;
  let url = "", error = "";
  try {
    const name = `posts/${t.id}/${t.print}.jpg`, up = await db.storage.from("instagram").upload(name, await picture(t.design), { contentType: "image/jpeg", upsert: true, cacheControl: "31536000" });
    if (up.error) throw up.error; url = db.storage.from("instagram").getPublicUrl(name).data.publicUrl;
  } catch (e) { error = String((e as Error).message || e); console.error("draw", error); }
  await rpc("ig_drawn", { p_id: t.id, p_print: t.print, p_url: url, p_error: error });
  if (t.more) await rpc("ig_poke"); // the next picture gets its own visit
  return true;
}

/* ---------- Instagram ---------- */
class IgError extends Error { constructor(m: string, public code = 0) { super(m); } }
async function ig(path: string, token: string, o: { q?: Record<string, string>; post?: Record<string, string> } = {}): Promise<Any> {
  const u = new URL(path.startsWith("https:") ? path : `${API}/${path}`); for (const [k, v] of Object.entries(o.q ?? {})) u.searchParams.set(k, v);
  const r = await fetch(u, { method: o.post ? "POST" : "GET", signal: AbortSignal.timeout(25000), headers: { Authorization: `Bearer ${token}`, ...(o.post ? { "Content-Type": "application/x-www-form-urlencoded" } : {}) }, body: o.post ? new URLSearchParams(o.post) : undefined });
  const j = await r.json().catch(() => ({})); if (!r.ok || j.error) throw new IgError(String(j.error?.error_user_msg || j.error?.message || `Instagram answered ${r.status}`).replaceAll(token, ""), j.error?.code); return j;
}
const step = (id: string, o: { container?: string; media?: string; link?: string; error?: string }) => rpc("ig_step", { p_id: id, p_container: o.container ?? "", p_media: o.media ?? "", p_link: o.link ?? "", p_error: o.error ?? "" });
// waits for Instagram to finish preparing the picture or video, then puts it online
async function finish(id: string, container: string, user: string, token: string, tries: number) {
  for (let i = 0; i < tries; i++) {
    const s = await ig(container, token, { q: { fields: "status_code,status" } });
    if (s.status_code === "FINISHED") { const m = await ig(`${user}/media_publish`, token, { post: { creation_id: container } }); const l = await ig(m.id, token, { q: { fields: "permalink" } }).catch(() => ({})); await step(id, { media: m.id, link: l.permalink }); return; }
    if (s.status_code === "PUBLISHED") return; // already online; the next reading of the numbers links it
    if (["ERROR", "EXPIRED"].includes(s.status_code)) { await step(id, { error: `Instagram could not use the file. ${s.status ?? ""}`.trim() }); return; }
    if (i < tries - 1) await wait(6);
  }
}
async function post(user: string, token: string) {
  const w = await rpc("ig_posting"); // one that was still being prepared last time
  if (w) { try { if (w.container_id) await finish(w.id, w.container_id, user, token, 5); else await step(w.id, { error: "It stopped before reaching Instagram. Check your page, then press Try again." }); } catch (e) { await step(w.id, { error: (e as Error).message }); } return; }
  const p = await rpc("ig_take_due"); if (!p) return;
  try {
    const c = await ig(`${user}/media`, token, { post: p.kind === "reel" ? { media_type: "REELS", video_url: p.video_url, caption: p.caption, ...(p.trial ? { trial_params: JSON.stringify({ graduation_strategy: "SS_PERFORMANCE" }) } : {}) } : { image_url: p.image_url, caption: p.caption, ...(p.alt ? { alt_text: p.alt } : {}) } });
    await step(p.id, { container: c.id }); await wait(3); await finish(p.id, c.id, user, token, p.kind === "reel" ? 12 : 6);
  } catch (e) { console.error("post", (e as Error).message); await step(p.id, { error: (e as Error).message }); }
}
async function numbers(user: string, token: string) {
  const me = await ig(user, token, { q: { fields: "username,followers_count,media_count" } });
  const list = (await ig(`${user}/media`, token, { q: { fields: "id,caption,media_type,media_product_type,permalink,thumbnail_url,media_url,timestamp,like_count,comments_count", limit: "30" } })).data ?? [];
  const young = list.filter((m: Any) => Date.now() - +new Date(m.timestamp) < 35 * 864e5), out: Any[] = [];
  await Promise.all(young.map(async (m: Any) => {
    const reel = m.media_product_type === "REELS", base = ["views", "reach", "saved", "shares", "total_interactions"], more = reel ? ["ig_reels_avg_watch_time", "reels_skip_rate"] : ["follows"], got: Any = {};
    const read = async (l: string[]) => { for (const x of (await ig(`${m.id}/insights`, token, { q: { metric: l.join(",") } })).data ?? []) got[x.name] = x.values?.[0]?.value ?? x.total_value?.value; };
    await Promise.all([read(base).catch((e) => console.error("numbers", e.message)), ...more.map((x) => read([x]).catch(() => {}))]);
    const comment_list = m.comments_count ? (await ig(`${m.id}/comments`, token, { q: { fields: "id,text,username,timestamp", limit: "50" } }).catch(() => ({ data: [] }))).data.filter((c: Any) => c.username !== me.username) : [];
    out.push({ id: m.id, type: m.media_product_type, caption: m.caption ?? "", permalink: m.permalink, thumb: m.thumbnail_url ?? m.media_url ?? "", at: m.timestamp, likes: m.like_count, comments: m.comments_count, views: got.views, reach: got.reach, saved: got.saved, shares: got.shares, total_interactions: got.total_interactions, follows: got.follows, watch_ms: got.ig_reels_avg_watch_time, skip: got.reels_skip_rate, comment_list });
  }));
  await rpc("ig_save_numbers", { p: { followers: me.followers_count ?? 0, posts: me.media_count ?? 0, media: out } });
  return { followers: me.followers_count ?? 0, posts: out.length };
}
const settings = async () => Object.fromEntries(((await db.from("settings").select("key,value").like("key", "ig\\_%")).data ?? []).map((x: Any) => [x.key, x.value])) as Record<string, string>;
// which Instagram account the key opens. Meta sometimes gives an empty list, so the account number can also be typed in.
async function account(token: string, id: string): Promise<{ id: string; username: string }> {
  const l: Any[] = id ? [await ig(id, token, { q: { fields: "id,username" } })] : (await ig("me/assigned_instagram_accounts", token, { q: { fields: "id,username" } })).data ?? [];
  const a = l.find((x) => String(x.username).toLowerCase() === OWNER); if (a) return { id: String(a.id), username: String(a.username) };
  throw new IgError(l.length ? `This token is for @${l[0].username}, not @${OWNER}. Make a new one for @${OWNER}.` : "Meta did not say which account this token opens. Type the account number too, then press Connect again.");
}
// if Meta ends the key, the Today page asks for a new one. If it works again, that note goes away.
async function health(works: boolean, token: string, s: Record<string, string>) {
  if (works === (s.ig_until === NEVER)) return;
  await rpc("ig_save_token", { p_token: token, p_until: works ? NEVER : new Date().toISOString(), p_id: s.ig_id, p_user: s.ig_user });
}
async function tick() {
  const s = await settings();
  const token = s.ig_id ? await rpc("ig_token") : "";
  if (token) {
    if (s.ig_on === "on") await post(s.ig_id, token).catch((e) => console.error("post", e.message));
    if (!s.ig_synced || Date.now() - +new Date(s.ig_synced) > 170 * 6e4) await numbers(s.ig_id, token).then(() => health(true, token, s)).catch((e) => { console.error("numbers", e.message); if (e.code === ENDED) return health(false, token, s); });
  }
  await drawOne(); await rpc("ig_tasks"); return { ok: true };
}

export async function handle(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors(req) });
  const J = (o: unknown, status = 200) => Response.json(o, { status, headers: cors(req) });
  if (req.method !== "POST") return J({ error: "not allowed" }, 405);
  let b: Any = {}; try { b = JSON.parse((await req.text()).slice(0, 6000)); } catch { return J({ error: "bad request" }, 400); }
  try {
    const key = req.headers.get("x-agent-key"); // the timetable
    if (key) { if (!/^[0-9a-f]{64}$/.test(key) || await rpc("ig_key_ok", { p: key }) !== true) return J({ error: "not allowed" }, 403); return J(await tick()); }
    const auth = req.headers.get("authorization"); if (!auth) return J({ error: "not allowed" }, 403); // Naveen, from the dashboard
    const { data: admin } = await createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), { global: { headers: { Authorization: auth } } }).rpc("is_admin");
    if (admin !== true) return J({ error: "not allowed" }, 403);
    if (b.action === "connect") {
      const token = String(b.token ?? "").trim(); if (!/^[A-Za-z0-9_-]{60,600}$/.test(token)) return J({ error: "That does not look like an Instagram access token. Copy the whole token and paste it again." }, 400);
      const id = String(b.id ?? "").trim(); if (id && !/^\d{10,20}$/.test(id)) return J({ error: "The account number has only digits. Copy it from your Meta business settings." }, 400);
      let me: Any; try { me = await account(token, id); } catch (e) { return J({ error: "Instagram did not accept it: " + (e as Error).message }, 400); }
      await rpc("ig_save_token", { p_token: token, p_until: NEVER, p_id: me.id, p_user: me.username });
      const n = await numbers(me.id, token).catch((e) => ({ error: e.message })); await rpc("ig_tasks"); return J({ ok: true, user: me.username, ...n });
    }
    if (b.action === "disconnect") { await rpc("ig_forget"); await rpc("ig_tasks"); return J({ ok: true }); }
    if (b.action === "numbers") { const t = await rpc("ig_token"), s = await settings(); if (!t || !s.ig_id) return J({ error: "Connect Instagram first." }, 400); const n = await numbers(s.ig_id, t); await health(true, t, s); await rpc("ig_tasks"); return J({ ok: true, ...n }); }
    return J({ error: "bad request" }, 400);
  } catch (e) { console.error((e as Error).message); return J({ error: "That did not work: " + (e as Error).message }, 500); }
}
Deno.serve(handle);
