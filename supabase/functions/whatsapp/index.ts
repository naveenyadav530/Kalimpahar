// WhatsApp automatic replies for Kalimpahar.
// Meta calls this for every message. The reply words live in the database, so they can be changed from the dashboard.
// Secrets, set in Supabase and never in this file: WA_TOKEN, WA_APP_SECRET, WA_VERIFY_TOKEN
import { createClient } from "npm:@supabase/supabase-js@2";

const env = (k: string) => Deno.env.get(k) ?? "";
const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
const ALLOWED = ["https://kalimpahar.com", "https://www.kalimpahar.com", "https://kalimpahar.netlify.app", "https://kalimpahar.yadavnaveen3011.workers.dev"];
const cors = (r: Request) => {
  const o = r.headers.get("origin") ?? "";
  return { "Access-Control-Allow-Origin": ALLOWED.includes(o) ? o : ALLOWED[0], "Access-Control-Allow-Headers": "authorization, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" };
};

// both sides are hashed first, so the comparison always takes the same time
async function same(a: string, b: string) {
  const h = async (s: string) => new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)));
  const [x, y] = await Promise.all([h(a), h(b)]);
  return x.reduce((d, v, i) => d | (v ^ y[i]), 0) === 0;
}
async function signedByMeta(raw: string, header: string) {
  const secret = env("WA_APP_SECRET");
  if (!secret) return false;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(raw)));
  return same("sha256=" + [...mac].map((b) => b.toString(16).padStart(2, "0")).join(""), header);
}
async function send(phoneId: string, to: string, body: string) {
  try {
    const r = await fetch(`https://graph.facebook.com/${env("WA_VERSION") || "v24.0"}/${phoneId}/messages`, {
      method: "POST", signal: AbortSignal.timeout(10000),
      headers: { Authorization: `Bearer ${env("WA_TOKEN")}`, "Content-Type": "application/json" },
      body: JSON.stringify({ messaging_product: "whatsapp", to, type: "text", text: { body, preview_url: true } }),
    });
    const j = await r.json().catch(() => ({}));
    return r.ok ? { id: j.messages?.[0]?.id ?? null, error: null } : { id: null, error: String(j.error?.message ?? `Error ${r.status}`) };
  } catch (e) { return { id: null, error: String((e as Error).message) }; }
}
// deno-lint-ignore no-explicit-any
const words = (m: any): string => m.text?.body ?? m.button?.text ?? m.interactive?.button_reply?.title ?? m.interactive?.list_reply?.title ?? `(sent ${m.type ?? "something"})`;

export async function handle(req: Request): Promise<Response> {
  const url = new URL(req.url);
  if (req.method === "OPTIONS") return new Response(null, { headers: cors(req) });
  if (req.method === "GET") { // Meta checks the address once
    const t = env("WA_VERIFY_TOKEN");
    const ok = !!t && url.searchParams.get("hub.mode") === "subscribe" && await same(url.searchParams.get("hub.verify_token") ?? "", t);
    return ok ? new Response(url.searchParams.get("hub.challenge") ?? "", { headers: { "Content-Type": "text/plain" } }) : new Response("Not allowed", { status: 403 });
  }
  if (req.method !== "POST") return new Response("Not allowed", { status: 405 });
  const raw = await req.text();

  const auth = req.headers.get("authorization");
  if (auth) { // Naveen, or someone he lets answer, from the dashboard
    const J = (o: unknown, status = 200) => Response.json(o, { status, headers: cors(req) });
    const me = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), { global: { headers: { Authorization: auth } } });
    const { data: who } = await me.rpc("who_am_i");
    if (who?.role !== "owner" && who?.role !== "helper") return J({ error: "not allowed" }, 403);
    let phone = "", text = "";
    try { const b = JSON.parse(raw); phone = String(b.phone ?? ""); text = String(b.text ?? "").trim(); } catch { /* handled below */ }
    if (!/^\d{8,15}$/.test(phone) || !text || text.length > 4096) return J({ error: "Write a message first." }, 400);
    const [{ data: chat }, { data: id }] = await Promise.all([db.from("wa_chats").select("last_in").eq("phone", phone).maybeSingle(), db.from("settings").select("value").eq("key", "wa_phone_id").maybeSingle()]);
    if (!chat) return J({ error: "That chat was not found." }, 404);
    if (!id?.value || !env("WA_TOKEN")) return J({ error: "WhatsApp is not connected yet." }, 400);
    if (Date.now() - +new Date(chat.last_in) > 864e5) return J({ error: "Their last message is over 24 hours old, so WhatsApp does not allow this reply." }, 400);
    const s = await send(id.value, phone, text);
    await db.rpc("wa_sent", { p_phone: phone, p_body: text, p_reply_id: null, p_wamid: s.id, p_error: s.error, p_me: true });
    if (who.role === "helper" && s.id) await db.from("wa_messages").update({ sent_by: who.name }).eq("wamid", s.id);
    return s.error ? J({ error: s.error }, 502) : J({ ok: true });
  }

  if (!await signedByMeta(raw, req.headers.get("x-hub-signature-256") ?? "")) return new Response("Not allowed", { status: 403 });
  // deno-lint-ignore no-explicit-any
  let body: any; try { body = JSON.parse(raw); } catch { return new Response("ok"); }
  let failed = false;
  for (const e of body.entry ?? []) for (const c of e.changes ?? []) {
    const v = c.value ?? {}, phoneId = String(v.metadata?.phone_number_id ?? "");
    if (c.field !== "messages" || !/^\d+$/.test(phoneId)) continue;
    for (const m of v.messages ?? []) {
      if (m.type === "reaction" || !/^\d{8,15}$/.test(String(m.from))) continue;
      const name = v.contacts?.find((x: { wa_id: string }) => x.wa_id === m.from)?.profile?.name ?? "";
      const { data, error } = await db.rpc("wa_incoming", { p_wamid: m.id, p_phone: m.from, p_name: name, p_body: words(m), p_phone_id: phoneId });
      if (error) { console.error("save failed", error.message); failed = true; continue; }
      if (!data?.reply) continue;
      const s = await send(phoneId, m.from, data.reply);
      await db.rpc("wa_sent", { p_phone: m.from, p_body: data.reply, p_reply_id: data.id, p_wamid: s.id, p_error: s.error, p_me: false });
    }
  }
  return new Response(failed ? "try again" : "ok", { status: failed ? 500 : 200 }); // on 500 Meta sends it again; saved messages are not answered twice
}
Deno.serve(handle);
