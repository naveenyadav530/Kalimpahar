// Lets Naveen give someone in his team their own sign-in, and take it away again. Only he can call this.
// It returns a one-time link. The person opens it and chooses their own password, so nobody else ever knows it.
import { createClient } from "npm:@supabase/supabase-js@2";

const env = (k: string) => Deno.env.get(k) ?? "";
const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });
const ALLOWED = ["https://kalimpahar.com", "https://www.kalimpahar.com", "https://kalimpahar.netlify.app", "https://kalimpahar.yadavnaveen3011.workers.dev"];
const cors = (r: Request) => {
  const o = r.headers.get("origin") ?? "";
  return { "Access-Control-Allow-Origin": ALLOWED.includes(o) ? o : ALLOWED[0], "Access-Control-Allow-Headers": "authorization, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" };
};
const owner = async (id: string) => { const { data, error } = await db.from("admins").select("user_id").eq("user_id", id); if (error) throw Error(error.message); return data.length > 0; };
const forget = async (id: string | null) => { if (id && !await owner(id)) { const { error } = await db.auth.admin.deleteUser(id); if (error) console.error("forget", error.message); } };

export async function handle(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors(req) });
  const J = (o: unknown, status = 200) => Response.json(o, { status, headers: { ...cors(req), "Cache-Control": "no-store" } });
  const auth = req.headers.get("authorization");
  if (req.method !== "POST" || !auth) return J({ error: "not allowed" }, 403);
  try {
    const { data: admin } = await createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), { global: { headers: { Authorization: auth } } }).rpc("is_admin");
    if (admin !== true) return J({ error: "not allowed" }, 403);
    const b = JSON.parse((await req.text()).slice(0, 2000)), id = String(b.id ?? "");
    if (!/^[0-9a-f-]{36}$/.test(id)) return J({ error: "bad request" }, 400);
    const { data: p, error: e } = await db.from("team").select("id,name,email,active,user_id").eq("id", id).maybeSingle();
    if (e) throw Error(e.message);
    if (!p) return J({ error: "That person was not found." }, 404);

    if (b.action === "stop") { // the switch goes off first, so it works at once even if the rest fails
      const { error } = await db.from("team").update({ access: false, user_id: null }).eq("id", id); if (error) throw Error(error.message);
      await forget(p.user_id); return J({ ok: true });
    }
    if (b.action === "link") {
      const email = String(p.email).trim().toLowerCase();
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return J({ error: "Add their email first." }, 400);
      if (!p.active) return J({ error: "Tick “Working with me now” for this person first." }, 400);
      let r = await db.auth.admin.generateLink({ type: "invite", email }); // makes the sign-in. Nothing is emailed.
      if (r.error) r = await db.auth.admin.generateLink({ type: "recovery", email }); // they already have one, so this lets them choose a new password
      if (r.error || !r.data.user) return J({ error: "Supabase did not make the link: " + (r.error?.message ?? "no answer") }, 400);
      const u = r.data.user.id;
      if (await owner(u)) return J({ error: "That is your own sign-in email. Use their email instead." }, 400);
      const { error } = await db.from("team").update({ access: true, user_id: u }).eq("id", id);
      if (error) return J({ error: error.code === "23505" ? "Someone else in your team uses that email." : "That did not save." }, 400);
      if (p.user_id !== u) await forget(p.user_id);
      return J({ ok: true, type: r.data.properties.verification_type, token: r.data.properties.hashed_token });
    }
    return J({ error: "bad request" }, 400);
  } catch (x) { console.error((x as Error).message); return J({ error: "That did not work. Try again." }, 500); }
}
Deno.serve(handle);
