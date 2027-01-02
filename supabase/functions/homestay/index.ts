// Accounts for homestay owners. They log in with their mobile number and a password, so no email or paid SMS is needed.
// An owner may also give an email and log in with that. Nobody checks that it is theirs, so it is only a second name for the same account.
// "join" and "login" are open to everyone. "link" and "stop" are only for Naveen.
// Supabase needs an email for a password log-in, so each number gets an address that nothing is ever sent to. The owner's own email is never used for it:
// otherwise someone could sign up with the email of a person in Naveen's team, and later get that person's access.
import { createClient } from "npm:@supabase/supabase-js@2";

const env = (k: string) => Deno.env.get(k) ?? "";
const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });
const ALLOWED = ["https://admin.kalimpahar.com", "https://kalimpahar.com", "https://www.kalimpahar.com"];
const cors = (r: Request) => {
  const o = r.headers.get("origin") ?? "";
  return { "Access-Control-Allow-Origin": ALLOWED.includes(o) ? o : ALLOWED[0], "Access-Control-Allow-Headers": "authorization, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" };
};
const mail = (phone: string) => phone + "@homestays.kalimpahar.com";
const isMail = (v: string) => v.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(v);
// where a request comes from, scrambled before it is kept. It can be faked, so each limit in the database also counts without it
const from = (r: Request) => scramble((r.headers.get("x-forwarded-for") ?? "").split(",")[0].trim() || "none");
const scramble = async (t: string) => [...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(t + env("SUPABASE_SERVICE_ROLE_KEY"))))].slice(0, 12).map((b) => b.toString(16).padStart(2, "0")).join("");
// until supabase/33_one_log_in.sql is in the database, everything works except logging in with an email
const notYet = (e: unknown) => ["42703", "PGRST202", "PGRST204"].includes((e as { code?: string } | null)?.code ?? "");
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

    // Log in with an email. The answer is the same whether the email is unknown or the password is wrong, so nobody can find out who has an account.
    if (b.action === "login") {
      const email = String(b.email ?? "").trim().toLowerCase(), password = String(b.password ?? ""), no = () => J({ error: "no match" }, 400);
      if (!isMail(email) || !password || password.length > 72) return no();
      const acct = await scramble(email);
      const tries = await db.rpc("login_try", { p_who: await from(req), p_acct: acct }); if (notYet(tries.error)) return no();
      if (must(tries) !== true) return J({ error: "Too many tries. Wait a few minutes, then try again." }, 429);
      const o = must(await db.from("stay_owners").select("phone").eq("email", email).eq("blocked", false).maybeSingle()) as { phone: string } | null;
      const own = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), { auth: { persistSession: false } });
      const { data, error } = await own.auth.signInWithPassword({ email: mail(o?.phone ?? "0000000000"), password }); // an unknown email takes as long as a known one
      if (error && !(error.status && error.status >= 400 && error.status < 429)) return J({ error: "That did not work. Try again in a few minutes." }, error.status === 429 ? 429 : 503);
      if (error || !o || !data.session) return no();
      await db.rpc("login_try", { p_who: "", p_acct: acct, p_ok: true }); // the count for this email starts again
      return J({ access_token: data.session.access_token, refresh_token: data.session.refresh_token });
    }
    if (b.action === "join") {
      const name = String(b.name ?? "").trim().replace(/\s+/g, " "), phone = String(b.phone ?? ""), password = String(b.password ?? ""), email = String(b.email ?? "").trim().toLowerCase();
      if (b.website) return J({ ok: true }); // a hidden box that only robots fill
      if (name.length < 2 || name.length > 80) return J({ error: "Write your name." }, 400);
      if (!/^[6-9]\d{9}$/.test(phone)) return J({ error: "Write your 10-digit mobile number." }, 400);
      if (email && !isMail(email)) return J({ error: "Check the email address, or leave it empty." }, 400);
      if (password.length < 8 || password.length > 72) return J({ error: "The password needs at least 8 letters or numbers." }, 400);
      if (password.includes(phone) || /^(.)\1+$/.test(password) || /^(12345678\d*|password\d*)$/i.test(password)) return J({ error: "That password is too easy to guess. Choose another one." }, 400);
      if (must(await db.rpc("owner_try", { p_who: await from(req) })) !== true) return J({ error: "Too many people joined just now. Try again in an hour." }, 429);
      if ((must(await db.from("stay_owners").select("id").eq("phone", phone)) as unknown[]).length) return J({ error: "This number already has an account. Log in, or ask us for a new password.", have: true }, 409);
      const same = await db.from("stay_owners").select("id").eq("email", email);
      if (email && !notYet(same.error) && (must(same) as unknown[]).length) return J({ error: "This email already has an account. Log in, or use another email.", have: true }, 409);
      const r = await make(phone, password, name);
      if (r.error || !r.data.user) return J({ error: /weak|leaked|pwned/i.test(r.error?.message ?? "") ? "That password is too easy to guess. Choose another one." : "That did not work. Try again." }, 400);
      const row = { user_id: r.data.user.id, name, phone }; let { error } = await db.from("stay_owners").insert({ ...row, email: email || null });
      if (notYet(error)) ({ error } = await db.from("stay_owners").insert(row));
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
        if (!o.phone_ok) {
          const blank = { name: s.owner_name.trim().length > 1 ? s.owner_name.trim() : s.name, form: {}, form_at: null, sent: null, sent_at: null, state: "new", reply: "", agreed_pct: null, agreed_at: null }, u = await db.from("stay_owners").update({ ...blank, email: null }).eq("id", o.id).select("id");
          must(notYet(u.error) ? await db.from("stay_owners").update(blank).eq("id", o.id).select("id") : u);
        }
      } else o = must(await db.from("stay_owners").select(cols).eq("id", String(b.id)).maybeSingle()) as O | null;
      if (!o) return J({ error: "That owner was not found." }, 404);
      // Until the number is checked, someone else may have signed up with it. A new sign-in shuts them out.
      let uid = o.user_id;
      if (!uid || !o.phone_ok) {
        await forget(uid);
        const r = await make(o.phone, crypto.randomUUID() + crypto.randomUUID().slice(0, 30), o.name);
        if (r.error || !r.data.user) return J({ error: "Supabase did not make the log-in. Try again." }, 400);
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
