// Accounts for homestay owners. They sign in with their mobile number and a password, so no email or paid SMS is needed.
// "join" is open to everyone. "link" and "stop" are only for Naveen.
// Supabase needs an email for a password sign-in, so each number gets an address that nothing is ever sent to.
import { createClient } from "npm:@supabase/supabase-js@2";

const env = (k: string) => Deno.env.get(k) ?? "";
const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });
const ALLOWED = ["https://kalimpahar.com", "https://www.kalimpahar.com", "https://kalimpahar.yadavnaveen3011.workers.dev"];
const cors = (r: Request) => {
  const o = r.headers.get("origin") ?? "";
  return { "Access-Control-Allow-Origin": ALLOWED.includes(o) ? o : ALLOWED[0], "Access-Control-Allow-Headers": "authorization, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" };
};
const mail = (phone: string) => phone + "@homestays.kalimpahar.com";
const scramble = async (t: string) => [...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(t + env("SUPABASE_SERVICE_ROLE_KEY"))))].slice(0, 12).map((b) => b.toString(16).padStart(2, "0")).join("");
const must = <T>(r: { data: T; error: { message: string } | null }) => { if (r.error) throw Error(r.error.message); return r.data; };
const forget = async (id: string | null) => {
  if (!id) return;
  if ((must(await db.from("admins").select("user_id").eq("user_id", id)) as unknown[]).length) throw Error("that is the owner of the shop");
  const { error } = await db.auth.admin.deleteUser(id); if (error && !/not found/i.test(error.message)) throw Error(error.message);
};
// Makes the sign-in. If an address is taken but no homestay uses it, someone typed it into Supabase by hand, so it is cleared first.
async function make(phone: string, password: string, name: string) {
  const add = () => db.auth.admin.createUser({ email: mail(phone), password, email_confirm: true, user_metadata: { name }, app_metadata: { kind: "homestay" } });
  let r = await add();
  if (r.error && /already|exists/i.test(r.error.message)) {
    const l = await db.auth.admin.generateLink({ type: "recovery", email: mail(phone) });
    const id = l.data?.user?.id; if (!id) throw Error(r.error.message);
    if ((must(await db.from("stay_owners").select("id").eq("user_id", id)) as unknown[]).length) throw Error("in use");
    await forget(id); r = await add();
  }
  return r;
}

export async function handle(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors(req) });
  const J = (o: unknown, status = 200) => Response.json(o, { status, headers: { ...cors(req), "Cache-Control": "no-store" } });
  if (req.method !== "POST") return J({ error: "not allowed" }, 403);
  try {
    let b: Record<string, unknown>; try { b = JSON.parse((await req.text()).slice(0, 3000)); } catch { return J({ error: "bad request" }, 400); }

    if (b.action === "join") {
      const name = String(b.name ?? "").trim().replace(/\s+/g, " "), phone = String(b.phone ?? ""), password = String(b.password ?? "");
      if (b.website) return J({ ok: true }); // a hidden box that only robots fill
      if (name.length < 2 || name.length > 80) return J({ error: "Write your name." }, 400);
      if (!/^[6-9]\d{9}$/.test(phone)) return J({ error: "Write your 10-digit mobile number." }, 400);
      if (password.length < 8 || password.length > 72) return J({ error: "The password needs at least 8 letters or numbers." }, 400);
      if (password.includes(phone) || /^(.)\1+$/.test(password) || /^(12345678\d*|password\d*)$/i.test(password)) return J({ error: "That password is too easy to guess. Choose another one." }, 400);
      const ip = (req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim() || "none";
      if (must(await db.rpc("owner_try", { p_who: await scramble(ip) })) !== true) return J({ error: "Too many people joined just now. Try again in an hour." }, 429);
      if ((must(await db.from("stay_owners").select("id").eq("phone", phone)) as unknown[]).length) return J({ error: "This number already has an account. Sign in, or ask us for a new password.", have: true }, 409);
      const r = await make(phone, password, name);
      if (r.error || !r.data.user) return J({ error: /weak|leaked|pwned/i.test(r.error?.message ?? "") ? "That password is too easy to guess. Choose another one." : "That did not work. Try again." }, 400);
      const { error } = await db.from("stay_owners").insert({ user_id: r.data.user.id, name, phone });
      if (error) { await forget(r.data.user.id); return J({ error: "That did not work. Try again." }, 400); }
      return J({ ok: true });
    }

    const auth = req.headers.get("authorization"); if (!auth) return J({ error: "not allowed" }, 403);
    const { data: admin } = await createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), { global: { headers: { Authorization: auth } } }).rpc("is_admin");
    if (admin !== true) return J({ error: "not allowed" }, 403);

    if (b.action === "stop") {
      const o = must(await db.from("stay_owners").select("id,user_id").eq("id", String(b.id)).maybeSingle()) as { id: string; user_id: string | null } | null;
      if (!o) return J({ error: "That owner was not found." }, 404);
      must(await db.from("stay_owners").update({ blocked: true }).eq("id", o.id).select("id")); // this works at once, even if the rest fails
      await forget(o.user_id); return J({ ok: true });
    }
    if (b.action === "link") { // for an owner who is here already, or for a homestay that has no account yet
      type O = { id: string; user_id: string | null; name: string; phone: string; phone_ok: boolean; stay_id: string | null };
      const cols = "id,user_id,name,phone,phone_ok,stay_id"; let o: O | null = null;
      if (b.stay) {
        const s = must(await db.from("stays").select("id,name,owner_name,owner_phone").eq("id", String(b.stay)).maybeSingle()) as { id: string; name: string; owner_name: string; owner_phone: string } | null;
        if (!s) return J({ error: "That homestay was not found." }, 404);
        if (!s.owner_phone) return J({ error: "Add the owner’s WhatsApp number to this homestay first." }, 400);
        o = must(await db.from("stay_owners").select(cols).eq("stay_id", s.id).maybeSingle()) as O | null;
        if (!o) {
          o = must(await db.from("stay_owners").select(cols).eq("phone", s.owner_phone).maybeSingle()) as O | null;
          if (o?.stay_id) return J({ error: "This number already looks after another homestay. One account can have one homestay for now." }, 400);
          if (!o) o = must(await db.from("stay_owners").insert({ name: s.owner_name.trim().length > 1 ? s.owner_name.trim() : s.name, phone: s.owner_phone }).select(cols).single()) as O;
        }
        b.link = s.id;
        // someone may have joined with this number before it was checked. Nothing they typed may stay with the real owner
        if (!o.phone_ok) must(await db.from("stay_owners").update({ name: s.owner_name.trim().length > 1 ? s.owner_name.trim() : s.name, form: {}, form_at: null, sent: null, sent_at: null, state: "new", reply: "", agreed_pct: null, agreed_at: null }).eq("id", o.id).select("id"));
      } else o = must(await db.from("stay_owners").select(cols).eq("id", String(b.id)).maybeSingle()) as O | null;
      if (!o) return J({ error: "That owner was not found." }, 404);
      // Until the number is checked, someone else may have signed up with it. A new sign-in shuts them out.
      let uid = o.user_id;
      if (!uid || !o.phone_ok) {
        await forget(uid);
        const r = await make(o.phone, crypto.randomUUID() + crypto.randomUUID().slice(0, 30), o.name);
        if (r.error || !r.data.user) return J({ error: "Supabase did not make the sign-in. Try again." }, 400);
        uid = r.data.user.id;
      }
      const r = await db.auth.admin.generateLink({ type: "recovery", email: mail(o.phone) }); // nothing is emailed
      if (r.error || r.data.user?.id !== uid) return J({ error: "Supabase did not make the link. Try again." }, 400);
      must(await db.from("stay_owners").update({ user_id: uid, phone_ok: true, blocked: false, ...(b.link ? { stay_id: b.link } : {}) }).eq("id", o.id).select("id"));
      const now = must(await db.from("stay_owners").select("name").eq("id", o.id).single()) as { name: string };
      return J({ ok: true, token: r.data.properties.hashed_token, phone: o.phone, name: now.name });
    }
    return J({ error: "bad request" }, 400);
  } catch (x) { console.error((x as Error).message); return J({ error: "That did not work. Try again." }, 500); }
}
Deno.serve(handle);
