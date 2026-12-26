// Yerel test sunucusu: Supabase'in uygulamanın kullandığı uçlarını gerçek Postgres üstünde taklit eder.
// Çalıştır: tests/pg.sh && bun tests/server.ts   (http://127.0.0.1:8787)
import { SQL } from 'bun';
import { convert } from '../scripts/import-city.mjs';
import { cityA, cityB } from './fixture.mjs';

const db = new SQL('postgres://postgres@127.0.0.1:55432/semtdas', { max: 8 });
const root = new URL('../app/src/main/assets/www/', import.meta.url).pathname;
const files = new Map<string, Uint8Array>(); const tokens = new Map<string, string>(); const codes = new Map<string, string>();
const confirm = process.env.CONFIRM !== '0';
const J = (b: any, status = 200) => new Response(b === undefined ? null : JSON.stringify(b), { status, headers: { 'content-type': 'application/json' } });
const err = (status: number, error_code: string) => J({ code: status, error_code, msg: error_code }, status);
const session = (uid: string) => { const access_token = crypto.randomUUID(), refresh_token = 'r' + crypto.randomUUID(); tokens.set(access_token, uid); tokens.set(refresh_token, uid); return J({ access_token, refresh_token, expires_in: 3600, user: { id: uid } }); };
const types = new Map((await db.unsafe(`select p.proname, coalesce(json_object_agg(a.n, format_type(a.t, null)) filter (where a.n is not null), '{}') args from pg_proc p
  left join lateral unnest(p.proargnames, p.proargtypes::oid[]) a(n, t) on true where p.pronamespace = 'public'::regnamespace group by p.oid, p.proname`)).map((r: any) => [r.proname, r.args]));

for (const c of [cityA, cityB]) {
  const d = convert(c as any); const [{ r: id }] = await db.unsafe('select public.admin_import_city($1::text::jsonb) r', [JSON.stringify(d.city)]);
  await db.unsafe('select public.admin_import_neighborhoods($1, $2::text::jsonb)', [id, JSON.stringify(d.neighborhoods)]);
  await db.unsafe('select public.admin_import_venues($1, $2::text::jsonb)', [id, JSON.stringify(d.venues)]);
}

// Android'de sayfa başka adresten (appassets) geldiği için sunucu, Supabase gibi CORS başlığı döndürmeli.
const open = (r: Response) => { for (const k of ['origin', 'headers', 'methods']) r.headers.set('access-control-allow-' + k, k === 'headers' ? 'authorization, apikey, content-type' : k === 'methods' ? 'GET, POST, PUT, DELETE' : '*'); return r; };
Bun.serve({ port: 8787, hostname: '127.0.0.1', fetch: async (req) => open(req.method === 'OPTIONS' ? new Response(null, { status: 204 }) : await answer(req)) });
async function answer(req: Request): Promise<Response> {
  const u = new URL(req.url), p = u.pathname, uid = tokens.get((req.headers.get('authorization') ?? '').replace('Bearer ', ''));
  if (p === '/config.js') return new Response(`window.SEMTDAS_CONFIG={supabaseUrl:'http://127.0.0.1:8787',supabaseKey:'yerel'}`, { headers: { 'content-type': 'text/javascript' } });
  if (p === '/test/code') return new Response(codes.get(u.searchParams.get('email')!) ?? '');
  if (p === '/test/sor') return J(await db.unsafe(await req.text()));
  if (p === '/test/sql') { await db.unsafe(await req.text()); return new Response('ok'); }
  if (p.startsWith('/auth/v1/')) {
    const b: any = req.method === 'GET' ? {} : await req.json().catch(() => ({})), what = p.slice(9);
    const [user] = b.email ? await db.unsafe('select * from auth.users where email = $1', [b.email]) : [];
    if (what === 'signup') {
      if (user) return J({ id: crypto.randomUUID(), identities: [] });
      const [n] = await db.unsafe('insert into auth.users (email, encrypted_password, email_confirmed_at) values ($1, $2, $3) returning id', [b.email, b.password, confirm ? null : new Date()]);
      if (!confirm) return session(n.id);
      codes.set(b.email, '123456'); return J({ id: n.id, identities: [{}], confirmation_sent_at: new Date() });
    }
    if (what === 'verify') { if (!user || codes.get(b.email) !== b.token) return err(403, 'otp_expired'); codes.delete(b.email); await db.unsafe('update auth.users set email_confirmed_at = now() where id = $1', [user.id]); return session(user.id); }
    if (what === 'token' && u.searchParams.get('grant_type') === 'password') return !user || user.encrypted_password !== b.password ? err(400, 'invalid_credentials') : !user.email_confirmed_at ? err(400, 'email_not_confirmed') : session(user.id);
    if (what === 'token') { const id = tokens.get(b.refresh_token); if (!id) return err(400, 'refresh_token_not_found'); tokens.delete(b.refresh_token); return session(id); }
    if (what === 'recover' || what === 'resend') { codes.set(b.email, '654321'); return J({}); }
    if (what === 'user') { if (!uid) return err(401, 'no_authorization'); await db.unsafe('update auth.users set encrypted_password = $1 where id = $2', [b.password, uid]); return J({}); }
    if (what === 'logout') return new Response(null, { status: 204 });
  }
  if (p.startsWith('/rest/v1/rpc/')) {
    // Oturumsuz istek "anon" rolüyle çalışır (telefonun arka plan bildirim sorgusu); süresi dolmuş anahtar 401 alır.
    if (!uid && req.headers.get('authorization')) return J({ code: 'PGRST301', message: 'JWT expired' }, 401);
    const fn = p.slice(13), args = types.get(fn) as any, body = await req.json();
    if (!args || Object.keys(body).some((k) => !(k in args))) return J({ code: 'PGRST202', message: `fonksiyon yok: ${fn}(${Object.keys(body)})` }, 404);
    try {
      return await db.begin(async (tx) => {
        await tx.unsafe(`select set_config('request.jwt.claims', $1, true)`, [uid ? JSON.stringify({ sub: uid }) : '']); await tx.unsafe(`set local role ${uid ? 'authenticated' : 'anon'}`);
        const list = Object.keys(body).map((k) => `${k} => (select ${k} from json_to_record($1::text::json) as x(${k} ${args[k]}))`).join(', ');
        const [r] = await tx.unsafe(`select public.${fn}(${list}) r`, list ? [JSON.stringify(body)] : []);
        return r.r === null || r.r === '' ? new Response(null, { status: 204 }) : J(r.r);
      });
    } catch (e: any) { if (e.errno !== 'P0001') console.error(fn, e.message); return J({ code: e.errno, message: e.message }, 400); }
  }
  if (p.startsWith('/storage/v1/object/')) {
    const name = p.slice(19);
    if (name.startsWith('public/photos/')) { const f = files.get(name.slice(14)); return f ? new Response(f, { headers: { 'content-type': 'image/jpeg' } }) : new Response(null, { status: 404 }); }
    if (!uid) return err(401, 'unauthorized');
    if (name.startsWith('authenticated/dogrulama/')) { const f = files.get(name.slice(14)); const [m] = await db.unsafe('select 1 from private.moderators where user_id = $1', [uid]); return f && (m || name.startsWith(`authenticated/dogrulama/${uid}/`)) ? new Response(f, { headers: { 'content-type': 'image/jpeg' } }) : err(400, 'not_found'); }
    if (name === 'dogrulama' && req.method === 'DELETE') { const b: any = await req.json(); for (const x of b.prefixes) files.delete('dogrulama/' + x); return J([]); }
    if (name.startsWith(`dogrulama/${uid}/`)) { files.set(name, new Uint8Array(await req.arrayBuffer())); return J({ Key: name }); }
    if (req.method === 'DELETE') { const b: any = await req.json(); for (const x of b.prefixes) files.delete(x); return J([]); }
    if (req.headers.get('content-type') !== 'image/jpeg' || !name.startsWith(`photos/${uid}/`)) return err(403, 'forbidden');
    files.set(name.slice(7), new Uint8Array(await req.arrayBuffer())); return J({ Key: name });
  }
  const f = Bun.file(root + (p === '/' ? 'index.html' : decodeURIComponent(p.slice(1))));
  return (await f.exists()) ? new Response(f) : new Response(null, { status: 404 });
}
console.log('hazır');
