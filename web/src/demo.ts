// Sunucusuz deneme modu: aynı kuralları bellekte uygular. Sayfa yenilenince sıfırlanır.
import { AppError } from './errors';
import type { Backend, Card, Checkin, Details, Filters, Match, Message, Venue } from './types';

export const SPOTS = {
  kafe: { label: 'Köşe Kahve’desin', lat: 0.05, lon: 0.05 },
  sokak: { label: 'Aynı mahallede, 400 m ötede', lat: 0.0536, lon: 0.05 },
  disari: { label: 'Şehir dışında', lat: 5, lon: 5 },
} as const;
let spot: keyof typeof SPOTS = 'kafe';
export const getSpot = () => spot;
export const setSpot = (s: keyof typeof SPOTS) => { spot = s; };

const meters = (a: { lat: number; lon: number }, b: { lat: number; lon: number }) => Math.round(Math.hypot(a.lat - b.lat, a.lon - b.lon) * 111320);
const fail = (code: string): never => { throw new AppError(code); };
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

type V = { id: string; name: string; category: string; lat: number; lon: number; r: number; photos: { id: number; path: string; user_id: string }[];
  log: { id: string; user_id: string; name: string; rating: number | null; comment: string | null; until: number; days_ago: number }[] };

type Extra = Omit<Details, 'common' | 'venues'> & { fav: string[] };
const more: Record<string, Extra> = {
  p1: { status: 'Akşam Çınar Parkı’nda yürüyüş, eşlik eden?', gender: 'kadin', job: 'Veteriner teknikeri', intent: 'arkadas', interests: ['kahve', 'kedi', 'yuruyus', 'kitap'], prompts: [{ q: 'pazar', a: 'Erken kahve, uzun yürüyüş, eve dönünce kitap.' }, { q: 'sor', a: 'Mahalledeki kedilerin adını.' }], fav: ['v1', 'v2'], since: '2026-10', stats: { checkins: 23, rated: 6 } },
  p2: { status: null, gender: 'erkek', job: 'Yazılımcı', intent: 'etkinlik', interests: ['bisiklet', 'plak', 'konser', 'yemek'], prompts: [{ q: 'onsuz', a: 'Bisikletim ve babamın plakları.' }], fav: ['v1'], since: '2026-11', stats: { checkins: 9, rated: 4 } },
  p3: { status: 'Sahne Sinema 20.30, bir bilet fazla', gender: 'kadin', job: 'Mimarlık öğrencisi', intent: 'sohbet', interests: ['sinema', 'fotograf', 'muze', 'kahve'], prompts: [{ q: 'kesif', a: 'Sahne Sinema’nın pazartesi gösterimleri.' }], fav: ['v4', 'v1'], since: '2026-09', stats: { checkins: 31, rated: 11 } },
  p4: { status: null, gender: 'erkek', job: 'Aşçı', intent: 'bakalim', interests: ['futbol', 'yemek', 'sokak', 'kopek'], prompts: [{ q: 'guldur', a: 'Kendi şakasına gülen insanlar.' }], fav: ['v2'], since: '2026-12', stats: { checkins: 4, rated: 2 } },
  p5: { status: null, gender: 'kadin', job: 'Seramik sanatçısı', intent: 'iliski', interests: ['seramik', 'resim', 'yoga', 'tatli'], prompts: [{ q: 'kose', a: 'Çınar Parkı’nda güneş alan son bank.' }, { q: 'pazar', a: 'Atölyede çamur, akşam sahilde yürüyüş.' }], fav: ['v3', 'v2'], since: '2026-10', stats: { checkins: 17, rated: 8 } },
  p6: { status: null, gender: 'erkek', job: 'Öğretmen', intent: 'arkadas', interests: ['kutuoyunu', 'satranc', 'kosu', 'dil'], prompts: [{ q: 'sor', a: 'Hangi kutu oyununu getireyim diye.' }], fav: [], since: '2026-12', stats: null },
};
const people: (Omit<Card, 'job' | 'status' | 'interests' | 'common'> & { venue?: string; hood: boolean; replies: string[] })[] = [
  { id: 'p1', name: 'Defne', age: 27, bio: 'Pazar sabahı kahve ve uzun yürüyüş. Mahallenin kedilerini adıyla bilirim.', photos: ['demo/1.svg', 'demo/kahve.svg'], proximity: '', close: false, venue: 'v1', hood: true, replies: ['Selam! Ben de Köşe Kahve’deyim, cam kenarında.', 'Buranın filtre kahvesini denedin mi?'] },
  { id: 'p2', name: 'Emre', age: 31, bio: 'Bisiklet, eski plak ve iyi bir mercimek çorbası.', photos: ['demo/2.svg'], proximity: '', close: false, venue: 'v1', hood: true, replies: ['Merhaba, buralı mısın?'] },
  { id: 'p3', name: 'Selin', age: 25, bio: 'Film sonrası uzun uzun konuşacak biri arıyorum.', photos: ['demo/3.svg', 'demo/sinema.svg'], proximity: '', close: false, hood: true, replies: ['Selam! En son hangi filmi izledin?'] },
  { id: 'p4', name: 'Kerem', age: 29, bio: 'Akşamları sahada, hafta sonu mutfakta.', photos: ['demo/4.svg', 'demo/park.svg'], proximity: '2 km’den yakın', close: false, hood: false, replies: ['Selam!'] },
  { id: 'p5', name: 'Zeynep', age: 33, bio: 'Seramik atölyem var, ellerim hep çamurlu.', photos: ['demo/5.svg'], proximity: '2-5 km uzakta', close: false, hood: false, replies: ['Merhaba!'] },
  { id: 'p6', name: 'Can', age: 28, bio: 'Yeni taşındım, mahalleyi öğreniyorum.', photos: ['demo/6.svg'], proximity: '5-10 km uzakta', close: false, hood: false, replies: ['Selam, sen kaç yıldır buradasın?'] },
];

export class Demo implements Backend {
  demo = true;
  private in = false; private n = 100;
  private files = new Map<string, string>();
  private profile: any = null; private hide = false; private checkin: (Checkin & { hood: boolean }) | null = null;
  private seen = new Set<string>(); private blocked = new Set<string>();
  private matches: (Match & { log: Message[]; readTo: number })[] = [];
  private filters: Filters = { gender: null, show_gender: false, want: [], age_min: 18, age_max: 99, consent: false };
  private visibility: 'open' | 'liked_only' | 'paused' = 'open'; private onay: null | 'pending' | 'approved' | 'rejected' | 'stale' = null; private saved = new Set<string>(['v4']); private past: any[] = []; private reports: any[] = [];
  private wish = 0; private roomSeen = 0; private liked = new Set<string>();
  private room: any[] = [['p3', 'Sahne Sinema bu akşam eski filmler gösteriyormuş, giden var mı?', 47], ['p2', 'Ben gidiyorum, 20.30 seansı.', 41], ['p2', 'Biletler kapıda.', 40], ['p5', 'Çınar Parkı tarafında yağmur başladı, şemsiyesiz çıkmayın.', 12]]
    .map(([who, body, ago], i) => this.say(i + 1, who as string, body as string, ago as number));
  private say(id: number, who: string, body: string, ago = 0) { const p = people.find((x) => x.id === who)!; return { id, user_id: who, name: p.name, age: p.age, photo: p.photos[0], mine: false, body, mentions: [] as any[], to_me: false, at: new Date(Date.now() - ago * 60000).toISOString() }; }
  private venues: V[] = [
    { id: 'v1', name: 'Köşe Kahve', category: 'kafe', lat: 0.0502, lon: 0.0501, r: 80, photos: [{ id: 1, path: 'demo/kahve.svg', user_id: 'p1' }],
      log: [this.v('p1', 'Defne', 5, 'Filtre kahvesi çok iyi, sabahları sakin.', 1.8), this.v('p2', 'Emre', 4, 'Arka bahçesi güzel.', 0.7), this.v('p3', 'Selin', 4, null, -1, 3)] },
    { id: 'v2', name: 'Çınar Parkı', category: 'park', lat: 0.0512, lon: 0.0489, r: 120, photos: [{ id: 2, path: 'demo/park.svg', user_id: 'p4' }], log: [this.v('p4', 'Kerem', 4, 'Akşam serinliği için birebir.', -1, 1)] },
    { id: 'v3', name: 'Lokanta Yedi', category: 'restoran', lat: 0.0487, lon: 0.0515, r: 80, photos: [], log: [this.v('p5', 'Zeynep', 5, 'Öğle menüsü her gün değişiyor.', -1, 6)] },
    { id: 'v4', name: 'Sahne Sinema', category: 'kultur', lat: 0.0540, lon: 0.0477, r: 80, photos: [{ id: 3, path: 'demo/sinema.svg', user_id: 'p3' }], log: [this.v('p3', 'Selin', 5, 'Eski salon, yeni ses sistemi.', -1, 2)] },
  ];
  private msg(mine: boolean, body: string): Message { const id = ++this.n; return { id, rev: id, mine, kind: 'text', body, at: new Date().toISOString(), gone: false, my_reaction: null, their_reaction: null, meetup: null, question: null }; }
  private v(user_id: string, name: string, rating: number | null, comment: string | null, hours: number, days_ago = 0) {
    return { id: 'c' + Math.random().toString(36).slice(2), user_id, name, rating, comment, until: hours > 0 ? Date.now() + hours * 36e5 : 0, days_ago };
  }

  signedIn() { return this.in; }
  async signUp() { await wait(250); this.in = true; return 'in' as const; }
  async signIn() { await wait(250); this.in = true; }
  async verify() { this.in = true; }
  async resend() {} async recover() {} async setPassword() {}
  async signOutOthers() { await wait(250); } async noticeOn() { return { url: '', key: '', token: '' }; } async noticeOff() {}
  async signOut() { this.in = false; dispatchEvent(new Event('semtdas:out')); }
  async upload(_u: string, f: Blob) { const k = `local/${++this.n}`; this.files.set(k, URL.createObjectURL(f)); return k; }
  async removeFiles() {}
  async uploadSelfie() { return 'demo/x.jpg'; }
  async selfieUrl(p: string) { return p; }
  async removeSelfies() {}
  photoUrl(p: string) { return this.files.get(p) ?? p; }
  /** Önizlemede doğrudan içeriden başlamak için. */
  enter() {
    this.in = true;
    this.profile = { name: 'Deniz', birth_date: '1997-04-12', age: 29, bio: 'Bu hesap denemedir. Profil sekmesinden değiştirebilirsin.', photos: ['demo/7.svg'],
      status: null, job: null, intent: null, interests: ['kahve', 'sinema', 'yuruyus'], prompts: [], fav: [], since: '2026-12' };
  }

  private here(f: any) { return { lat: f.p_lat, lon: f.p_lon }; }
  private city() { if (spot === 'disari') fail('outside_city'); return SPOTS[spot]; }
  private json(v: V): Venue {
    const d = meters(SPOTS[spot], v), last = new Map<string, number>();
    for (const c of v.log) if (c.rating && !last.has(c.user_id)) last.set(c.user_id, c.rating);
    const r = [...last.values()];
    return { id: v.id, lat: 39.0501, lon: 30.05, saved: this.saved.has(v.id), name: v.name, category: v.category, neighborhood: 'Çınaraltı', distance_m: d, here: d <= v.r,
      rating: r.length ? Math.round((r.reduce((a, b) => a + b) / r.length) * 10) / 10 : null, rating_count: r.length,
      active_count: v.log.filter((c) => c.until > Date.now()).length };
  }
  private mini(ids: string[]) { return ids.map((id) => this.venues.find((v) => v.id === id)!).filter(Boolean).map((v) => ({ id: v.id, name: v.name, category: v.category })); }
  private details(e: Extra) { return { status: e.status, gender: e.gender, job: e.job, intent: e.intent, interests: e.interests, prompts: e.prompts, since: e.since, stats: e.stats, venues: this.mini(e.fav), common: e.interests.filter((x) => this.profile.interests.includes(x)) }; }
  private mineFull() { const v = this.venues.flatMap((x) => x.log).filter((c) => c.user_id === 'me'); return this.profile && { ...this.profile, gender: this.filters.show_gender ? this.filters.gender : null, common: [], venues: this.mini(this.profile.fav), stats: { checkins: v.length, rated: v.filter((c) => c.rating).length } }; }
  private near(p: (typeof people)[number]): Card {
    const c = this.checkin, venue = !!c?.venue_id && c.venue_id === p.venue, hood = !!c && p.hood;
    return { id: p.id, name: p.name, age: p.age, bio: p.bio, photos: p.photos, close: venue || hood, job: more[p.id]!.job, status: more[p.id]!.status, verified: ['p1', 'p3', 'p5'].includes(p.id), interests: more[p.id]!.interests, common: this.details(more[p.id]!).common,
      proximity: venue ? 'Aynı mekânda' : hood ? 'Aynı mahallede' : p.proximity || '2 km’den yakın' };
  }

  async rpc(fn: string, a: any = {}): Promise<any> {
    await wait(120);
    if (this.checkin && +new Date(this.checkin.expires_at) < Date.now()) this.checkin = null;
    const find = (id: string) => this.venues.find((v) => v.id === id) ?? fail('not_found');
    const until = () => new Date(Date.now() + 3 * 36e5).toISOString();
    const endVisit = () => { for (const v of this.venues) for (const c of v.log) if (c.user_id === 'me') c.until = 0; };
    switch (fn) {
      case 'me': return { id: 'me', profile: this.mineFull(), banned: false, moderator: false, hide_checkins: this.hide, visibility: this.visibility, verify: { open: true, status: this.onay }, filters: this.filters, checkin: this.checkin };
      case 'save_profile': {
        if (!a.p_photos?.length) fail('photo_required');
        const birth = this.profile?.birth_date ?? a.p_birth_date, t = new Date(), b = new Date(birth);
        const age = t.getFullYear() - b.getFullYear() - (t < new Date(t.getFullYear(), b.getMonth(), b.getDate()) ? 1 : 0);
        if (!birth || Number.isNaN(+b)) fail('bad_birth_date');
        if (age < 18) fail('underage');
        this.profile = { status: null, job: null, intent: null, interests: [], prompts: [], fav: [], since: '2026-12', ...this.profile, name: a.p_name.trim(), bio: a.p_bio.trim(), birth_date: birth, age, photos: a.p_photos };
        return this.rpc('me');
      }
      case 'ping': {
        const inside = spot !== 'disari';
        if (!inside) { this.checkin = null; endVisit(); }
        return { in_city: inside, city: inside ? 'Demo Şehri' : null, neighborhood: inside ? 'Çınaraltı' : null, district: inside ? 'Merkez' : null };
      }
      case 'venue': {
        this.city(); const v = find(a.p_id), hereNow = this.checkin?.venue_id === v.id;
        return { ...this.json(v), hours: v.id === 'v1' ? [1, 0, 3, 9, 7, 11, 6, 2] : null, here_now: hereNow, photos: v.photos.filter((p) => !this.blocked.has(p.user_id)),
          checkins: v.log.filter((c) => !this.blocked.has(c.user_id) && (c.user_id === 'me' || hereNow || c.until < Date.now()))
            .map((c) => ({ ...c, active: c.until > Date.now() })) };
      }
      case 'check_in_neighborhood':
        this.city(); endVisit();
        this.checkin = { id: 'x' + ++this.n, kind: 'neighborhood', venue_id: null, name: 'Çınaraltı', expires_at: until(), hood: true };
        this.past.unshift({ id: this.checkin.id, venue_id: null, name: 'Çınaraltı', category: null, city: 'Demo Şehri', rating: null, comment: null, at: new Date().toISOString(), active: true, photos: [] });
        return this.rpc('me');
      case 'check_in_venue': {
        this.city(); const v = find(a.p_venue);
        if (meters(this.here(a), v) > v.r) fail('not_at_venue');
        endVisit();
        const cid = 'x' + ++this.n; v.log.unshift({ ...this.v('me', this.profile.name, a.p_rating, a.p_comment || null, 3), id: cid });
        this.past.unshift({ id: cid, venue_id: v.id, name: v.name, category: v.category, city: 'Demo Şehri', rating: a.p_rating, comment: a.p_comment || null, at: new Date().toISOString(), active: true, photos: a.p_photos ?? [] });
        for (const p of a.p_photos ?? []) v.photos.unshift({ id: ++this.n, path: p, user_id: 'me' });
        this.checkin = { id: cid, kind: 'venue', venue_id: v.id, name: v.name, expires_at: until(), hood: true };
        return this.rpc('me');
      }
      case 'check_out': this.checkin = null; endVisit(); return this.rpc('me');
      case 'add_venue': {
        const s = this.city(), v: V = { id: 'n' + ++this.n, name: a.p_name.trim(), category: a.p_category, lat: s.lat, lon: s.lon, r: 80, photos: [], log: [] };
        this.venues.push(v); return this.json(v);
      }
      case 'discover': {
        this.city(); if (this.visibility === 'paused') return [];
        const rank = (c: Card) => (c.proximity === 'Aynı mekânda' ? 0 : c.close ? 1 : 2);
        return people.filter((p) => !this.seen.has(p.id) && !this.blocked.has(p.id) && (!this.filters.want.length || this.filters.want.includes(more[p.id]!.gender!)) && p.age >= this.filters.age_min && p.age <= this.filters.age_max).map((p) => this.near(p)).sort((x, y) => rank(x) - rank(y));
      }
      case 'swipe': {
        this.city(); this.seen.add(a.p_to); if (a.p_like) this.liked.add(a.p_to);
        const had = this.matches.find((m) => m.user_id === a.p_to); if (had) return { matched: true, match_id: had.id };
        const p = people.find((x) => x.id === a.p_to)!;
        if (!a.p_like || p.id === 'p4' || p.id === 'p6') return { matched: false, match_id: null };
        const m = { id: 'm' + p.id, user_id: p.id, name: p.name, age: p.age, bio: p.bio, photos: p.photos, created_at: new Date().toISOString(), unread: 0, last: null, my_turn: false, news: false, log: [] as Message[], readTo: 0 };
        if (a.p_note) m.log.push(this.msg(true, a.p_note));
        this.matches.unshift(m); return { matched: true, match_id: m.id };
      }
      case 'matches': this.city(); return this.matches.map(({ log, readTo, ...m }) => ({ ...m, last: log.at(-1) ?? null, my_turn: !!log.length && !log.at(-1)!.mine, unread: log.filter((g) => !g.mine && g.id > readTo).length }));
      case 'messages': {
        this.city(); const m = this.matches.find((x) => x.id === a.p_match) ?? fail('no_match');
        m.readTo = m.log.at(-1)?.id ?? 0; return a.p_before ? [] : m.log.filter((g) => g.rev > (a.p_rev ?? 0)).map((g) => ({ ...g }));
      }
      case 'send_message': case 'propose_meetup': {
        this.city(); const m = this.matches.find((x) => x.id === a.p_match) ?? fail('no_match'), p = people.find((x) => x.id === m.user_id)!;
        if (fn === 'propose_meetup') {
          const v = find(a.p_venue), g = this.msg(true, 'Buluşma önerisi: ' + v.name); g.kind = 'meetup'; g.meetup = { venue_id: v.id, venue: v.name, category: v.category, neighborhood: 'Çınaraltı', lat: 39.0501, lon: 30.05, starts_at: a.p_at, status: 'open' }; m.log.push(g);
          setTimeout(() => { if (g.meetup!.status === 'open') { g.meetup = { ...g.meetup!, status: 'accepted' }; g.rev = ++this.n; m.log.push(this.msg(false, 'Olur, orada görüşürüz!')); } }, 2500); return { ...g };
        }
        const g = this.msg(true, a.p_body.trim()); m.log.push(g);
        const next = p.replies[m.log.filter((x) => !x.mine).length];
        setTimeout(() => { if (m.log.filter((x) => x.mine).length === 2) { g.their_reaction = '❤️'; g.rev = ++this.n; } if (next) m.log.push(this.msg(false, next)); }, 1800);
        return { ...g };
      }
      case 'hood': { this.city(); const vs = this.venues.map((v) => this.json(v)).sort((x, y) => y.rating_count - x.rating_count).slice(0, 4); return { name: 'Çınaraltı', district: 'Merkez', now: vs.reduce((n, v) => n + v.active_count, 0), week: 18, venues: vs }; }
      case 'send_feedback': case 'log_error': return null;
      case 'wish_city': if (a.p_plate) this.wish = a.p_plate; return this.wish ? { plate: this.wish, count: 1 + (this.wish * 37) % 90 } : null;
      case 'my_reports': return this.reports; case 'seen_notices': return null;
      case 'pulse': { const matches = await this.rpc('matches'), tag = JSON.stringify(matches); return { tag, city: await this.rpc('city_status'), ...(tag === a.p_tag ? {} : { matches }) }; }
      case 'ask_question': {
        this.city(); const m = this.matches.find((x) => x.id === a.p_match) ?? fail('no_match'), p = people.find((x) => x.id === m.user_id)!;
        if (m.log.some((x) => x.mine && x.question && !x.question.theirs)) fail('question_open'); if (a.p_question.trim().length < 5) fail('bad_question');
        const g = this.msg(true, a.p_question.trim()); g.kind = 'question'; g.question = { mine: a.p_answer.trim(), theirs: null, answered: false }; m.log.push(g);
        const o = /^(.+?) m[ıiuü], (.+?) m[ıiuü]\?$/.exec(g.body), first = o?.[1];
        setTimeout(() => { g.question = { mine: g.question!.mine, theirs: first ?? (p.id === 'p1' ? 'Zor soru. Sanırım parkın arka kapısı.' : 'Bunu yüz yüze anlatayım.'), answered: true }; g.rev = ++this.n; }, 3000); return { ...g };
      }
      case 'answer_question': { const g = this.matches.flatMap((x) => x.log).find((x) => x.id === a.p_message) ?? fail('not_found'); g.question = { ...g.question!, mine: a.p_answer.trim(), theirs: 'Kahve' }; g.rev = ++this.n; return { ...g }; }
      case 'start_verification': return { gesture: Math.floor(Math.random() * 16) };
      case 'submit_verification': this.onay = 'pending'; setTimeout(() => { if (this.onay === 'pending') this.onay = 'approved'; }, 4000); return null;
      case 'cancel_verification': this.onay = null; return [];
      case 'mod_verifications': return [];
      case 'react': case 'unsend_message': case 'answer_meetup': {
        const g = this.matches.flatMap((x) => x.log).find((x) => x.id === a.p_message) ?? fail('not_found');
        if (fn === 'react') g.my_reaction = a.p_emoji; else if (fn === 'unsend_message') { g.body = 'Mesaj geri alındı'; g.gone = true; g.my_reaction = g.their_reaction = null; } else g.meetup = { ...g.meetup!, status: a.p_answer };
        g.rev = ++this.n; return { ...g };
      }
      case 'set_visibility': this.visibility = a.p_mode; return null;
      case 'set_status': if (a.p_text && /(\d[\s().+/-]*){10,}|https?:|www\.|\.com\b/i.test(a.p_text)) fail('no_contact_status'); this.profile.status = a.p_text?.trim() || null; return this.rpc('me');
      case 'toggle_saved': return this.saved.has(a.p_venue) ? !this.saved.delete(a.p_venue) : !!this.saved.add(a.p_venue);
      case 'find_venues': {
        this.city(); const q = (a.p_query ?? '').toLocaleLowerCase('tr'); let l = this.venues.map((v) => this.json(v)).filter((v) => v.name.toLocaleLowerCase('tr').includes(q) && (!a.p_category || v.category === a.p_category)).sort((x, y) => x.distance_m - y.distance_m);
        if (a.p_sort === 'busy') l = l.filter((v) => v.active_count).sort((x, y) => y.active_count - x.active_count);
        if (a.p_sort === 'rating') l = l.filter((v) => v.rating).sort((x, y) => y.rating! - x.rating!);
        return a.p_sort === 'saved' ? l.filter((v) => v.saved) : l;
      }
      case 'my_checkins': return a.p_before ? [] : this.past;
      case 'delete_checkin': { this.past = this.past.filter((x) => x.id !== a.p_id); for (const v of this.venues) v.log = v.log.filter((c) => c.id !== a.p_id); if (this.checkin?.id === a.p_id) this.checkin = null; return []; }
      case 'my_stats': { const p = this.past, h = (x: any) => new Date(x.at).getHours(), n = (l: any[]) => new Set(l).size, vs = p.filter((x) => x.venue_id);
        return { checkins: p.length, venues: n(vs.map((x) => x.venue_id)), hoods: p.length ? 1 : 0, categories: n(vs.map((x) => x.category)), rated: n(vs.filter((x) => x.rating).map((x) => x.venue_id)), photos: p.flatMap((x) => x.photos).length, mornings: p.filter((x) => h(x) >= 5 && h(x) < 9).length, nights: p.filter((x) => h(x) >= 22).length, regular: Math.max(0, ...vs.map((x) => vs.filter((y) => y.venue_id === x.venue_id).length)) }; }
      case 'export_me': return { tarih: new Date().toISOString(), profil: this.profile, checkinler: this.past };
      case 'city_messages': this.city(); return this.room.filter((g) => g.id > (a.p_after ?? 0) && !this.blocked.has(g.user_id));
      case 'send_city_message': {
        this.city(); const body = a.p_body.trim().replace(/\s+/g, ' ');
        if (/(https?:\/\/|www\.|\b[a-z0-9-]+\.(com|net|org|info|app|xyz|link|site|online|shop|club|vip)\b)/i.test(body) || /(\d[\s().+/-]*){10,}/.test(body)) fail('no_contact');
        if (this.room.some((g) => g.mine && g.body.toLocaleLowerCase('tr') === body.toLocaleLowerCase('tr'))) fail('duplicate');
        const g = { id: ++this.n, user_id: 'me', name: this.profile.name, age: this.profile.age, photo: this.profile.photos[0] ?? null, mine: true, body, to_me: false,
          mentions: people.filter((p) => a.p_mentions?.includes(p.id) && body.includes('@' + p.name)).map((p) => ({ id: p.id, name: p.name })), at: new Date().toISOString() };
        this.room.push(g);
        // Etiketlenen kişi (yoksa ilk mesajda Defne) seni etiketleyerek yanıtlar.
        const who = g.mentions[0]?.id ?? (this.room.filter((x) => x.mine).length === 1 ? 'p1' : null), my = this.profile.name;
        if (who) setTimeout(() => this.room.push({ ...this.say(++this.n, who, g.mentions.length ? `@${my} buradayım, söyle.` : `@${my} selam, hoş geldin! Köşe Kahve’den yazıyorum.`), mentions: [{ id: 'me', name: my }], to_me: true }), 2500);
        return g;
      }
      case 'city_seen': this.roomSeen = Math.max(this.roomSeen, a.p_id); return null;
      case 'city_status': {
        this.city(); const room = this.room.filter((g) => !this.blocked.has(g.user_id)), fresh = room.filter((g) => g.id > this.roomSeen && !g.mine), l = room.at(-1);
        return { last: l ? { name: l.name, body: l.body, mine: l.mine } : null, unread: this.roomSeen ? fresh.length : 0, mentions: fresh.filter((g) => g.to_me).length };
      }
      case 'person': {
        this.city(); const m = this.matches.find((x) => x.user_id === a.p_user);
        if (a.p_user === 'me') return { ...this.mineFull(), id: 'me', proximity: null, close: false, me: true, match_id: null, liked: false, can_like: false };
        const p = people.find((x) => x.id === a.p_user); if (!p || this.blocked.has(p.id)) return fail('not_found');
        return { ...this.near(p), ...this.details(more[p.id]!), me: false, match_id: m?.id ?? null, liked: this.liked.has(p.id), can_like: !m };
      }
      case 'my_venues': return this.mini(this.venues.filter((v) => v.log.some((c) => c.user_id === 'me')).map((v) => v.id));
      case 'save_filters': {
        const sensitive = !!a.p_gender || a.p_want.length > 0; if (sensitive && !a.p_consent) fail('consent_required');
        this.filters = { gender: a.p_gender, show_gender: !!a.p_gender && a.p_show_gender, want: a.p_want.length === 3 ? [] : a.p_want, age_min: a.p_age_min, age_max: a.p_age_max, consent: sensitive }; return this.rpc('me');
      }
      case 'save_details': {
        if (a.p_prompts.some((x: any) => x.a.trim().length < 3)) fail('bad_answer');
        if (a.p_job.trim().length === 1) fail('bad_job');
        Object.assign(this.profile, { job: a.p_job.trim() || null, intent: a.p_intent, interests: a.p_interests, prompts: a.p_prompts, fav: a.p_venues }); return this.rpc('me');
      }
      case 'undo_pass': return this.seen.has(a.p_to) && !this.liked.has(a.p_to) ? this.seen.delete(a.p_to) : false;
      case 'delete_city_message': this.room = this.room.filter((g) => g.id !== a.p_id); return null;
      case 'unmatch': this.matches = this.matches.filter((m) => m.id !== a.p_match); return null;
      case 'block_user': this.blocked.add(a.p_user); this.matches = this.matches.filter((m) => m.user_id !== a.p_user); return null;
      case 'unblock_user': this.blocked.delete(a.p_user); return null;
      case 'blocked_users': return people.filter((p) => this.blocked.has(p.id)).map((p) => ({ id: p.id, name: p.name }));
      case 'set_hide_checkins': this.hide = a.p_hide; return null;
      case 'my_photo_paths': return [];
      case 'delete_account': this.profile = null; this.checkin = null; return null;
      case 'report': this.reports.unshift({ id: ++this.n, kind: a.p_kind, reason: a.p_reason, at: new Date().toISOString(), result: 'open' }); return null;
      default: return fail('unknown');
    }
  }
}
