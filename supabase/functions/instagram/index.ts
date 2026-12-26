// The hands of the Instagram agent: draws the pictures, posts what is due with its story, sends the answers to comments and messages, and reads the numbers.
// Claude decides what to post. This function never decides anything, and it has no advertising permission.
// The Instagram key is kept in the database vault. It is never in this file, in the dashboard or in the logs.
import { createClient } from "npm:@supabase/supabase-js@2";
import { initWasm, Resvg } from "npm:@resvg/resvg-wasm@2.6.2";
import jpeg from "npm:jpeg-js@0.4.4";
import { draw, problems, SCENES, story as tall } from "./design.js";

const env = (k: string) => Deno.env.get(k) ?? "";
const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
const SITE = env("IG_ART_URL") || "https://kalimpahar.com/ig/";
const API = `https://graph.facebook.com/${env("IG_VERSION") || "v26.0"}`; // Meta's "Unified Login": a business key that does not run out
const OWNER = "kalimpahar"; // the only account this agent may ever post to
const NEVER = "2099-12-31T00:00:00Z", ENDED = 190; // 190 is how Meta says a key no longer works
const ALLOWED = ["https://kalimpahar.com", "https://www.kalimpahar.com", "https://kalimpahar.netlify.app", "https://kalimpahar.yadavnaveen3011.workers.dev"];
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
  return paint(bg, (back) => draw(d, back));
}
async function paint(bg: string, svg: (back: string) => string): Promise<Uint8Array> {
  const [back, ...fonts] = await Promise.all([bg ? art(bg) : null, ...["tiro", "mukta", "brico"].map((f) => art(SITE + f + ".ttf"))]);
  set ??= art(SITE + "resvg.wasm").then((w) => initWasm(w)); try { await set; } catch (e) { set = null; throw e; }
  const type = back && back[0] === 0x89 ? "png" : "jpeg";
  const img = new Resvg(svg(back ? `data:image/${type};base64,${b64(back)}` : ""), { font: { fontBuffers: fonts as Uint8Array[], defaultFontFamily: "Mukta SemiBold" } }).render();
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
async function ig(path: string, token: string, o: { q?: Record<string, string>; post?: Record<string, string>; json?: unknown } = {}): Promise<Any> {
  const u = new URL(path.startsWith("https:") ? path : `${API}/${path}`); for (const [k, v] of Object.entries(o.q ?? {})) u.searchParams.set(k, v);
  const r = await fetch(u, { method: o.post || o.json ? "POST" : "GET", signal: AbortSignal.timeout(25000), headers: { Authorization: `Bearer ${token}`, ...(o.json ? { "Content-Type": "application/json" } : o.post ? { "Content-Type": "application/x-www-form-urlencoded" } : {}) }, body: o.json ? JSON.stringify(o.json) : o.post ? new URLSearchParams(o.post) : undefined });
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
async function post(user: string, token: string): Promise<boolean> {
  const w = await rpc("ig_posting"); // one that was still being prepared last time
  if (w) { try { if (w.container_id) await finish(w.id, w.container_id, user, token, 5); else await step(w.id, { error: "It stopped before reaching Instagram. Check your page, then press Try again." }); } catch (e) { await step(w.id, { error: (e as Error).message }); } return true; }
  const p = await rpc("ig_take_due"); if (!p) return false;
  // up to 3 people get an invite. It shows on their page once they accept. A trial reel cannot have any.
  const who = p.collaborators?.length ? { collaborators: JSON.stringify(p.collaborators) } : {};
  try {
    const c = await ig(`${user}/media`, token, { post: p.kind === "reel" ? { media_type: "REELS", video_url: p.video_url, caption: p.caption, ...(p.cover_ms ? { thumb_offset: String(p.cover_ms) } : {}), ...(p.trial ? { trial_params: JSON.stringify({ graduation_strategy: "SS_PERFORMANCE" }) } : who) } : { image_url: p.image_url, caption: p.caption, ...(p.alt ? { alt_text: p.alt } : {}), ...who } });
    await step(p.id, { container: c.id }); await wait(3); await finish(p.id, c.id, user, token, p.kind === "reel" ? 12 : 6);
  } catch (e) { console.error("post", (e as Error).message); await step(p.id, { error: (e as Error).message }); }
  return true;
}
// one story for each post that went out. If you already shared a story yourself after the post, it leaves it at that.
async function story(user: string, token: string): Promise<boolean> {
  const p = await rpc("ig_story_next"); if (!p) return false;
  const done = (state: string, media = "", error = "") => rpc("ig_story_done", { p_id: p.id, p_state: state, p_media: media, p_error: error });
  try {
    const live = (await ig(`${user}/stories`, token, { q: { fields: "id,timestamp" } }).catch(() => ({}))).data ?? [];
    if (live.some((x: Any) => +new Date(x.timestamp) > +new Date(p.posted_at))) { await done("by_hand"); return true; }
    let file: Record<string, string>;
    if (p.kind === "reel") file = { video_url: p.video_url };
    else {
      if (!mine(p.image_url)) throw Error("The picture is not one of yours.");
      const name = `stories/${p.id}.jpg`, up = await db.storage.from("instagram").upload(name, await paint(p.image_url, (back) => tall(back, p.goal)), { contentType: "image/jpeg", upsert: true, cacheControl: "31536000" });
      if (up.error) throw up.error; file = { image_url: db.storage.from("instagram").getPublicUrl(name).data.publicUrl };
    }
    const c = await ig(`${user}/media`, token, { post: { media_type: "STORIES", ...file } });
    for (let i = 0; i < (p.kind === "reel" ? 14 : 7); i++) {
      await wait(i ? 6 : 3); const s = await ig(c.id, token, { q: { fields: "status_code,status" } });
      if (s.status_code === "FINISHED") { const m = await ig(`${user}/media_publish`, token, { post: { creation_id: c.id } }); await done("posted", String(m.id)); return true; }
      if (["ERROR", "EXPIRED"].includes(s.status_code)) throw Error(`Instagram could not use the file. ${s.status ?? ""}`.trim());
    }
    throw Error("Instagram took too long to prepare it.");
  } catch (e) { console.error("story", (e as Error).message); await done("failed", "", (e as Error).message); }
  return true;
}

/* ---------- comments ---------- */
const own = (x: Any) => String(x.username ?? "").toLowerCase() === OWNER;
async function comments(user: string, token: string) { // opens a post's comments only when their number has changed
  const seen = await rpc("ig_seen") ?? {}, out: Any[] = [];
  const list = (await ig(`${user}/media`, token, { q: { fields: "id,caption,media_product_type,permalink,thumbnail_url,media_url,timestamp,comments_count", limit: "30" } })).data ?? [];
  for (const m of list) {
    if ((m.comments_count ?? 0) === (seen[m.id] ?? 0)) continue;
    const got = (await ig(`${m.id}/comments`, token, { q: { fields: "id,text,username,timestamp,replies{id,text,username,timestamp}", limit: "50" } })).data ?? [], flat: Any[] = [];
    if (m.comments_count && !got.length) { console.error("comments", `${m.comments_count} counted but none shown`); continue; }
    for (const c of got) {
      const inside = c.replies?.data ?? [], ours = inside.filter(own).map((x: Any) => +new Date(x.timestamp)), after = (t: string) => ours.some((o: number) => o >= +new Date(t));
      flat.push({ id: c.id, text: c.text, username: c.username, timestamp: c.timestamp, answered: after(c.timestamp) });
      for (const x of inside) if (!own(x)) flat.push({ id: x.id, text: x.text, username: x.username, timestamp: x.timestamp, parent: c.id, answered: after(x.timestamp) });
    }
    out.push({ id: m.id, type: m.media_product_type, caption: m.caption ?? "", permalink: m.permalink, thumb: m.thumbnail_url ?? m.media_url ?? "", at: m.timestamp, count: m.comments_count ?? 0, list: flat });
  }
  if (out.length) await rpc("ig_save_comments", { p: { media: out } });
}
async function answers(token: string) {
  for (let i = 0; i < 5; i++) {
    const r = await rpc("ig_reply_next"); if (!r) return; let id = "", error = "";
    try { id = String((await ig(`${r.to}/replies`, token, { post: { message: r.reply } })).id ?? ""); } catch (e) { error = (e as Error).message; console.error("answer", error); }
    await rpc("ig_replied", { p_id: r.id, p_media: id, p_error: error }); await wait(2);
  }
}

/* ---------- messages ---------- */
const MENU = ["Homestay", "Pre-book", "Products", "Price", "Delivery", "Talk to Naveen"].map((t) => ({ content_type: "text", title: t, payload: t }));
const tell = (user: string, token: string, to: string, text: string, menu = false) => ig(`${user}/messages`, token, { json: { recipient: { id: to }, message: { text, ...(menu ? { quick_replies: MENU } : {}) } } });
async function same(a: string, b: string) { const h = async (s: string) => new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s))); const [x, y] = await Promise.all([h(a), h(b)]); return x.reduce((d, v, i) => d | (v ^ y[i]), 0) === 0; }
const secrets = () => [env("IG_APP_SECRET"), env("WA_APP_SECRET")].filter(Boolean); // WhatsApp and Instagram are in the same Meta app
async function signed(raw: string, header: string) {
  for (const secret of secrets()) {
    const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]), mac = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(raw)));
    if (await same("sha256=" + [...mac].map((b) => b.toString(16).padStart(2, "0")).join(""), header)) return true;
  }
  return false;
}
// Meta can refuse the profile of someone who has no role on the app. The list of chats still has their username.
async function person(user: string, token: string, id: string): Promise<Any> {
  try { return await ig(id, token, { q: { fields: "username,name" } }); } catch (x) { console.error("who", (x as Error).message); }
  const l: Any[] = (await ig(`${user}/conversations`, token, { q: { platform: "instagram", user_id: id, fields: "participants" } }).catch(() => ({}))).data ?? [];
  return l.flatMap((c) => c.participants?.data ?? []).find((x: Any) => String(x.id) === id) ?? {};
}
async function inbox(body: Any) { // Meta calls this for every message
  const s = await settings(), token = s.ig_id ? await rpc("ig_token") : ""; if (!token || body.object !== "instagram") return;
  let poke = false;
  for (const e of body.entry ?? []) {
    if (String(e.id) !== s.ig_id) continue; // only @kalimpahar
    const items = [...(e.messaging ?? [])];
    for (const c of e.changes ?? []) { if (c.field === "comments") poke = true; else if (c.field === "messages") items.push(c.value); }
    for (const m of items) {
      const msg = m.message, mid = String(msg?.mid ?? m.postback?.mid ?? ""); if (!mid || msg?.is_deleted || msg?.is_unsupported) continue;
      const text = String(msg?.text ?? m.postback?.title ?? (msg?.attachments?.length ? "(sent a photo, video or share)" : "")), from = String(m.sender?.id ?? ""), to = String(m.recipient?.id ?? "");
      if (msg?.is_echo || from === s.ig_id) { if (/^\d{5,30}$/.test(to)) await rpc("ig_dm_mine", { p_mid: mid, p_igsid: to, p_body: text }); continue; }
      if (!/^\d{5,30}$/.test(from)) continue;
      const who = await rpc("ig_chat_known", { p_igsid: from }) ? {} : await person(s.ig_id, token, from);
      const a = await rpc("ig_dm_in", { p_mid: mid, p_igsid: from, p_username: who.username ?? "", p_name: who.name ?? "", p_body: text, p_story: !!msg?.reply_to?.story }); if (!a) continue;
      let id = "", error = ""; try { id = String((await tell(s.ig_id, token, from, a.reply, a.menu)).message_id ?? ""); } catch (x) { error = (x as Error).message; console.error("message", error); }
      await rpc("ig_dm_sent", { p_k: a.k, p_mid: id, p_error: error });
    }
  }
  if (poke) await rpc("ig_poke");
}
async function numbers(user: string, token: string) {
  const me = await ig(user, token, { q: { fields: "username,followers_count,media_count" } });
  const list = (await ig(`${user}/media`, token, { q: { fields: "id,caption,media_type,media_product_type,permalink,thumbnail_url,media_url,timestamp,like_count,comments_count", limit: "30" } })).data ?? [];
  const young = list.filter((m: Any) => Date.now() - +new Date(m.timestamp) < 35 * 864e5), out: Any[] = [];
  await Promise.all(young.map(async (m: Any) => {
    const reel = m.media_product_type === "REELS", base = ["views", "reach", "saved", "shares", "total_interactions"], more = reel ? ["ig_reels_avg_watch_time", "reels_skip_rate"] : ["follows"], got: Any = {};
    const read = async (l: string[]) => { for (const x of (await ig(`${m.id}/insights`, token, { q: { metric: l.join(",") } })).data ?? []) got[x.name] = x.values?.[0]?.value ?? x.total_value?.value; };
    await Promise.all([read(base).catch((e) => console.error("numbers", e.message)), ...more.map((x) => read([x]).catch(() => {}))]);
    out.push({ id: m.id, type: m.media_product_type, caption: m.caption ?? "", permalink: m.permalink, thumb: m.thumbnail_url ?? m.media_url ?? "", at: m.timestamp, likes: m.like_count, comments: m.comments_count, views: got.views, reach: got.reach, saved: got.saved, shares: got.shares, total_interactions: got.total_interactions, follows: got.follows, watch_ms: got.ig_reels_avg_watch_time, skip: got.reels_skip_rate });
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
  let busy = false; // drawing and posting are heavy, so each gets its own visit
  if (token) {
    const say = (what: string) => (e: Error) => { console.error(what, e.message); return false; };
    if (s.ig_on === "on") busy = await post(s.ig_id, token).catch(say("post"));
    if (!s.ig_synced || Date.now() - +new Date(s.ig_synced) > 170 * 6e4) await numbers(s.ig_id, token).then(() => health(true, token, s)).catch((e) => { console.error("numbers", e.message); if (e.code === ENDED) return health(false, token, s); });
    await comments(s.ig_id, token).catch(say("comments")); await answers(token).catch(say("answers"));
    if (!busy) busy = await story(s.ig_id, token).catch(say("story"));
  }
  if (busy) await rpc("ig_poke"); else await drawOne();
  await rpc("ig_tasks"); return { ok: true };
}

export async function handle(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors(req) });
  const J = (o: unknown, status = 200) => Response.json(o, { status, headers: cors(req) });
  if (req.method === "GET") { // Meta checks the address once
    const q = new URL(req.url).searchParams, ok = q.get("hub.mode") === "subscribe" && await rpc("ig_verify_ok", { p: q.get("hub.verify_token") ?? "" }) === true;
    return ok ? new Response(q.get("hub.challenge") ?? "", { headers: { "Content-Type": "text/plain" } }) : new Response("Not allowed", { status: 403 });
  }
  if (req.method !== "POST") return J({ error: "not allowed" }, 405);
  const raw = await req.text(), stamp = req.headers.get("x-hub-signature-256");
  if (stamp) { // Meta, with a message
    if (raw.length > 3e5 || !await signed(raw, stamp)) return new Response("Not allowed", { status: 403 });
    try { await inbox(JSON.parse(raw)); return new Response("ok"); } catch (e) { console.error("inbox", (e as Error).message); return new Response("try again", { status: 500 }); } // Meta sends it again; saved messages are not answered twice
  }
  let b: Any = {}; try { b = JSON.parse(raw.slice(0, 6000)); } catch { return J({ error: "bad request" }, 400); }
  try {
    const key = req.headers.get("x-agent-key"); // the timetable
    if (key) { if (!/^[0-9a-f]{64}$/.test(key) || await rpc("ig_key_ok", { p: key }) !== true) return J({ error: "not allowed" }, 403); return J(await tick()); }
    const auth = req.headers.get("authorization"); if (!auth) return J({ error: "not allowed" }, 403); // Naveen, or someone he lets answer, from the dashboard
    const { data: who } = await createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), { global: { headers: { Authorization: auth } } }).rpc("who_am_i");
    if (who?.role !== "owner" && !(who?.role === "helper" && b.action === "message")) return J({ error: "not allowed" }, 403);
    if (b.action === "connect") {
      const token = String(b.token ?? "").trim(); if (!/^[A-Za-z0-9_-]{60,600}$/.test(token)) return J({ error: "That does not look like an Instagram access token. Copy the whole token and paste it again." }, 400);
      const id = String(b.id ?? "").trim(); if (id && !/^\d{10,20}$/.test(id)) return J({ error: "The account number has only digits. Copy it from your Meta business settings." }, 400);
      let me: Any; try { me = await account(token, id); } catch (e) { return J({ error: "Instagram did not accept it: " + (e as Error).message }, 400); }
      await rpc("ig_save_token", { p_token: token, p_until: NEVER, p_id: me.id, p_user: me.username });
      const n = await numbers(me.id, token).catch((e) => ({ error: e.message })); await rpc("ig_tasks"); return J({ ok: true, user: me.username, ...n });
    }
    if (b.action === "disconnect") { await rpc("ig_forget"); await rpc("ig_tasks"); return J({ ok: true }); }
    if (b.action === "numbers") { const t = await rpc("ig_token"), s = await settings(); if (!t || !s.ig_id) return J({ error: "Connect Instagram first." }, 400); const n = await numbers(s.ig_id, t); await health(true, t, s); await rpc("ig_tasks"); return J({ ok: true, ...n }); }
    if (b.action === "person") { // who is behind a username, so the right person gets the invite. Instagram shows only business and creator pages here.
      const name = String(b.name ?? "").toLowerCase(), s = await settings(), t = await rpc("ig_token"); if (!t || !s.ig_id) return J({ error: "Connect Instagram first." }, 400);
      if (!/^[a-z0-9._]{1,30}$/.test(name)) return J({ error: "That is not an Instagram username." }, 400);
      try {
        const d = (await ig(s.ig_id, t, { q: { fields: `business_discovery.username(${name}){username,name,profile_picture_url,followers_count,media_count}` } })).business_discovery;
        return J({ found: true, username: d.username, name: d.name ?? "", picture: d.profile_picture_url ?? "", followers: d.followers_count ?? null, posts: d.media_count ?? null });
      } catch (e) { const code = (e as IgError).code; if (code !== 110) console.error("person", code, (e as Error).message); return J({ found: false, unsure: code !== 110 }); }
    }
    if (b.action === "inbox") { // asks Meta to send messages here, and says what is still missing
      const s = await settings(), t = await rpc("ig_token"); if (!t || !s.ig_id) return J({ error: "Connect Instagram first." }, 400);
      if (!secrets().length) return J({ error: "Add your Meta app secret in Supabase first, under Edge Functions, Secrets. Name it WA_APP_SECRET." }, 400);
      try { await ig(`${s.ig_id}/subscribed_apps`, t, { post: { subscribed_fields: "messages,comments" } }).catch(() => ig(`${s.ig_id}/subscribed_apps`, t, { post: { subscribed_fields: "messages" } })); } catch (e) { return J({ error: "Meta did not accept it: " + (e as Error).message }, 400); }
      return J({ ok: true });
    }
    if (b.action === "message") {
      const to = String(b.to ?? ""), text = String(b.text ?? "").trim(), s = await settings(), t = await rpc("ig_token"); if (!t || !s.ig_id) return J({ error: "Connect Instagram first." }, 400);
      if (!/^\d{5,30}$/.test(to) || !text || new TextEncoder().encode(text).length > 1000) return J({ error: "Write a message first, up to 1,000 letters." }, 400);
      if (await rpc("ig_dm_open", { p_igsid: to }) !== true) return J({ error: "Their last message is over 24 hours old, so Instagram does not allow this reply." }, 400);
      const m = await tell(s.ig_id, t, to, text), mid = String(m.message_id ?? crypto.randomUUID()); await rpc("ig_dm_mine", { p_mid: mid, p_igsid: to, p_body: text });
      if (who.role === "helper") await db.from("ig_messages").update({ sent_by: who.name }).eq("mid", mid); await rpc("ig_tasks"); return J({ ok: true });
    }
    return J({ error: "bad request" }, 400);
  } catch (e) { console.error((e as Error).message); return J({ error: "That did not work: " + (e as Error).message }, 500); }
}
Deno.serve(handle);
