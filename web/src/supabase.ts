// Supabase'in REST uçlarını doğrudan kullanan küçük istemci (ek kütüphane yok).
import { AppError } from './errors';
import { mark } from './net';
import type { Backend } from './types';

const thumb = (path: string) => path.replace(/\.jpg$/, '_k.jpg');
type Session = { access_token: string; refresh_token: string; expires_at: number };
const KEY = 'semtdas.session', NOTICE = 'semtdas.bildirim';
// Yavaş mobil ağda 400 KB'lık fotoğraf 20 saniyeyi geçebilir.
const UPLOAD = 90000;

export class Supabase implements Backend {
  demo = false;
  private s: Session | null = null;
  private refreshing: Promise<void> | null = null;

  constructor(private url: string, private key: string, private onSignedOut: () => void) {
    this.url = url.replace(/\/+$/, '');
    try { this.s = JSON.parse(localStorage.getItem(KEY) || 'null'); } catch { this.s = null; }
  }

  private store(s: Session | null) {
    this.s = s;
    try { s ? localStorage.setItem(KEY, JSON.stringify(s)) : localStorage.removeItem(KEY); } catch { /* özel mod */ }
  }
  private take(j: any) {
    this.store({ access_token: j.access_token, refresh_token: j.refresh_token, expires_at: Date.now() + (j.expires_in ?? 3600) * 1000 });
  }

  private async http(path: string, init: { method?: string; body?: any; type?: string; token?: string | null; wait?: number } = {}) {
    const headers: Record<string, string> = { apikey: this.key };
    if (init.token) headers.Authorization = `Bearer ${init.token}`;
    if (init.body !== undefined) headers['Content-Type'] = init.type ?? 'application/json';
    let res: Response, text: string;
    try {
      res = await fetch(this.url + path, {
        method: init.method ?? 'POST', headers, signal: AbortSignal.timeout(init.wait ?? 20000),
        body: init.body === undefined ? undefined : init.type ? init.body : JSON.stringify(init.body),
      });
      text = await res.text();
    } catch { mark(false); throw new AppError('offline'); }
    mark(true);
    let json: any = null;
    try { json = text ? JSON.parse(text) : null; } catch { /* boş ya da düz metin */ }
    if (!res.ok) {
      if (res.status === 401) throw new AppError('unauthorized');
      // Kurallar P0001 koduyla, oturum hataları error_code ile gelir.
      throw new AppError(json?.code === 'P0001' ? json.message : json?.error_code ?? 'unknown', res.status);
    }
    return json;
  }

  private async refresh(force = false) {
    if (!this.s) throw new AppError('not_signed_in');
    if (!force && this.s.expires_at - Date.now() > 60000) return;
    this.refreshing ??= (async () => {
      try {
        this.take(await this.http('/auth/v1/token?grant_type=refresh_token', { body: { refresh_token: this.s!.refresh_token } }));
      } catch (e) {
        // Ağ koptuysa ya da sunucu geçici olarak yanıt veremiyorsa oturum korunur; yalnızca gerçekten geçersizse çıkılır.
        if (e instanceof AppError && (e.code === 'offline' || e.status >= 500 || e.status === 429)) throw new AppError(e.code === 'offline' ? 'offline' : 'unknown', e.status);
        this.store(null); this.onSignedOut();
        throw new AppError('not_signed_in');
      } finally { this.refreshing = null; }
    })();
    return this.refreshing;
  }
  private async authed(path: string, init: { method?: string; body?: any; type?: string; wait?: number } = {}) {
    await this.refresh();
    try { return await this.http(path, { ...init, token: this.s!.access_token }); }
    catch (e) {
      if (!(e instanceof AppError) || e.code !== 'unauthorized') throw e;
      await this.refresh(true);
      return this.http(path, { ...init, token: this.s!.access_token });
    }
  }

  signedIn() { return !!this.s; }
  async signUp(email: string, password: string) {
    const j = await this.http('/auth/v1/signup', { body: { email, password } });
    if (j?.access_token) { this.take(j); return 'in' as const; }
    // Supabase, kayıtlı bir adreste hata yerine kimliksiz bir yanıt döndürür.
    if (Array.isArray(j?.identities) && !j.identities.length) throw new AppError('user_already_exists');
    return 'code' as const;
  }
  async signIn(email: string, password: string) { this.take(await this.http('/auth/v1/token?grant_type=password', { body: { email, password } })); }
  async verify(type: 'signup' | 'recovery', email: string, code: string) { this.take(await this.http('/auth/v1/verify', { body: { type, email, token: code } })); }
  async resend(email: string) { await this.http('/auth/v1/resend', { body: { type: 'signup', email } }); }
  async recover(email: string) { await this.http('/auth/v1/recover', { body: { email } }); }
  async setPassword(password: string) { await this.authed('/auth/v1/user', { method: 'PUT', body: { password } }); }
  async signOutOthers() { await this.authed('/auth/v1/logout?scope=others'); }
  async noticeOn() { await this.noticeOff().catch(() => {}); const token = await this.rpc('notify_on') as string; try { localStorage.setItem(NOTICE, token); } catch { /* özel mod */ } return { url: this.url, key: this.key, token }; }
  async noticeOff() { let t: string | null = null; try { t = localStorage.getItem(NOTICE); } catch { /* özel mod */ } if (t) { await this.rpc('notify_off', { p_key: t }); localStorage.removeItem(NOTICE); } }
  async signOut() {
    const had = !!this.s; if (had) await this.noticeOff().catch(() => {});
    if (had && !this.s) return;    // oturum bu sırada zaten düştü
    try { if (this.s) await this.http('/auth/v1/logout?scope=local', { token: this.s.access_token }); } catch { /* yine de çık */ }
    this.store(null); this.onSignedOut();
  }
  rpc(fn: string, args: Record<string, unknown> = {}) { return this.authed(`/rest/v1/rpc/${fn}`, { body: args }); }
  async upload(userId: string, file: Blob, small?: Blob) {
    const path = `${userId}/${crypto.randomUUID()}.jpg`;
    await this.authed(`/storage/v1/object/photos/${path}`, { body: file, type: 'image/jpeg', wait: UPLOAD });
    // Listelerde kullanılan küçük sürüm. Yüklenemezse sorun değil, büyüğü gösterilir.
    if (small) await this.authed(`/storage/v1/object/photos/${thumb(path)}`, { body: small, type: 'image/jpeg', wait: UPLOAD }).catch(() => {});
    return path;
  }
  async uploadSelfie(userId: string, file: Blob) { const path = `${userId}/${crypto.randomUUID()}.jpg`; await this.authed(`/storage/v1/object/dogrulama/${path}`, { body: file, type: 'image/jpeg', wait: UPLOAD }); return path; }
  async selfieUrl(path: string) { await this.refresh(); const r = await fetch(`${this.url}/storage/v1/object/authenticated/dogrulama/${path}`, { headers: { apikey: this.key, authorization: `Bearer ${this.s!.access_token}` } }); if (!r.ok) throw new AppError('not_found'); return URL.createObjectURL(await r.blob()); }
  async removeSelfies(paths: string[]) { if (paths.length) await this.authed('/storage/v1/object/dogrulama', { method: 'DELETE', body: { prefixes: paths } }); }
  async removeFiles(paths: string[]) {
    const real = paths.filter((p) => !p.startsWith('demo/'));
    if (real.length) await this.authed('/storage/v1/object/photos', { method: 'DELETE', body: { prefixes: real.flatMap((p) => [p, thumb(p)]) } });
  }
  photoUrl(path: string, small = false) { return !path || path.startsWith('demo/') ? path : `${this.url}/storage/v1/object/public/photos/${small ? thumb(path) : path}`; }
}
