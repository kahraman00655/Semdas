// Sunucu kurallarının testi. Önce: tests/pg.sh   Sonra: bun test tests/
import { SQL } from 'bun';
import { beforeAll, expect, test } from 'bun:test';
import { convert } from '../scripts/import-city.mjs';
import { cityA, cityB } from './fixture.mjs';

const root = new SQL('postgres://postgres@127.0.0.1:55432/semtdas', { max: 6 });
type Loc = [number, number];
const CAFE: Loc = [39.05, 30.05], PARK: Loc = [39.052, 30.1525], EAST: Loc = [39.15, 30.17], OTHER: Loc = [39.1, 30.3], NOWHERE: Loc = [36.0, 28.0];

async function as(role: string, uid: string | null, q: string, args: any[] = []) {
  return root.begin(async (tx) => {
    await tx.unsafe(`select set_config('request.jwt.claims', $1, true)`, [uid ? JSON.stringify({ sub: uid }) : '']);
    await tx.unsafe(`set local role ${role}`);
    return (await tx.unsafe(q, args)) as any[];
  });
}
const rpc = async (uid: string | null, fn: string, sig = '', args: any[] = []) =>
  (await as('authenticated', uid, `select public.${fn}(${sig}) r`, args))[0].r;
const code = async (p: Promise<any>) => p.then(() => 'OK', (e) => e.message as string);
const sql = (q: string, a: any[] = []) => root.unsafe(q, a) as Promise<any[]>;

const at = (l: Loc, acc = 15, mocked = false) => [l[0], l[1], acc, mocked];
const ping = (u: string, l: Loc, acc = 15, mocked = false) => rpc(u, 'ping', '$1,$2,$3,$4', at(l, acc, mocked));
const hood = (u: string, l: Loc) => rpc(u, 'check_in_neighborhood', '$1,$2,$3,$4', at(l));
const venueIn = (u: string, v: string, l: Loc, rating: number | null = null, comment: string | null = null, photos = '{}') =>
  rpc(u, 'check_in_venue', '$1,$2,$3,$4,$5,$6,$7,$8::text[]', [v, ...at(l), rating, comment, photos]);
const swipe = (u: string, to: string, like: boolean) => rpc(u, 'swipe', '$1,$2', [to, like]);
// Zamanı geri sar: hız kontrolüne takılmadan kişiyi "ışınlamak" için.
const rest = (u: string) => sql(`update private.presence set updated_at = now() - interval '1 day' where user_id = $1`, [u]);

let n = 0;
async function user(name: string, loc?: Loc, birth = '1995-05-05') {
  const id = (await sql(`insert into auth.users (email) values ($1) returning id`, [`u${++n}@test.local`]))[0].id as string;
  await rpc(id, 'save_profile', '$1,$2,$3,$4::text[],$5', [name, birth, 'Kahve ve uzun yürüyüş.', `{${id}/profilfoto1.jpg}`, true]);
  if (loc) await ping(id, loc);
  return id;
}
let cafe: string, park: string, bar: string;

beforeAll(async () => {
  for (const c of [cityA, cityB]) {
    const d = convert(c as any);
    const id = (await as('service_role', null, `select public.admin_import_city($1::text::jsonb) r`, [JSON.stringify(d.city)]))[0].r;
    await as('service_role', null, `select public.admin_import_neighborhoods($1, $2::text::jsonb)`, [id, JSON.stringify(d.neighborhoods)]);
    await as('service_role', null, `select public.admin_import_venues($1, $2::text::jsonb)`, [id, JSON.stringify(d.venues)]);
  }
  const v = Object.fromEntries((await sql(`select name, id from private.venues`)).map((x) => [x.name, x.id]));
  cafe = v['İnci Kahvesi']; park = v['Şehir Parkı']; bar = v['Arka Oda'];
});

test('şehir verisi: parçalı sınır birleşir, okul ve isimsiz yer alınmaz, kopuk mahalle atlanır', async () => {
  const d = convert(cityA as any);
  expect(d.city.rings.length).toBe(1);
  expect(d.neighborhoods.map((x: any) => [x.name, x.district])).toEqual([['Batı Mahallesi', 'Merkez'], ['Doğu Mahallesi', 'Merkez']]);
  expect(d.venues.map((x: any) => x.name)).toEqual(['İnci Kahvesi', 'Şehir Parkı', 'Arka Oda']);
  // Aynı şehir ikinci kez yüklenince çoğalmaz.
  await as('service_role', null, `select public.admin_import_city($1::text::jsonb)`, [JSON.stringify(d.city)]);
  expect(Number((await sql(`select count(*) c from private.cities where name = 'Testşehir'`))[0].c)).toBe(1);
});

test('tablolar ve yönetim fonksiyonları dışarıya kapalı', async () => {
  const u = await user('Kapı', CAFE);
  expect(await code(as('authenticated', u, 'select * from private.presence'))).toContain('permission denied');
  expect(await code(as('authenticated', u, `select private.locate(1,1,1,false)`))).toContain('permission denied');
  expect(await code(as('authenticated', u, `select public.admin_import_city('{}')`))).toContain('permission denied');
  expect(await code(as('anon', null, 'select public.me()'))).toContain('permission denied');
  expect(await code(rpc(null, 'discover'))).toBe('not_signed_in');
});

test('profil: 18 yaş, fotoğraf, bio ve şart onayı zorunlu; doğum tarihi sonradan değişmez', async () => {
  const id = (await sql(`insert into auth.users (email) values ('genc@test.local') returning id`))[0].id;
  const save = (name: string, birth: string, bio: string, photos: string, terms = true) =>
    code(rpc(id, 'save_profile', '$1,$2,$3,$4::text[],$5', [name, birth, bio, photos, terms]));
  const ok = `{${id}/abcdefgh1.jpg}`;
  const almost18 = (await sql(`select (current_date - interval '18 years' + interval '1 day')::date::text d`))[0].d;
  const just18 = (await sql(`select (current_date - interval '18 years')::date::text d`))[0].d;
  expect(await save('Ali', almost18, 'On harften uzun bio', ok)).toBe('underage');
  expect(await save('Ali', just18, 'kısa', ok)).toBe('bad_bio');
  expect(await save('Ali', just18, 'On harften uzun bio', '{}')).toBe('photo_required');
  expect(await save('Ali', just18, 'On harften uzun bio', '{baskasi/abcdefgh1.jpg}')).toBe('bad_photo');
  expect(await save('Ali', just18, 'On harften uzun bio', ok, false)).toBe('terms_required');
  expect(await code(rpc(id, 'ping', '$1,$2,$3,$4', at(CAFE)))).toBe('no_profile');
  expect(await save('Ali', just18, 'On harften uzun bio', ok)).toBe('OK');
  expect(await save('Ali', '1980-01-01', 'On harften uzun bio 2', ok)).toBe('OK');
  expect((await rpc(id, 'me')).profile.age).toBe(18);
});

test('şehir dışında her şey kilitli, ama hesap silme ve engelleme açık', async () => {
  const u = await user('Gezgin'), v = await user('Yerli', CAFE);
  expect(await code(rpc(u, 'discover'))).toBe('location_stale');
  expect((await ping(u, NOWHERE)).in_city).toBe(false);
  for (const f of ['discover', 'nearby_venues', 'matches']) expect(await code(rpc(u, f))).toBe('outside_city');
  expect(await code(hood(u, NOWHERE))).toBe('outside_city');
  expect(await code(venueIn(u, cafe, NOWHERE))).toBe('outside_city');
  expect(await code(swipe(u, v, true))).toBe('outside_city');
  expect(await code(rpc(u, 'block_user', '$1', [v]))).toBe('OK');
  expect(await code(rpc(u, 'delete_account'))).toBe('OK');
});

test('konum 15 dakika sonra bayatlar', async () => {
  const u = await user('Bayat', CAFE);
  expect(await code(rpc(u, 'discover'))).toBe('OK');
  await sql(`update private.presence set updated_at = now() - interval '16 minutes' where user_id = $1`, [u]);
  expect(await code(rpc(u, 'discover'))).toBe('location_stale');
});

test('uzaktan mekân check-in engellenir, oradayken geçer', async () => {
  const u = await user('Mekan', PARK);
  expect(await code(venueIn(u, park, PARK, 5))).toBe('OK');
  expect(await code(venueIn(u, cafe, PARK, 5))).toBe('not_at_venue');
  await rest(u);
  expect(await code(venueIn(u, cafe, [39.0509, 30.05], 5))).toBe('not_at_venue');  // 100 m ötede
  expect(await code(venueIn(u, cafe, [39.0505, 30.05], 5))).toBe('OK');            // 55 m, alanın içinde
  await rest(u);
  expect(await code(venueIn(u, cafe, OTHER))).toBe('not_found');                   // başka şehirdeyken
});

test('mahalle check-in bulunduğun mahalleye yazılır', async () => {
  const k = await user('Komşuİl', OTHER);
  expect((await hood(k, OTHER)).checkin.name).toBe('Liman Mahallesi');  // sınır komşusu il önce yüklenmiş olsa da
  const u = await user('Mahalle', CAFE);
  expect((await hood(u, CAFE)).checkin.name).toBe('Batı Mahallesi');
  await rest(u);
  expect((await hood(u, EAST)).checkin.name).toBe('Doğu Mahallesi');
});

test('sahte GPS, düşük doğruluk, ışınlanma ve bozuk koordinat reddedilir', async () => {
  const u = await user('Hileci', CAFE);
  expect(await code(ping(u, CAFE, 15, true))).toBe('mock_location');
  expect(await code(ping(u, CAFE, 900))).toBe('low_accuracy');
  expect(await code(ping(u, EAST))).toBe('impossible_speed');
  expect(await code(hood(u, EAST))).toBe('impossible_speed');
  expect(await code(ping(u, [NaN, 30]))).toBe('bad_location');
  expect(await code(ping(u, [200, 30]))).toBe('bad_location');
  expect((await ping(u, CAFE)).neighborhood).toBe('Batı Mahallesi');
});

test('check-in 3 saatte biter; yeni check-in eskisini, şehirden çıkmak hepsini bitirir', async () => {
  const u = await user('Süre', CAFE);
  const c = (await venueIn(u, cafe, CAFE)).checkin;
  expect(Math.round((+new Date(c.expires_at) - Date.now()) / 60000)).toBe(180);
  await hood(u, CAFE);
  expect(Number((await sql(`select count(*) c from private.checkins where user_id=$1 and expires_at > now()`, [u]))[0].c)).toBe(1);
  await sql(`update private.checkins set expires_at = now() - interval '1 second' where user_id = $1`, [u]);
  expect((await rpc(u, 'me')).checkin).toBe(null);
  await hood(u, CAFE); await rest(u); await ping(u, OTHER);
  expect((await rpc(u, 'me')).checkin).toBe(null);
});

test('puan 1-5, en fazla 3 fotoğraf, ortalama kişi başı son puandan', async () => {
  const a = await user('PuanA', PARK), b = await user('PuanB', PARK);
  await sql(`delete from private.checkins`);
  expect(await code(venueIn(a, park, PARK, 6))).toBe('bad_rating');
  expect(await code(venueIn(a, park, PARK, 5, 'x'.repeat(281)))).toBe('bad_comment');
  const ph = (k: number) => `{${Array.from({ length: k }, (_, i) => `${a}/mekanfoto${i}.jpg`).join(',')}}`;
  expect(await code(venueIn(a, park, PARK, 5, null, ph(4)))).toBe('too_many_photos');
  await venueIn(a, park, PARK, 1); await venueIn(a, park, PARK, 5, 'Gölgesi bol.', ph(3)); await venueIn(b, park, PARK, 4);
  const v = await rpc(b, 'venue', '$1', [park]);
  expect([Number(v.rating), v.rating_count, v.photos.length, v.active_count]).toEqual([4.5, 2, 3, 2]);
});

test('mekânda şu an kimlerin olduğunu yalnızca oradakiler görür; gizleyen hiç görünmez', async () => {
  const a = await user('Orada', CAFE), b = await user('Uzakta', PARK);
  await venueIn(a, cafe, CAFE, 5, 'Sessiz.');
  const names = async (u: string) => (await rpc(u, 'venue', '$1', [cafe])).checkins.map((c: any) => c.name);
  expect(await names(b)).not.toContain('Orada');
  await rest(b); await venueIn(b, cafe, CAFE);
  expect(await names(b)).toContain('Orada');
  await rpc(a, 'set_hide_checkins', '$1', [true]);
  expect(await names(b)).not.toContain('Orada');
  await rpc(a, 'set_hide_checkins', '$1', [false]);
  await rpc(a, 'check_out');
  await rest(b); await ping(b, PARK); await rpc(b, 'check_out');
  expect(await names(b)).toContain('Orada');           // geçmiş ziyaret görünür
});

test('keşfet: aynı mekân, sonra aynı mahalle, sonra diğerleri; koordinat ve doğum tarihi sızmaz', async () => {
  await sql(`delete from auth.users where email like 'u%'`);
  const me = await user('Ben', CAFE), far = await user('Uzak', EAST), hoodie = await user('Komşu', [39.052, 30.053]),
    same = await user('Masada', CAFE), other = await user('Başka', OTHER);
  await venueIn(me, cafe, CAFE); await venueIn(same, cafe, CAFE); await hood(hoodie, [39.052, 30.053]);
  const cards = await rpc(me, 'discover');
  expect(cards.map((c: any) => [c.name, c.proximity])).toEqual([['Masada', 'Aynı mekânda'], ['Komşu', 'Aynı mahallede'], ['Uzak', '10 km\'den uzak']]);
  const place = await rpc(me, 'venue', '$1', [cafe]); expect([place.lat, place.lon]).toEqual(CAFE); delete place.lat; delete place.lon;  // mekânın kendi, herkese açık yeri
  const raw = JSON.stringify([cards, place, await rpc(me, 'matches')]);
  for (const leak of ['"lat"', '"lon"', 'birth', '1995', '39.', '30.0']) expect(raw).not.toContain(leak);
  await swipe(me, far, false);
  expect((await rpc(me, 'discover')).length).toBe(2);
  expect(await code(swipe(me, other, true))).toBe('not_found');  // başka şehirdeki kişi beğenilemez
});

test('mesafe, hedefin gerçek yerinden değil kareye yuvarlanmış yerinden hesaplanır', async () => {
  const me = await user('Ölçer', [39.1, 30.1]);
  const label = async (l: Loc) => {
    const o = await user('Hedef', l); const c = (await rpc(me, 'discover')).find((x: any) => x.id === o);
    await sql(`delete from auth.users where id = $1`, [o]); return c.proximity;
  };
  expect(await label([39.0501, 30.0501])).toBe(await label([39.0599, 30.0620]));  // aynı karede iki uç nokta
});

test('beğeni tek taraflı; karşılıklı olunca sohbet açılır, öncesinde mesaj atılamaz', async () => {
  const a = await user('Ayla', CAFE), b = await user('Bora', CAFE), c = await user('Casus', CAFE);
  expect((await swipe(a, b, true)).matched).toBe(false);
  expect(await rpc(b, 'matches')).toEqual([]);
  const m = await swipe(b, a, true);
  expect(m.matched).toBe(true);
  const send = (u: string, body: string) => rpc(u, 'send_message', '$1,$2', [m.match_id, body]);
  await send(a, '  Selam!  ');
  expect((await rpc(b, 'matches'))[0]).toMatchObject({ name: 'Ayla', unread: 1, last: { body: 'Selam!', mine: false } });
  expect((await rpc(b, 'messages', '$1', [m.match_id])).map((x: any) => x.body)).toEqual(['Selam!']);
  expect((await rpc(b, 'matches'))[0].unread).toBe(0);
  expect(await code(send(c, 'ben de buradayım'))).toBe('no_match');
  expect(await code(rpc(c, 'messages', '$1', [m.match_id]))).toBe('no_match');
  expect(await code(send(a, '   '))).toBe('bad_message');
  expect(await code(send(a, 'x'.repeat(1001)))).toBe('bad_message');
});

test('aynı anda karşılıklı beğeni tam bir eşleşme üretir', async () => {
  for (let i = 0; i < 8; i++) {
    const a = await user('Es', CAFE), b = await user('Zaman', CAFE);
    const r = await Promise.all([swipe(a, b, true), swipe(b, a, true)]);
    expect(r.filter((x) => x.matched).length).toBe(1);
  }
});

test('engelleme iki tarafı da ayırır, sohbeti kapatır', async () => {
  const a = await user('Engel', CAFE), b = await user('Olay', CAFE);
  await swipe(a, b, true); const m = (await swipe(b, a, true)).match_id;
  await rpc(a, 'block_user', '$1', [b]);
  expect(await rpc(b, 'matches')).toEqual([]);
  expect(await code(rpc(b, 'send_message', '$1,$2', [m, 'hey']))).toBe('no_match');
  expect((await rpc(b, 'discover')).map((x: any) => x.id)).not.toContain(a);
  expect(await code(swipe(b, a, true))).toBe('not_found');
  expect((await rpc(a, 'blocked_users')).length).toBe(1);
  expect((await rpc(b, 'blocked_users')).length).toBe(0);
});

test('şikayet: kendi sohbeti dışındaki mesaj şikayet edilemez, 3 şikayette içerik gizlenir', async () => {
  const a = await user('Yazar', CAFE), others = [await user('S1', CAFE), await user('S2', CAFE), await user('S3', CAFE)];
  await swipe(a, others[0], true); const m = (await swipe(others[0], a, true)).match_id;
  const g = await rpc(a, 'send_message', '$1,$2', [m, 'kötü söz']);
  const rep = (u: string, k: string, t: string, why = 'taciz') => code(rpc(u, 'report', '$1,$2,$3', [k, t, why]));
  expect(await rep(others[1], 'message', String(g.id))).toBe('not_found');
  expect(await rep(others[0], 'message', String(g.id))).toBe('OK');
  expect(await rep(others[0], 'user', 'bozuk-id')).toBe('not_found');
  expect(await rep(others[0], 'user', a, 'sebepsiz')).toBe('bad_reason');
  const cid = (await venueIn(a, cafe, CAFE, 1, 'Uygunsuz yorum')).checkin.id;
  for (const [i, u] of others.entries()) {
    await venueIn(u, cafe, CAFE);
    const seen = (await rpc(u, 'venue', '$1', [cafe])).checkins.find((c: any) => c.id === cid).comment;
    expect(seen).toBe('Uygunsuz yorum');
    await rep(u, 'comment', cid); await rep(u, 'comment', cid);
  }
  expect((await rpc(others[0], 'venue', '$1', [cafe])).checkins.find((c: any) => c.id === cid).comment).toBe(null);
});

test('moderasyon: yetkisiz giremez; kapatılan hesap her yerden kalkar ve aynı e-postayla dönemez', async () => {
  const mod = await user('Mod', CAFE), bad = await user('Kötü', CAFE), v = await user('Mağdur', CAFE);
  expect(await code(rpc(mod, 'mod_queue'))).toBe('forbidden');
  await sql(`insert into private.moderators values ($1)`, [mod]);
  await rpc(v, 'report', '$1,$2,$3,$4', ['user', bad, 'yas', 'yaşı küçük görünüyor']);
  const q = await rpc(mod, 'mod_queue');
  expect(q[0]).toMatchObject({ reason: 'yas', target_name: 'Kötü' });
  expect(await rpc(mod, 'mod_resolve', '$1,$2', [q[0].id, 'ban'])).toEqual([`${bad}/profilfoto1.jpg`]);
  expect(await code(rpc(bad, 'discover'))).toBe('banned');
  expect((await rpc(bad, 'me')).banned).toBe(true);
  expect((await rpc(v, 'discover')).map((x: any) => x.id)).not.toContain(bad);
  const mail = (await sql(`select email from auth.users where id=$1`, [bad]))[0].email;
  await rpc(bad, 'delete_account');
  const again = (await sql(`insert into auth.users (email) values ($1) returning id`, [mail.toUpperCase()]))[0].id;
  expect(await code(rpc(again, 'save_profile', '$1,$2,$3,$4::text[],$5', ['Kötü', '1990-01-01', 'Yeniden geldim ben', `{${again}/profilfoto1.jpg}`, true]))).toBe('banned');
});

test('hesap silinince kişiye bağlı her satır silinir', async () => {
  const a = await user('Silinen', CAFE), b = await user('Kalan', CAFE);
  await venueIn(a, cafe, CAFE, 3, 'Hoşça kal.', `{${a}/mekanfoto9.jpg}`);
  await swipe(a, b, true); const m = (await swipe(b, a, true)).match_id; await rpc(a, 'send_message', '$1,$2', [m, 'son']);
  expect((await rpc(a, 'my_photo_paths')).length).toBe(2);
  await rpc(a, 'delete_account');
  for (const [t, c] of [['profiles', 'id'], ['presence', 'user_id'], ['checkins', 'user_id'], ['swipes', 'from_id'], ['messages', 'sender'], ['profile_photos', 'user_id']])
    expect(Number((await sql(`select count(*) c from private.${t} where ${c} = $1`, [a]))[0].c)).toBe(0);
  expect(await rpc(b, 'matches')).toEqual([]);
});

test('mekân ekleme: yalnızca bulunduğun yere, aynı isim yakında varsa çoğalmaz, günde 5', async () => {
  const u = await user('Ekleyen', EAST);
  const add = (name: string, cat = 'kafe') => rpc(u, 'add_venue', '$1,$2,$3,$4,$5,$6', [name, cat, ...at(EAST)]);
  const v = await add('Yeni Kahve');
  expect([v.here, v.neighborhood]).toEqual([true, 'Doğu Mahallesi']);
  expect((await add('yeni  kahve')).id).toBe(v.id);
  expect(await code(add('Okul', 'okul'))).toBe('bad_category');
  for (let i = 0; i < 4; i++) await add('Mekân ' + i);
  expect(await code(add('Fazla'))).toBe('rate_limit');
  expect((await rpc(u, 'search_venues', '$1', ['YENİ'])).map((x: any) => x.name)).toEqual(['Yeni Kahve']);
  expect(await rpc(u, 'search_venues', '$1', ['%%%'])).toEqual([]);
});

test('Google inceleme hesabı dünyanın her yerinden yalnızca demo şehrini görür', async () => {
  const real = await user('Gerçek', CAFE);
  const r = (await sql(`insert into auth.users (email) values ('inceleme@test.local') returning id`))[0].id;
  await sql(`select private.make_reviewer('inceleme@test.local')`);
  expect(await ping(r, [37.42, -122.08], 5000, true)).toMatchObject({ in_city: true, city: 'Demo Şehri', neighborhood: 'Çınaraltı' });
  const cards = await rpc(r, 'discover');
  expect(cards.length).toBe(6);
  expect((await rpc(real, 'discover')).map((x: any) => x.name)).not.toContain('Defne');
  expect((await swipe(r, cards[0].id, true)).matched).toBe(true);
  const nv = await rpc(r, 'nearby_venues');
  expect((await venueIn(r, nv[0].id, [37.42, -122.08], 5)).checkin.name).toBe(nv[0].name);
});

test('fotoğraf deposu: herkes yalnızca kendi klasörüne yazar ve siler', async () => {
  const a = await user('Dosya', CAFE), b = await user('Yabancı', CAFE);
  const put = (u: string, name: string) => code(as('authenticated', u, `insert into storage.objects (bucket_id, name) values ('photos', $1)`, [name]));
  expect(await put(a, `${a}/deneme01x.jpg`)).toBe('OK');
  expect(await put(b, `${a}/deneme01y.jpg`)).toContain('row-level security');
  await as('authenticated', b, `delete from storage.objects where name = $1`, [`${a}/deneme01x.jpg`]);
  expect((await sql(`select 1 from storage.objects where name = $1`, [`${a}/deneme01x.jpg`])).length).toBe(1);
});

test('şehir sohbeti: yalnızca aynı şehirdekiler görür ve yazar; şehirden çıkınca kapanır', async () => {
  const a = await user('OdaA', CAFE), b = await user('OdaB', EAST), other = await user('OdaBaşka', OTHER), out = await user('OdaDış');
  const say = (u: string, t: string) => rpc(u, 'send_city_message', '$1', [t]);
  const read = async (u: string) => (await rpc(u, 'city_messages')).map((g: any) => g.body);
  const g = await say(a, '  Merhaba   şehir  ');
  expect(g).toMatchObject({ body: 'Merhaba şehir', mine: true, name: 'OdaA', age: 31 });
  expect(await read(b)).toEqual(['Merhaba şehir']);
  expect(await read(other)).toEqual([]);
  await ping(out, NOWHERE);
  expect([await code(read(out)), await code(say(out, 'selam'))]).toEqual(['outside_city', 'outside_city']);
  await rest(b); await ping(b, OTHER);
  expect(await read(b)).toEqual([]);
  expect(JSON.stringify(await rpc(a, 'city_messages'))).not.toMatch(/"lat"|"lon"|birth|1995/);
  expect(await code(rpc(other, 'report', '$1,$2,$3', ['city_message', String(g.id), 'spam']))).toBe('not_found');  // başka şehrin mesajı
  expect((await rpc(a, 'city_messages', '$1', [g.id])).length).toBe(0);
});

test('şehir sohbeti: bağlantı, telefon, IBAN, tekrar ve hız sınırı; normal cümleler geçer', async () => {
  const u = await user('Yazan', CAFE), say = (t: string) => code(rpc(u, 'send_city_message', '$1', [t]));
  const slow = () => sql(`update private.city_messages set created_at = created_at - interval '2 minutes' where sender = $1`, [u]);
  for (const t of ['bak https://x.y', 'www.site', 'kazan.com gel', 'KAZAN.COM', 't.me/abc', 'wa.me/90', 'ara 0532 123 45 67', '+90 (532) 123-45-67', 'TR12 0006 1005 1978 6457 8413 26'])
    expect([t, await say(t)]).toEqual([t, 'no_contact']);
  for (const t of ['Saat 20.30, bilet 250 TL.', 'Tamam.Geliyorum', '12 numara, 3. kat', 'Yağmur var mı? 05.12.2026 idi']) expect([t, await say(t)]).toEqual([t, 'OK']);
  expect(await say('tamam.geliyorum')).toBe('duplicate');
  expect(await say('   ')).toBe('bad_city_message');
  expect(await say('x'.repeat(301))).toBe('bad_city_message');
  await say('beş'); await say('altı');
  expect(await say('yedi')).toBe('rate_limit');
  await slow();
  expect(await say('yedi')).toBe('OK');
  await slow();
  const many = await Promise.all(Array.from({ length: 10 }, (_, i) => say('aynı anda ' + i)));
  expect(many.filter((x) => x === 'OK').length).toBe(6);
});

test('şehir sohbeti: engel, silme, 24 saat, şikayet ve hesap kapatma', async () => {
  const a = await user('SesA', CAFE), others = [await user('SesB', CAFE), await user('SesC', CAFE), await user('SesD', CAFE)], mod = await user('SesMod', CAFE);
  const say = (u: string, t: string) => rpc(u, 'send_city_message', '$1', [t]);
  const read = async (u: string) => (await rpc(u, 'city_messages')).map((g: any) => g.body);
  const g1 = await say(a, 'birinci mesajım'); await say(a, 'ikinci mesajım');
  await rpc(others[0], 'delete_city_message', '$1', [g1.id]);
  expect(await read(others[0])).toContain('birinci mesajım');          // başkasınınkini silemez
  await rpc(a, 'delete_city_message', '$1', [g1.id]);
  expect(await read(others[0])).not.toContain('birinci mesajım');
  await rpc(others[0], 'block_user', '$1', [a]);
  expect(await read(others[0])).not.toContain('ikinci mesajım');
  await rpc(others[0], 'unblock_user', '$1', [a]);
  const bad = await say(a, 'uygunsuz söz');
  expect(await code(rpc(a, 'report', '$1,$2,$3', ['city_message', String(bad.id), 'taciz']))).toBe('not_found');  // kendini şikayet edemez
  for (const u of others) { expect(await read(u)).toContain('uygunsuz söz'); await rpc(u, 'report', '$1,$2,$3', ['city_message', String(bad.id), 'taciz']); }
  expect(await read(others[0])).not.toContain('uygunsuz söz');
  await sql(`insert into private.moderators values ($1)`, [mod]);
  const item = (await rpc(mod, 'mod_queue')).find((r: any) => r.kind === 'city_message');
  expect(item).toMatchObject({ evidence: { body: 'uygunsuz söz' }, same_target: 3, target_name: 'SesA' });
  await rpc(mod, 'mod_resolve', '$1,$2', [item.id, 'dismiss']);
  expect(await read(others[0])).toContain('uygunsuz söz');
  await rpc(others[0], 'report', '$1,$2,$3', ['city_message', String(bad.id), 'taciz']);
  await rpc(mod, 'mod_resolve', '$1,$2', [(await rpc(mod, 'mod_queue')).find((r: any) => r.kind === 'city_message').id, 'ban']);
  expect((await read(others[0])).filter((t: string) => /mesajım|uygunsuz/.test(t))).toEqual([]);
  const old = await say(others[1], 'dünkü mesaj');
  await sql(`update private.city_messages set created_at = now() - interval '25 hours' where id = $1`, [old.id]);
  expect(await read(others[0])).not.toContain('dünkü mesaj');
  await say(others[2], 'yeni mesaj');
  expect((await sql(`select 1 from private.city_messages where id = $1`, [old.id])).length).toBe(0);
  expect(Number((await sql(`select count(*) c from private.city_messages g join private.cities c on c.id = g.city_id where c.is_demo`))[0].c)).toBe(3);
});

test('inceleme hesabı yalnızca demo şehrinin sohbetini görür', async () => {
  const r = (await sql(`select id from auth.users where email = 'inceleme@test.local'`))[0].id;
  await ping(r, [37.42, -122.08]);
  expect((await rpc(r, 'city_messages')).map((g: any) => g.name)).toEqual(['Selin', 'Emre', 'Zeynep']);
});

test('profil: aynı şehirdeki ve eşleşilen kişi görülür; engelli, kapatılmış ve başka şehirdeki görülmez', async () => {
  const a = await user('BakanA', CAFE), b = await user('BakılanB', EAST), far = await user('UzakC', OTHER);
  const see = (u: string, who: string) => rpc(u, 'person', '$1', [who]);
  const p = await see(a, b);
  expect(p).toMatchObject({ name: 'BakılanB', age: 31, me: false, match_id: null, liked: false, can_like: true, close: false, proximity: "10 km'den uzak" });
  expect(JSON.stringify(p)).not.toMatch(/"lat"|"lon"|birth|1995|city/);
  expect(await see(a, a)).toMatchObject({ me: true, can_like: false, proximity: null });
  expect(await code(see(a, far))).toBe('not_found');
  await swipe(a, b, true);
  expect((await see(a, b)).liked).toBe(true);
  expect((await see(b, a)).liked).toBe(false);                    // beğenildiği karşı tarafa söylenmez
  expect(Object.keys(await see(b, a))).not.toContain('likes_me');
  const m = (await swipe(b, a, true)).match_id;
  expect((await see(a, b)).match_id).toBe(m);
  await rest(b); await ping(b, OTHER);
  expect(await see(a, b)).toMatchObject({ match_id: m, proximity: null });  // eşleşme başka şehre gitse de profil açılır, yeri söylenmez
  await rpc(a, 'unmatch', '$1', [m]);
  expect(await code(see(a, b))).toBe('not_found');
  await rest(b); await ping(b, CAFE);
  expect(await see(a, b)).toMatchObject({ match_id: null, can_like: false });
  await rpc(b, 'block_user', '$1', [a]);
  expect([await code(see(a, b)), await code(see(b, a))]).toEqual(['not_found', 'not_found']);
  await rest(a); await ping(a, NOWHERE);
  expect(await code(see(a, a))).toBe('outside_city');
});

test('yanlış geçiş 10 dakika içinde geri alınır; beğeni geri alınamaz', async () => {
  const a = await user('GeriA', CAFE), b = await user('GeriB', CAFE), c = await user('GeriC', CAFE);
  const names = async () => (await rpc(a, 'discover')).map((x: any) => x.name);
  await swipe(a, b, false); expect(await names()).not.toContain('GeriB');
  expect(await rpc(a, 'undo_pass', '$1', [b])).toBe(true); expect(await names()).toContain('GeriB');
  expect(await rpc(a, 'undo_pass', '$1', [b])).toBe(false);
  await swipe(a, c, true); expect(await rpc(a, 'undo_pass', '$1', [c])).toBe(false);
  await swipe(a, b, false); await sql(`update private.swipes set created_at = now() - interval '11 minutes' where from_id = $1 and to_id = $2`, [a, b]);
  expect(await rpc(a, 'undo_pass', '$1', [b])).toBe(false);
});

test('etiket: odada yazan ve eşleşilen kişi etiketlenir; uymayan sessizce düşer', async () => {
  const a = await user('Ayşe Nur', CAFE), b = await user('Berk', CAFE), quiet = await user('Sessiz', CAFE), pal = await user('Eş', CAFE), foe = await user('Küs', CAFE), away = await user('Gitmiş', CAFE);
  const say = (u: string, t: string, who: string[] = []) => rpc(u, 'send_city_message', '$1,$2::uuid[]', [t, `{${who.join(',')}}`]);
  const st = (u: string) => rpc(u, 'city_status');
  for (const [u, t] of [[b, 'ben Berk'], [foe, 'ben Küs'], [away, 'ben Gitmiş'], [a, 'ben Ayşe']] as const) await say(u, t);
  await swipe(a, pal, true); await swipe(pal, a, true); await rpc(foe, 'block_user', '$1', [a]);
  await rest(away); await ping(away, OTHER);
  const tags = async (t: string, who: string[]) => (await say(a, t, who)).mentions.map((x: any) => x.name).sort();
  expect(await tags('@Berk geliyor musun', [b])).toEqual(['Berk']);
  expect(await tags('@Eş sen de gel', [pal])).toEqual(['Eş']);
  expect(await tags('@Sessiz @Küs @Gitmiş selam', [quiet, foe, away])).toEqual([]);
  expect(await tags('adı yazmayan etiket', [b])).toEqual([]);
  expect(await code(say(a, 'çok', [b, pal, quiet, foe]))).toBe('too_many_mentions');
  await sql(`update private.city_messages set created_at = created_at - interval '2 minutes' where sender = $1`, [a]);
  expect(await tags('@Ayşe Nur kendim', [a])).toEqual([]);
  expect((await say(b, '@Ayşe Nur evet', [a])).to_me).toBe(false);
  expect(await st(a)).toMatchObject({ mentions: 1, unread: 0, last: { name: 'Berk', body: '@Ayşe Nur evet', mine: false } });
  const room = await rpc(a, 'city_messages'), lastId = room.at(-1).id;
  expect(room.at(-1)).toMatchObject({ to_me: true, mentions: [{ id: a, name: 'Ayşe Nur' }] });
  await rpc(a, 'city_seen', '$1', [lastId]);
  expect(await st(a)).toMatchObject({ mentions: 0, unread: 0 });
  await say(b, 'bir daha'); const g = await say(b, '@Ayşe Nur bak', [a]);
  expect(await st(a)).toMatchObject({ mentions: 1, unread: 2 });
  await rpc(a, 'city_seen', '$1', [1]);                            // geriye alınamaz
  expect(await st(a)).toMatchObject({ mentions: 1, unread: 2 });
  await rpc(b, 'delete_city_message', '$1', [g.id]);
  expect(await st(a)).toMatchObject({ mentions: 0, unread: 1 });
  await say(b, '@Ayşe Nur son', [a]); await rpc(a, 'block_user', '$1', [b]);
  expect(await st(a)).toMatchObject({ mentions: 0, unread: 0 });
  await rpc(pal, 'delete_account');
  expect(JSON.stringify(await rpc(a, 'city_messages'))).not.toContain(pal);
});

test('profil ayrıntıları: sınırlar, yalnızca gidilen mekân favori olur, ortak ilgi ve gizlenen sayaç', async () => {
  const a = await user('AyrıntıA', CAFE), b = await user('AyrıntıB', CAFE);
  const save = (u: string, o: any = {}) => rpc(u, 'save_details', '$1,$2,$3::text[],$4::text::jsonb,$5::uuid[]',
    [o.job ?? null, o.intent ?? null, `{${(o.interests ?? []).join(',')}}`, JSON.stringify(o.prompts ?? []), `{${(o.venues ?? []).join(',')}}`]);
  expect((await rpc(a, 'me')).profile).toMatchObject({ job: null, intent: null, interests: [], prompts: [], venues: [], stats: { checkins: 0, rated: 0 } });
  await venueIn(a, cafe, CAFE, 4); await rpc(a, 'check_out');
  expect((await rpc(a, 'my_venues')).map((v: any) => v.name)).toEqual(['İnci Kahvesi']);
  const p = (await save(a, { job: '  Fırın   ustası ', intent: 'arkadas', interests: ['kahve', 'kedi', 'sinema'], prompts: [{ q: 'pazar', a: ' Uzun  uyku ', gizli: 1 }], venues: [cafe, bar] })).profile;
  expect(p).toMatchObject({ job: 'Fırın ustası', intent: 'arkadas', interests: ['kahve', 'kedi', 'sinema'], prompts: [{ q: 'pazar', a: 'Uzun uyku' }], common: [] });
  expect(p.prompts[0]).not.toHaveProperty('gizli');
  expect(p.venues.map((v: any) => v.name)).toEqual(['İnci Kahvesi']);       // hiç gitmediği bar listeye girmez
  await save(b, { interests: ['kedi', 'kahve', 'dans'] });
  const seen = await rpc(b, 'person', '$1', [a]);
  expect(seen).toMatchObject({ job: 'Fırın ustası', common: ['kahve', 'kedi'], stats: { checkins: 1, rated: 1 }, name: 'AyrıntıA', me: false });
  expect((await rpc(b, 'discover')).find((c: any) => c.id === a)).toMatchObject({ job: 'Fırın ustası', common: ['kahve', 'kedi'] });
  expect(JSON.stringify(seen)).not.toMatch(/"lat"|"lon"|birth|1995/);
  await rpc(a, 'set_hide_checkins', '$1', [true]);
  expect((await rpc(b, 'person', '$1', [a])).stats).toBe(null);
  expect((await rpc(a, 'me')).profile.stats).toEqual({ checkins: 1, rated: 1 });
  for (const [o, e] of [[{ job: 'x' }, 'bad_job'], [{ job: 'x'.repeat(41) }, 'bad_job'], [{ intent: 'evlilik' }, 'bad_details'], [{ interests: ['uydurma'] }, 'bad_details'], [{ interests: ['kahve', 'kahve'] }, 'bad_details'],
    [{ interests: ['kahve', 'kedi', 'dans', 'oyun', 'dil', 'kamp', 'plak'] }, 'bad_details'], [{ prompts: [{ q: 'pazar', a: 'ab' }] }, 'bad_answer'], [{ prompts: [{ q: 'yok', a: 'abc' }] }, 'bad_answer'], [{ prompts: [{ q: 'pazar' }] }, 'bad_answer'],
    [{ prompts: [{ q: 'pazar', a: 'abc' }, { q: 'pazar', a: 'abcd' }] }, 'bad_details'], [{ prompts: {} }, 'bad_details'], [{ venues: [cafe, bar, park, a] }, 'bad_details']] as const) expect([o, await code(save(a, o))]).toEqual([o, e]);
  expect((await rpc(a, 'me')).profile.job).toBe('Fırın ustası');             // hatalı kayıt eskiyi bozmaz
  await rpc(b, 'report', '$1,$2,$3', ['user', a, 'spam']);
  const mod = await user('AyrıntıMod', CAFE); await sql(`insert into private.moderators values ($1)`, [mod]);
  const r = (await rpc(mod, 'mod_queue')).find((x: any) => x.target_user === a);
  expect(r.evidence).toMatchObject({ job: 'Fırın ustası', answers: 'Uzun uyku' });
  await rpc(mod, 'mod_resolve', '$1,$2', [r.id, 'remove']);
  expect((await rpc(a, 'me')).profile).toMatchObject({ job: null, prompts: [] });
});

test('keşfet tercihleri: iki taraflı çalışır, tercih sızmaz, açık rıza olmadan kaydedilmez', async () => {
  await sql(`delete from auth.users where email like 'u%'`);
  const year = (age: number) => `${new Date().getFullYear() - age}-01-01`;
  const mk = (n: string, age: number) => user(n, CAFE, year(age));
  const set = (u: string, g: string | null, want: string[] = [], min = 18, max = 99, ok = true, show = false) =>
    rpc(u, 'save_filters', '$1,$2,$3::text[],$4,$5,$6', [g, show, `{${want.join(',')}}`, min, max, ok]);
  const sees = async (u: string) => (await rpc(u, 'discover')).map((c: any) => c.name).sort();
  const ayse = await mk('TAyşe', 25), burak = await mk('TBurak', 30), ceren = await mk('TCeren', 40), belirsiz = await mk('TBelirsiz', 28);
  expect((await rpc(ayse, 'me')).filters).toEqual({ gender: null, show_gender: false, want: [], age_min: 18, age_max: 99, consent: false });
  expect(await sees(ayse)).toEqual(['TBelirsiz', 'TBurak', 'TCeren']);              // varsayılan: herkes herkesi görür
  expect(await code(set(ayse, 'kadin', ['erkek'], 18, 99, false))).toBe('consent_required');
  expect(await code(set(ayse, null, [], 20, 35, false))).toBe('OK');                // yalnız yaş aralığı rıza istemez
  expect(await sees(ayse)).toEqual(['TBelirsiz', 'TBurak']);
  expect(await sees(ceren)).not.toContain('TAyşe');                                 // Ayşe 40 yaşı istemediği için Ceren de onu görmez
  await set(ayse, 'kadin', ['erkek']); await set(burak, 'erkek', ['kadin']); await set(ceren, 'kadin', ['kadin']);
  expect([await sees(ayse), await sees(burak), await sees(ceren), await sees(belirsiz)]).toEqual([['TBurak'], ['TAyşe'], [], []]);
  await set(burak, 'erkek', ['kadin'], 26, 40);
  expect([await sees(ayse), await sees(burak)]).toEqual([[], []]);                  // Ayşe 25: aralığın dışında
  await set(burak, 'erkek', ['kadin'], 25, 25); expect(await sees(burak)).toEqual(['TAyşe']);  // sınırlar dahil
  await set(belirsiz, null, []); await set(ayse, 'kadin', ['kadin', 'erkek', 'diger']);
  expect((await rpc(ayse, 'me')).filters.want).toEqual([]);                         // üçü birden = herkes
  expect(await sees(ayse)).toContain('TBelirsiz');
  // tercih hiçbir yerden okunamaz; cinsiyet yalnızca istenirse görünür
  const p = await rpc(ayse, 'person', '$1', [burak]);
  expect(p.gender).toBe(null); expect(JSON.stringify([p, await rpc(ayse, 'discover')])).not.toMatch(/want|age_min|age_max|filter/);
  await set(burak, 'erkek', ['kadin'], 25, 25, true, true); expect((await rpc(ayse, 'person', '$1', [burak])).gender).toBe('erkek');
  // geri alınca iz kalmaz
  await set(burak, null, [], 18, 99, false);
  expect((await rpc(burak, 'me')).filters).toEqual({ gender: null, show_gender: false, want: [], age_min: 18, age_max: 99, consent: false });
  expect((await sql(`select filter_consent_at from private.profiles where id = $1`, [burak]))[0].filter_consent_at).toBe(null);
  for (const [a, e] of [[[null, [], 17, 30], 'bad_ages'], [[null, [], 40, 30], 'bad_ages'], [[null, [], 18, 100], 'bad_ages'], [['uzaylı', []], 'bad_details'], [['kadin', ['uzaylı']], 'bad_details'], [['kadin', ['kadin', 'kadin']], 'bad_details']] as any)
    expect([a, await code(set(ayse, a[0], a[1], a[2], a[3]))]).toEqual([a, e]);
});

const pair = async (x: string, y: string) => { const a = await user(x, CAFE), b = await user(y, CAFE); await swipe(a, b, true); return [a, b, (await swipe(b, a, true)).match_id] as const; };
const say = (u: string, m: string, t: string) => rpc(u, 'send_message', '$1,$2', [m, t]);
const read = (u: string, m: string, rev = 0, before: number | null = null) => rpc(u, 'messages', '$1,$2,$3', [m, rev, before]);

test('beğeniye not: eşleşene kadar kimse görmez, eşleşince ilk mesaj olur; sıra doğru kişide', async () => {
  const a = await user('NotA', CAFE), b = await user('NotB', CAFE);
  const like = (u: string, to: string, note: string | null, yes = true) => rpc(u, 'swipe', '$1,$2,$3', [to, yes, note]);
  expect(await code(like(a, b, 'x'.repeat(141)))).toBe('bad_note');
  await like(a, b, '  Kedinin   adı ne? ');
  expect(JSON.stringify([await rpc(b, 'discover'), await rpc(b, 'person', '$1', [a]), await rpc(b, 'matches')])).not.toContain('Kedinin');
  const m = (await like(b, a, 'Selam!')).match_id;
  expect((await read(b, m)).map((g: any) => [g.mine, g.body])).toEqual([[false, 'Kedinin adı ne?'], [true, 'Selam!']]);
  expect((await sql(`select count(*)::int c from private.swipes where note is not null`))[0].c).toBe(0);
  expect((await rpc(a, 'matches'))[0].my_turn).toBe(true); expect((await rpc(b, 'matches'))[0].my_turn).toBe(false);
  const c = await user('NotC', CAFE), d = await user('NotD', CAFE); await like(c, d, 'gizli not', false);
  expect((await sql(`select note from private.swipes where from_id = $1`, [c]))[0].note).toBe(null);   // geçerken not saklanmaz
});

test('tepki ve geri alma karşı tarafa değişiklik olarak ulaşır; geri alınan mesaj yine de şikayet edilebilir', async () => {
  const [a, b, m] = await pair('TepkiA', 'TepkiB'); const c = await user('TepkiC', CAFE);
  const g = await say(a, m, 'kırıcı söz'), seen = Math.max(...(await read(b, m)).map((x: any) => x.rev));
  expect(await read(b, m, seen)).toEqual([]);
  const react = (u: string, id: number, e: string | null) => rpc(u, 'react', '$1,$2', [id, e]);
  await react(b, g.id, '😂'); await react(b, g.id, '❤️');
  expect((await read(a, m, g.rev))[0]).toMatchObject({ id: g.id, their_reaction: '❤️', my_reaction: null });
  expect([await code(react(b, g.id, '💩')), await code(react(c, g.id, '👍'))]).toEqual(['bad_details', 'no_match']);
  await react(b, g.id, null); expect((await read(a, m))[0].their_reaction).toBe(null);
  const undo = (u: string, id: number) => rpc(u, 'unsend_message', '$1', [id]);
  expect(await code(undo(b, g.id))).toBe('not_found');                                  // başkasınınkini geri alamaz
  await undo(a, g.id);
  expect((await read(b, m, seen)).find((x: any) => x.id === g.id)).toMatchObject({ body: 'Mesaj geri alındı', gone: true });
  expect(JSON.stringify([await read(b, m), await rpc(b, 'matches')])).not.toContain('kırıcı');
  expect(await code(react(b, g.id, '👍'))).toBe('not_found');
  await rpc(b, 'report', '$1,$2,$3', ['message', String(g.id), 'taciz']);
  expect((await sql(`select evidence from private.reports where target_id = $1 and kind = 'message'`, [String(g.id)]))[0].evidence.body).toBe('kırıcı söz');
  const old = await say(a, m, 'eski'); await sql(`update private.messages set created_at = now() - interval '11 minutes' where id = $1`, [old.id]);
  expect(await code(undo(a, old.id))).toBe('too_late');
});

test('eski mesajlar 50’şer yüklenir ve okunmamış sayısını bozmaz', async () => {
  const [a, b, m] = await pair('EskiA', 'EskiB');
  await sql(`insert into private.messages (match_id, sender, body) select $1, $2, 'm' || i from generate_series(1, 120) i`, [m, a]);
  const last = await read(b, m); expect([last.length, last[0].body, last.at(-1).body]).toEqual([50, 'm71', 'm120']);
  const mid = await read(b, m, 0, last[0].id); expect([mid.length, mid[0].body]).toEqual([50, 'm21']);
  expect((await read(b, m, 0, mid[0].id)).length).toBe(20);
  expect((await rpc(b, 'matches'))[0].unread).toBe(0);
});

test('buluşma önerisi: yalnızca karşı taraf yanıtlar, iki taraf iptal eder, zaman ve sayı sınırı', async () => {
  const [a, b, m] = await pair('BuluşA', 'BuluşB'); const h = (n: number) => new Date(Date.now() + n * 36e5).toISOString();
  const ask = (u: string, at: string, v = cafe) => rpc(u, 'propose_meetup', '$1,$2,$3', [m, v, at]), ans = (u: string, id: number, x: string) => rpc(u, 'answer_meetup', '$1,$2', [id, x]);
  const g = await ask(a, h(5));
  expect(g).toMatchObject({ kind: 'meetup', body: 'Buluşma önerisi: İnci Kahvesi', meetup: { venue: 'İnci Kahvesi', status: 'open', neighborhood: 'Batı Mahallesi' } });
  expect(await code(ans(a, g.id, 'accepted'))).toBe('not_found');
  expect((await ans(b, g.id, 'accepted')).meetup.status).toBe('accepted');
  expect(await code(ans(b, g.id, 'declined'))).toBe('not_found');
  expect((await ans(a, g.id, 'cancelled')).meetup.status).toBe('cancelled');
  expect([await code(ask(a, h(-2))), await code(ask(a, h(24 * 31)))]).toEqual(['bad_time', 'bad_time']);
  const otherVenue = (await sql(`select id from private.venues where name = 'Liman Lokantası'`))[0].id; expect(await code(ask(a, h(5), otherVenue))).toBe('not_found');
  for (let i = 0; i < 3; i++) await ask(a, h(6 + i)); expect(await code(ask(a, h(20)))).toBe('too_many_meetups');
  expect(await code(rpc(a, 'unsend_message', '$1', [g.id]))).toBe('not_found');
});

test('görünürlük: mola veren görünmez ve göremez, gizli gezinen yalnızca beğendiğine görünür', async () => {
  const a = await user('GizA', CAFE), b = await user('GizB', CAFE), c = await user('GizC', CAFE);
  const sees = async (u: string) => (await rpc(u, 'discover')).map((x: any) => x.name).filter((x: string) => x.startsWith('Giz')).sort(), vis = (u: string, m: string) => rpc(u, 'set_visibility', '$1', [m]);
  await vis(a, 'liked_only'); await swipe(a, b, true);
  expect([await sees(b), await sees(c), await sees(a)]).toEqual([['GizA', 'GizC'], ['GizB'], ['GizC']]);
  expect(JSON.stringify(await rpc(c, 'person', '$1', [a]))).not.toContain('visibility');
  await vis(a, 'paused'); expect([await sees(b), await sees(a)]).toEqual([['GizC'], []]);
  expect(await code(vis(a, 'yok'))).toBe('bad_details');
  await swipe(b, a, true).catch(() => {}); await vis(a, 'open'); expect(await sees(c)).toContain('GizA');
});

test('günün planı 24 saat görünür, iletişim bilgisi içeremez, moderatör kaldırabilir', async () => {
  const a = await user('PlanA', CAFE), b = await user('PlanB', CAFE); const set = (t: string | null) => rpc(a, 'set_status', '$1', [t]);
  expect((await set('  Akşam   sinemaya gidiyorum ')).profile.status).toBe('Akşam sinemaya gidiyorum');
  expect((await rpc(b, 'discover')).find((x: any) => x.id === a).status).toBe('Akşam sinemaya gidiyorum');
  expect((await rpc(b, 'person', '$1', [a])).status).toBe('Akşam sinemaya gidiyorum');
  expect([await code(set('ara 0532 123 45 67')), await code(set('bak site.com')), await code(set('x')), await code(set('x'.repeat(81)))]).toEqual(['no_contact_status', 'no_contact_status', 'bad_status', 'bad_status']);
  await sql(`update private.profiles set status_until = now() - interval '1 second' where id = $1`, [a]);
  expect((await rpc(b, 'person', '$1', [a])).status).toBe(null);
  await set('kahve?'); expect((await set(null)).profile.status).toBe(null);
});

test('mekân süzgeci, kaydetme, geçmiş, silme, sayaçlar ve veri dökümü', async () => {
  await sql(`delete from private.checkins c using private.cities t where t.id = c.city_id and not t.is_demo`);
  const a = await user('KayıtA', CAFE), b = await user('KayıtB', PARK); const find = async (q = '', c: string | null = null, s = 'near') => (await rpc(a, 'find_venues', '$1,$2,$3', [q, c, s])).map((v: any) => v.name);
  await sql(`delete from private.venues where created_by is null and osm_key is null and city_id = (select id from private.cities where name = 'Testşehir')`);
  expect(await find()).toEqual(['İnci Kahvesi', 'Arka Oda', 'Şehir Parkı']);
  expect([await find('', 'park'), await find('KAHVE'), await find('', null, 'busy'), await find('', null, 'rating'), await find('%')]).toEqual([['Şehir Parkı'], ['İnci Kahvesi'], [], [], []]);
  await venueIn(b, park, PARK, 5); await venueIn(a, cafe, CAFE, 5, 'Güzel.', `{${a}/gecmisfoto1.jpg}`); await user('KayıtC', CAFE).then((c) => venueIn(c, cafe, CAFE, 5));
  expect([await find('', null, 'rating'), await find('', null, 'busy')]).toEqual([['İnci Kahvesi', 'Şehir Parkı'], ['İnci Kahvesi', 'Şehir Parkı']]);
  const save = (v: string) => rpc(a, 'toggle_saved', '$1', [v]);
  expect([await save(park), await find('', null, 'saved'), await save(park), await find('', null, 'saved')]).toEqual([true, ['Şehir Parkı'], false, []]);
  await save(bar); expect((await rpc(a, 'venue', '$1', [bar])).saved).toBe(true); expect((await rpc(b, 'venue', '$1', [bar])).saved).toBe(false);
  await hood(a, CAFE);
  const h = await rpc(a, 'my_checkins'); expect(h.map((x: any) => [x.name, x.rating, x.photos.length, x.active])).toEqual([['Batı Mahallesi', null, 0, true], ['İnci Kahvesi', 5, 1, false]]);
  expect(await rpc(a, 'my_stats')).toMatchObject({ checkins: 2, venues: 1, hoods: 1, categories: 1, rated: 1, photos: 1, regular: 1 });
  expect(await code(rpc(b, 'delete_checkin', '$1', [h[1].id]))).toBe('not_found');
  const dump = await rpc(a, 'export_me'); expect(dump).toMatchObject({ hesap: { eposta: expect.any(String) }, profil: { name: 'KayıtA' }, checkinler: [{ yer: 'İnci Kahvesi', puan: 5 }, {}], kaydedilen_mekanlar: ['Arka Oda'] });
  expect(JSON.stringify(dump)).not.toContain('KayıtB');
  expect(await rpc(a, 'delete_checkin', '$1', [h[1].id])).toEqual([`${a}/gecmisfoto1.jpg`]);
  expect((await rpc(a, 'venue', '$1', [cafe])).rating_count).toBe(1);
});

test('soru oyunu: cevaplar ikisi de yazınca açılır, bir kez yazılır, liste haber verir', async () => {
  const a = await user('Soran', CAFE), b = await user('Yanıtlayan', CAFE), c = await user('Yabancı', CAFE); await swipe(a, b, true); const { match_id: m } = await swipe(b, a, true);
  const ask = (u: string, q: string, x: string) => rpc(u, 'ask_question', '$1,$2,$3', [m, q, x]), ans = (u: string, id: number, x: string) => rpc(u, 'answer_question', '$1,$2', [id, x]);
  expect(await code(ask(a, 'Kısa', 'x'))).toBe('bad_question'); expect(await code(ask(a, 'Deniz mi, dağ mı?', ' '))).toBe('bad_reply'); expect(await code(ask(c, 'Deniz mi, dağ mı?', 'Dağ'))).toBe('no_match');
  const g = await ask(a, 'Deniz mi, dağ mı?', 'Deniz'); expect(g.question).toEqual({ mine: 'Deniz', theirs: null, answered: false });
  expect(await code(ask(a, 'Kahve mi, çay mı?', 'Çay'))).toBe('question_open');
  const [seen] = await rpc(b, 'messages', '$1', [m]); expect(seen.question).toEqual({ mine: null, theirs: null, answered: true }); expect(JSON.stringify([seen, await rpc(b, 'matches')])).not.toContain('"Deniz"');
  expect(await code(ans(a, g.id, 'Dağ'))).toBe('not_found'); expect(await code(ans(c, g.id, 'Dağ'))).toBe('no_match'); await rpc(a, 'messages', '$1', [m]);
  expect((await rpc(a, 'matches'))[0]).toMatchObject({ my_turn: false, news: false });
  expect((await ans(b, g.id, 'Dağ')).question).toEqual({ mine: 'Dağ', theirs: 'Deniz', answered: true }); expect(await code(ans(b, g.id, 'Deniz'))).toBe('not_found');
  const row = (await rpc(a, 'matches'))[0]; expect(row).toMatchObject({ my_turn: true, news: true, unread: 0 }); expect(row.last.body).toBe('Cevaplar açıldı: Deniz mi, dağ mı?');
  const [now] = await rpc(a, 'messages', '$1,$2', [m, g.rev]); expect(now.question.theirs).toBe('Dağ'); expect((await rpc(a, 'matches'))[0].news).toBe(false);
  await rpc(a, 'report', '$1,$2,$3', ['message', String(g.id), 'taciz']); const [{ evidence: ev, target_user: who }] = await sql(`select evidence, target_user from private.reports where kind = 'message' and target_id = $1`, [String(g.id)]);
  expect(who).toBe(b); expect(ev.body).toBe('Soru: Deniz mi, dağ mı? / Cevap: Dağ'); expect(JSON.stringify(await rpc(b, 'export_me'))).toContain('Dağ');
  await ask(a, 'Kahve mi, çay mı?', 'Çay');
});

test('fotoğraf onayı: moderatör yoksa kapalı, poz taze olmalı, yeni fotoğraf rozeti düşürür', async () => {
  const a = await user('Onaylı', CAFE), mod = await user('Bakan', CAFE), x = await user('Gören', CAFE); const path = `${a}/onaycekimi1.jpg`;
  await sql('delete from private.moderators'); expect((await rpc(a, 'me')).verify).toEqual({ open: false, status: null }); expect(await code(rpc(a, 'start_verification'))).toBe('not_found');
  await sql('insert into private.moderators values ($1)', [mod]); expect(await code(rpc(a, 'submit_verification', '$1', [path]))).toBe('too_late');
  expect((await rpc(a, 'start_verification')).gesture).toBeWithin(0, 16); expect(await code(rpc(a, 'submit_verification', '$1', [`${x}/onaycekimi1.jpg`]))).toBe('bad_photos');
  await sql(`update private.verifications set created_at = now() - interval '16 minutes' where user_id = $1`, [a]); expect(await code(rpc(a, 'submit_verification', '$1', [path]))).toBe('too_late');
  await rpc(a, 'start_verification'); await rpc(a, 'submit_verification', '$1', [path]); expect((await rpc(a, 'me')).verify.status).toBe('pending'); expect(await code(rpc(a, 'start_verification'))).toBe('not_found');
  expect(await code(rpc(a, 'mod_verifications'))).toBe('forbidden'); expect(await code(rpc(a, 'mod_verify', '$1,$2', [a, true]))).toBe('forbidden');
  expect((await rpc(mod, 'mod_verifications'))[0]).toMatchObject({ user_id: a, path, photos: [`${a}/profilfoto1.jpg`] });
  expect((await rpc(x, 'person', '$1', [a])).verified).toBe(false); expect(await rpc(mod, 'mod_verify', '$1,$2', [a, true])).toEqual([path]);
  expect((await rpc(x, 'person', '$1', [a])).verified).toBe(true); expect((await rpc(x, 'discover')).find((c: any) => c.id === a).verified).toBe(true); expect((await sql('select path from private.verifications where user_id = $1', [a]))[0].path).toBeNull();
  await rpc(a, 'save_profile', '$1,$2,$3,$4::text[],$5', ['Onaylı', '1995-05-05', 'Kahve severim.', `{${a}/profilfoto1.jpg,${a}/baskabiri22.jpg}`, true]);
  expect((await rpc(x, 'person', '$1', [a])).verified).toBe(false); expect((await rpc(a, 'me')).verify.status).toBe('stale');
  for (let i = 0; i < 4; i++) await code(rpc(a, 'start_verification')); expect(await code(rpc(a, 'start_verification'))).toBe('rate_limit');
});

test('keşfet: eşit yakınlıkta seni beğenen önce gelir ama işaretlenmez', async () => {
  await sql(`delete from auth.users where email like 'u%'`);
  const me = await user('Ben', CAFE), eski = await user('Beğenen', CAFE), yeni = await user('Yeni', CAFE); await swipe(eski, me, true);
  const cards = await rpc(me, 'discover'); expect(cards.map((c: any) => c.id)).toEqual([eski, yeni]); expect(Object.keys(cards[0]).sort()).toEqual(Object.keys(cards[1]).sort()); expect(JSON.stringify(cards)).not.toContain('liked');
});

test('nabız: liste değişmediyse yalnızca özet döner', async () => {
  const a = await user('Nabız', CAFE), b = await user('Atım', CAFE); await swipe(a, b, true); const { match_id: m } = await swipe(b, a, true);
  const one = await rpc(a, 'pulse', '$1', ['']); expect(one.matches.length).toBe(1); expect(one.city).toMatchObject({ unread: 0 });
  const two = await rpc(a, 'pulse', '$1', [one.tag]); expect(two.matches).toBeUndefined(); expect(two.tag).toBe(one.tag);
  await rpc(b, 'send_message', '$1,$2', [m, 'selam']); const three = await rpc(a, 'pulse', '$1', [one.tag]); expect(three.matches[0]).toMatchObject({ unread: 1, my_turn: true });
});

test('aynı gönderim iki kez denenirse tek mesaj yazılır', async () => {
  const a = await user('Kopuk', CAFE), b = await user('Hat', CAFE); await swipe(a, b, true); const { match_id: m } = await swipe(b, a, true); const no = crypto.randomUUID();
  const send = (u: string, t: string, k: string | null) => rpc(u, 'send_message', '$1,$2,$3', [m, t, k]);
  const [x, y] = await Promise.all([send(a, 'tek', no), send(a, 'tek', no)]), z = await send(a, 'tek', no); expect(new Set([x.id, y.id, z.id]).size).toBe(1);
  await send(b, 'benimki', no); await send(a, 'numarasız', null); await send(a, 'numarasız', null); expect((await rpc(a, 'messages', '$1', [m])).length).toBe(4);
});

test('mahalle sayfası ve hareketli saatler: 5 kişiden az ise saat gösterilmez', async () => {
  await sql(`delete from auth.users where email like 'u%'`); const us = []; for (let i = 0; i < 5; i++) us.push(await user('Kişi' + 'abcde'[i], CAFE));
  for (const u of us.slice(0, 4)) await venueIn(u, cafe, CAFE); expect((await rpc(us[0]!, 'venue', '$1', [cafe])).hours).toBeNull();
  await venueIn(us[4]!, cafe, CAFE); const h = (await rpc(us[0]!, 'venue', '$1', [cafe])).hours; expect(h.length).toBe(8); expect(h.reduce((a: number, b: number) => a + b)).toBe(5);
  const hd = await rpc(us[0]!, 'hood'); expect(hd).toMatchObject({ name: 'Batı Mahallesi', now: 5, week: 5 }); expect(hd.venues.map((v: any) => v.name)).toEqual(['İnci Kahvesi']); expect(JSON.stringify(hd)).not.toContain('Kişia');
});

test('şikayet sonucu şikayet edene, kaldırma nedeni içerik sahibine bildirilir', async () => {
  const a = await user('Sahip', CAFE), b = await user('Bildiren', CAFE), mod = await user('Hakem', CAFE); await sql('insert into private.moderators values ($1) on conflict do nothing', [mod]);
  await rpc(b, 'report', '$1,$2,$3', ['user', a, 'sahte']); expect((await rpc(b, 'my_reports'))[0]).toMatchObject({ kind: 'user', reason: 'sahte', result: 'open' });
  const [{ id }] = await sql(`select id from private.reports where target_user = $1`, [a]); await rpc(mod, 'mod_resolve', '$1,$2', [id, 'remove']);
  expect((await rpc(b, 'my_reports'))[0].result).toBe('acted'); expect(await rpc(a, 'my_reports')).toEqual([]);
  const n = (await rpc(a, 'me')).notices; expect(n).toMatchObject([{ kind: 'user', reason: 'sahte' }]); expect(JSON.stringify(n)).not.toContain(b); await rpc(a, 'seen_notices'); expect((await rpc(a, 'me')).notices).toEqual([]);
});

test('yeniden denenen istekler kaydı çoğaltmaz', async () => {
  const a = await user('Tekrar', CAFE), b = await user('Eden', CAFE); await swipe(a, b, true); const { match_id: m } = await swipe(b, a, true); const n = async (q: string) => (await sql(q, [a]))[0].n;
  const foto = `{${a}/mekanfoto1.jpg}`; await venueIn(a, cafe, CAFE, 4, 'Güzel yer', foto); await venueIn(a, cafe, CAFE, 4, 'Güzel yer', foto);
  expect(await n('select count(*)::int n from private.checkins where user_id = $1')).toBe(1); expect(await n('select count(*)::int n from private.venue_photos p join private.checkins c on c.id = p.checkin_id where c.user_id = $1')).toBe(1);
  await venueIn(a, cafe, CAFE, 5, 'Fikrimi değiştirdim'); expect(await n('select count(*)::int n from private.checkins where user_id = $1')).toBe(2);
  const c1 = await rpc(a, 'send_city_message', '$1', ['Tekrar deniyorum']), c2 = await rpc(a, 'send_city_message', '$1', ['Tekrar deniyorum']); expect(c2.id).toBe(c1.id);
  await sql(`update private.city_messages set created_at = now() - interval '2 minutes' where id = $1`, [c1.id]); expect(await code(rpc(a, 'send_city_message', '$1', ['Tekrar deniyorum']))).toBe('duplicate');
  const when = new Date(Date.now() + 864e5).toISOString(), p1 = await rpc(a, 'propose_meetup', '$1,$2,$3', [m, cafe, when]), p2 = await rpc(a, 'propose_meetup', '$1,$2,$3', [m, cafe, when]); expect(p2.id).toBe(p1.id);
  const q1 = await rpc(a, 'ask_question', '$1,$2,$3', [m, 'Deniz mi, dağ mı?', 'Deniz']), q2 = await rpc(a, 'ask_question', '$1,$2,$3', [m, 'Deniz mi, dağ mı?', 'Deniz']); expect(q2.id).toBe(q1.id);
  expect(await code(rpc(a, 'ask_question', '$1,$2,$3', [m, 'Kahve mi, çay mı?', 'Çay']))).toBe('question_open');
});

test('temizlik: süresi dolanlar silinir, sürenler kalır', async () => {
  const a = await user('Temiz', CAFE), b = await user('Pak', CAFE); await swipe(a, b, true); const { match_id: m } = await swipe(b, a, true);
  const send = (t: string) => rpc(a, 'send_message', '$1,$2', [m, t]), eski = await send('eski söz'), yeni = await send('yeni söz');
  for (const g of [eski, yeni]) await rpc(a, 'unsend_message', '$1', [g.id]);
  await sql(`update private.messages set unsent_at = now() - interval '31 days' where id = $1`, [eski.id]);
  await rpc(a, 'set_status', '$1', ['Sahilde yürüyüş']); await rpc(b, 'set_status', '$1', ['Kahve molası']); await sql(`update private.profiles set status_until = now() - interval '1 minute' where id = $1`, [b]);
  await sql(`update private.presence set updated_at = now() - interval '31 days' where user_id = $1`, [b]);
  await sql('select private.sweep()');
  expect((await sql('select unsent_body from private.messages where id = any($1::bigint[]) order by id', [`{${eski.id},${yeni.id}}`])).map((x) => x.unsent_body)).toEqual([null, 'yeni söz']);
  expect((await sql('select status from private.profiles where id = any($1::uuid[]) order by status nulls last', [`{${a},${b}}`])).map((x) => x.status)).toEqual(['Sahilde yürüyüş', null]);
  expect((await sql('select user_id from private.presence where user_id = any($1::uuid[])', [`{${a},${b}}`])).map((x) => x.user_id)).toEqual([a]);
  expect((await sql(`select count(*)::int n from private.presence p join private.cities c on c.id = p.city_id where c.is_demo`))[0].n).toBeGreaterThan(0);
  await ping(b, CAFE); expect((await rpc(b, 'matches')).length).toBe(1);
});
test('yeni fonksiyonlar girişsiz çağrılamaz ve her public fonksiyon kapalı listede', async () => {
  const open = await sql(`select p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and (has_function_privilege('anon', p.oid, 'execute') or not p.prosecdef or p.proconfig is null)`);
  // Tek istisna: telefonun arka planda oturumsuz sorduğu, anahtar isteyen bildirim sorgusu.
  expect(open.map((x) => x.proname)).toEqual(['notify_check']); expect(await sql(`select 1 from pg_proc p where p.proname = 'notify_check' and (not p.prosecdef or p.proconfig is null)`)).toEqual([]);
  const admin = await sql(`select p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'admin%' and has_function_privilege('authenticated', p.oid, 'execute')`); expect(admin).toEqual([]);
});

// ───────────── Saldırı denemeleri ─────────────
const put = (u: string, name: string, bucket = 'photos') => as('authenticated', u, `insert into storage.objects (bucket_id, name) values ($1, $2)`, [bucket, name]).then(() => 'OK', () => 'RED');
const photos = (u: string, l: string[], bio = 'Kahve ve uzun yürüyüş.', name = 'Ad Soyad') => rpc(u, 'save_profile', '$1,$2,$3,$4::text[],$5', [name, '1995-05-05', bio, `{${l.join()}}`, true]);

test('saldırı: mekân fotoğrafı kişinin o an orada olduğunu ya da gizlediği check-in’i ele vermez', async () => {
  const a = await user('Fotocu', CAFE), dis = await user('Uzaktan', PARK), ic = await user('İçeride', CAFE); const path = `${a}/kahvefoto1.jpg`, seen = async (u: string) => JSON.stringify(await rpc(u, 'venue', '$1', [cafe])).includes(path);
  await venueIn(a, cafe, CAFE, 5, null, `{${path}}`); await venueIn(ic, cafe, CAFE);
  expect(await seen(a)).toBe(true); expect(await seen(ic)).toBe(true); expect(await seen(dis)).toBe(false);
  await rpc(a, 'check_out'); expect(await seen(dis)).toBe(true); await rpc(a, 'set_hide_checkins', '$1', [true]); expect(await seen(dis)).toBe(false); expect(await seen(ic)).toBe(false); expect(await seen(a)).toBe(true);
});

test('saldırı: profildeki ya da onaylanmış fotoğrafın dosyası aynı adla değiştirilemez', async () => {
  const a = await user('Değiştiren', CAFE), b = await user('Komşu', CAFE), mod = await user('Bakıcı', CAFE); await sql('insert into private.moderators values ($1) on conflict do nothing', [mod]); const f = `${a}/gercekyuz1.jpg`;
  expect(await put(a, `${b}/baskasinin.jpg`)).toBe('RED'); expect(await put(a, `${a}/kotu.html`)).toBe('RED'); expect(await put(a, `${a}/../${b}/xxxxxxxx.jpg`)).toBe('RED');
  expect(await put(a, f)).toBe('OK'); expect(await put(a, f.replace('.jpg', '_k.jpg'))).toBe('OK'); await photos(a, [f]);
  await rpc(a, 'start_verification'); await rpc(a, 'submit_verification', '$1', [`${a}/onaycekim9.jpg`]); await rpc(mod, 'mod_verify', '$1,$2', [a, true]);
  await sql(`delete from storage.objects where name like $1`, [a + '/%']);   // kendi dosyasını silebilir
  expect(await put(a, f)).toBe('RED'); expect(await put(a, f.replace('.jpg', '_k.jpg'))).toBe('RED');
  await photos(a, [`${a}/baskasinin1.jpg`]); expect(await put(a, f)).toBe('RED'); await photos(a, [f]); expect((await rpc(b, 'person', '$1', [a])).verified).toBe(true);
});

test('saldırı: depo günlük sınırla dolar, yasaklı yükleyemez', async () => {
  const a = await user('Doldurucu', CAFE); for (let i = 0; i < 200; i++) await sql(`insert into storage.objects (bucket_id, name) values ('photos', $1)`, [`${a}/dolgu${String(i).padStart(5, '0')}.jpg`]);
  expect(await put(a, `${a}/birfazla1.jpg`)).toBe('RED'); await sql(`update storage.objects set created_at = now() - interval '2 days' where name like $1`, [a + '/%']); expect(await put(a, `${a}/birfazla1.jpg`)).toBe('OK');
  await sql('update private.profiles set banned_at = now() where id = $1', [a]); expect(await put(a, `${a}/yasakli01.jpg`)).toBe('RED');
});

test('saldırı: mola verenin ya da gizli gezinenin yakınlığı kimliği bilinerek sorulamaz', async () => {
  const a = await user('Molada', CAFE), b = await user('İzleyen', CAFE); expect((await rpc(b, 'person', '$1', [a])).proximity).not.toBeNull();
  for (const m of ['paused', 'liked_only']) { await rpc(a, 'set_visibility', '$1', [m]); expect((await rpc(b, 'person', '$1', [a])).proximity).toBeNull(); }
  await swipe(a, b, true); expect((await rpc(b, 'person', '$1', [a])).proximity).not.toBeNull();   // gizli gezinen, beğendiğine görünür
  await swipe(b, a, true); await rpc(a, 'set_visibility', '$1', ['paused']); expect((await rpc(b, 'person', '$1', [a])).proximity).toBeNull();
});

test('saldırı: aynı anda gelen istekler sınırları aşamaz', async () => {
  const a = await user('Yarışçı', CAFE), b = await user('Hedef', CAFE); await swipe(a, b, true); const { match_id: m } = await swipe(b, a, true); const all = (l: Promise<any>[]) => Promise.all(l.map(code)).then((r) => r.filter((x) => x === 'OK').length);
  expect(await all(['Bir', 'İki', 'Üç', 'Dört'].map((x) => rpc(a, 'ask_question', '$1,$2,$3', [m, `${x} mi, beş mi?`, 'x'])))).toBe(1);
  const when = (h: number) => new Date(Date.now() + h * 36e5).toISOString(); expect(await all([1, 2, 3, 4, 5, 6].map((h) => rpc(a, 'propose_meetup', '$1,$2,$3', [m, cafe, when(h)])))).toBe(3);
  // öner, iptal et, yine öner: istek yağmuru dakikada 30 yazıda durur
  let ok = 0; for (let i = 0; i < 40; i++) { try { const g = await rpc(a, 'propose_meetup', '$1,$2,$3', [m, cafe, when(10 + i)]); await rpc(a, 'answer_meetup', '$1,$2', [g.id, 'cancelled']); ok++; } catch (e: any) { if (e.message === 'too_many_meetups') { await sql(`update private.meetups set status = 'declined'`); continue; } expect(e.message).toBe('rate_limit'); break; } } expect(ok).toBeLessThan(30);
  await sql(`insert into private.swipes (from_id, to_id, liked) select $1, id, true from private.profiles where id <> $1 and id <> $2 on conflict do nothing`, [b, a]); const have = (await sql(`select count(*)::int n from private.swipes where from_id = $1 and liked`, [b]))[0].n;
  const c = await user('Beğenen', CAFE); const ids: string[] = []; for (let i = 0; i < 105; i++) ids.push((await sql(`insert into auth.users (email) values ($1) returning id`, [`y${n}-${i}@t.t`]))[0].id);
  await sql(`insert into private.profiles (id, name, birth_date, bio) select id, 'Kalabalık', '1990-01-01', 'Kahve severim, gezerim.' from auth.users where email like $1`, [`y${n}-%`]); await sql(`insert into private.presence (user_id, city_id, neighborhood_id, lat, lon) select id, (select city_id from private.presence where user_id = $1), null, 39.05, 30.05 from auth.users where email like $2`, [c, `y${n}-%`]);
  expect(await all(ids.map((x) => swipe(c, x, true)))).toBe(100); expect(have).toBeGreaterThan(0); await sql(`delete from auth.users where email like $1`, [`y${n}-%`]);
}, 30000);

test('saldırı: herkese açık yazıya telefon, bağlantı ya da yetkili adı konamaz', async () => {
  const a = await user('Reklamcı', CAFE); const f = [`${a}/profilfoto1.jpg`], det = (job: string | null, prompts: any[] = []) => rpc(a, 'save_details', '$1,$2,$3::text[],$4::text::jsonb,$5::uuid[]', [job, null, '{}', JSON.stringify(prompts), '{}']);
  expect(await code(photos(a, f, 'Bana yaz: 0532 123 45 67'))).toBe('no_contact_public'); expect(await code(photos(a, f, undefined, 'Ali wa.me/90'))).toBe('no_contact_public');
  expect(await code(det('0 532 123 45 67'))).toBe('no_contact_public'); expect(await code(det(null, [{ q: 'pazar', a: 'www.kazan.com' }]))).toBe('no_contact_public');
  expect(await code(venueIn(a, cafe, CAFE, 1, 'Eski sevgilim burada çalışıyor 0532 123 45 67'))).toBe('no_contact_public'); expect(await code(rpc(a, 'add_venue', '$1,$2,$3,$4,$5,$6', ['Ara 05321234567', 'kafe', ...at(CAFE)]))).toBe('no_contact_public');
  for (const x of ['Semtdaş Destek', 'MODERATÖR', 'Yönetici Ali']) expect(await code(photos(a, f, undefined, x))).toBe('reserved_name');
  for (const x of ['\u200b\u200b\u200b', 'Ali\u202eknaB', '....', '12345']) expect(await code(photos(a, f, undefined, x))).toBe('bad_name');
  for (const x of ['İğdem Şöförcan', 'Özgür', 'Ayşe-Nur', 'Лена', 'Zoë']) expect(await code(photos(a, f, undefined, x))).toBe('OK');
  expect(await code(photos(a, f, '1995-2001 arası İzmir, sonra Ankara. 3 kedi, 2 bisiklet.'))).toBe('OK');
});

test('moderatör profili kaldırınca tanıtım yazısı da gider; haritadaki mekân toplu şikayetle gizlenemez', async () => {
  const a = await user('Kötü', CAFE), mod = await user('Hâkim', CAFE); await sql('insert into private.moderators values ($1) on conflict do nothing', [mod]); await photos(a, [`${a}/profilfoto1.jpg`], 'Çok kırıcı bir tanıtım yazısı.');
  const rs = []; for (const x of ['Bir', 'İki', 'Üç']) rs.push(await user('Şikayet' + x, CAFE)); await rpc(rs[0]!, 'report', '$1,$2,$3', ['user', a, 'nefret']); const [{ id }] = await sql(`select id from private.reports where target_user = $1`, [a]); await rpc(mod, 'mod_resolve', '$1,$2', [id, 'remove']);
  expect((await rpc(a, 'me')).profile.bio).not.toContain('kırıcı');
  for (const r of rs) await rpc(r, 'report', '$1,$2,$3', ['venue', cafe, 'spam']); expect((await sql('select hidden from private.venues where id = $1', [cafe]))[0].hidden).toBe(false); await sql(`delete from private.reports where kind = 'venue'`);
});

test('veri dökümü geri alınan mesajı, beğeni notunu ve bildirimleri de içerir, başkasının kimliğini içermez', async () => {
  const a = await user('Dökümcü', CAFE), b = await user('Öteki', CAFE), c = await user('Notlu', CAFE); await swipe(a, b, true); const { match_id: m } = await swipe(b, a, true);
  const g = await rpc(a, 'send_message', '$1,$2', [m, 'geri alınacak söz']); await rpc(a, 'unsend_message', '$1', [g.id]); await rpc(a, 'swipe', '$1,$2,$3', [c, true, 'sana notum var']); const s = JSON.stringify(await rpc(a, 'export_me'));
  expect(s).toContain('geri alınacak söz'); expect(s).toContain('sana notum var'); for (const x of [b, c]) expect(s).not.toContain(x);
});

const moderator = async (name: string) => { const m = await user(name, CAFE); await sql('insert into private.moderators values ($1) on conflict do nothing', [m]); return m; };
const banned = async (mod: string, who: string, reason: string) => {
  const r = await user('İhbarcı', CAFE); await rpc(r, 'report', '$1,$2,$3', ['user', who, reason]);
  return rpc(mod, 'mod_resolve', '$1,$2', [(await sql(`select id from private.reports where target_user = $1 and status = 'open'`, [who]))[0].id, 'ban']);
};
const match = async (a: string, b: string) => { await swipe(a, b, true); return (await swipe(b, a, true)).match_id as string; };

test('itiraz: kapatılan hesap bir kez itiraz eder, kabul edilince geri açılır, fotoğrafları o zamana dek durur', async () => {
  const mod = await moderator('İtirazcı Mod'), a = await user('Haklı', CAFE), b = await user('Haksız', CAFE), seen = await user('Seyirci', CAFE);
  expect(await code(rpc(a, 'appeal', '$1', ['Neden kapandı anlamadım.']))).toBe('not_found');
  expect(await banned(mod, a, 'sahte')).toEqual([]); await banned(mod, b, 'taciz');
  expect((await rpc(a, 'me')).ban).toMatchObject({ reason: 'sahte', appeal: null }); expect(await code(rpc(seen, 'person', '$1', [a]))).toBe('not_found');
  expect(await code(rpc(a, 'appeal', '$1', ['kısa']))).toBe('bad_appeal');
  for (const x of [a, b]) await rpc(x, 'appeal', '$1', ['Fotoğraflar bana ait, onaylatabilirim.']);
  expect(await code(rpc(a, 'appeal', '$1', ['Bir kez daha yazıyorum.']))).toBe('appeal_sent'); expect((await rpc(a, 'me')).ban.appeal.open).toBe(true);
  expect(await code(rpc(seen, 'mod_appeals'))).toBe('forbidden'); expect(await code(rpc(a, 'mod_decide_appeal', '$1,$2', [1, true]))).toBe('forbidden');
  const q = (await rpc(mod, 'mod_appeals')) as any[]; const qa = q.find((x) => x.name === 'Haklı'), qb = q.find((x) => x.name === 'Haksız'); expect(qa).toMatchObject({ ban: true, reason: 'sahte' }); expect(qa.evidence.photos).toEqual([`${a}/profilfoto1.jpg`]);
  expect(await rpc(mod, 'mod_decide_appeal', '$1,$2,$3', [qa.id, true, 'Özür dileriz.'])).toEqual([]); expect(await rpc(mod, 'mod_decide_appeal', '$1,$2,$3', [qb.id, false, 'Mesajlar açıkça tehdit içeriyor.'])).toEqual([`${b}/profilfoto1.jpg`]);
  const me = await rpc(a, 'me'); expect(me).toMatchObject({ banned: false, ban: null }); expect(me.profile.photos).toEqual([`${a}/profilfoto1.jpg`]); expect(me.notices[0]).toMatchObject({ kind: 'itiraz', reason: 'kabul', note: 'Özür dileriz.' });
  expect((await rpc(b, 'me')).ban.appeal).toMatchObject({ open: false, answer: 'Mesajlar açıkça tehdit içeriyor.' }); expect(await code(rpc(b, 'appeal', '$1', ['Karara katılmıyorum, tekrar bakın.']))).toBe('appeal_sent');
  expect(Number((await sql(`select count(*) c from private.banned_emails e join auth.users u on private.email_hash(u.email) = e.email_hash where u.id = $1`, [a]))[0].c)).toBe(0);
  expect(await code(rpc(mod, 'mod_decide_appeal', '$1,$2', [qa.id, false]))).toBe('not_found');
});

test('itiraz: cinsel içerikte fotoğraf hemen silinir; itirazsız hesabın fotoğrafı 30 gün sonra', async () => {
  const mod = await moderator('Temizlik Mod'), a = await user('Kapanan', CAFE), b = await user('Bekleyen', CAFE);
  expect(await banned(mod, a, 'cinsel')).toEqual([`${a}/profilfoto1.jpg`]); expect(await banned(mod, b, 'spam')).toEqual([]);
  expect(await rpc(mod, 'mod_expired_files')).toEqual([]); await sql(`update private.profiles set banned_at = now() - interval '31 days' where id = $1`, [b]);
  await rpc(b, 'appeal', '$1', ['Reklam yapmadım, yanlışlık var.']); expect(await rpc(mod, 'mod_expired_files')).toEqual([]);
  await rpc(mod, 'mod_decide_appeal', '$1,$2', [(await rpc(mod, 'mod_appeals')).find((x: any) => x.name === 'Bekleyen').id, true]); expect((await rpc(b, 'me')).profile.photos.length).toBe(1);
  await sql(`update private.profiles set banned_at = now() - interval '31 days' where id = $1`, [b]); expect(await rpc(mod, 'mod_expired_files')).toEqual([`${b}/profilfoto1.jpg`]); expect(await code(rpc(a, 'mod_expired_files'))).toBe('forbidden');
});

test('kaldırılan içeriğe itiraz: kabul edilirse yorum geri gelir, başkasının bildirimine itiraz edilemez', async () => {
  const mod = await moderator('Yorum Mod'), a = await user('Yorumcu', CAFE), b = await user('Şikayetçi', CAFE); await venueIn(a, cafe, CAFE, 2, 'Servis yavaştı, garson ilgisizdi.');
  const [{ id: c }] = await sql(`select id from private.checkins where user_id = $1`, [a]); await rpc(b, 'report', '$1,$2,$3', ['comment', c, 'telif']);
  await rpc(mod, 'mod_resolve', '$1,$2', [(await sql(`select id from private.reports where target_user = $1`, [a]))[0].id, 'remove']); const [nt] = (await rpc(a, 'me')).notices;
  expect(await code(rpc(b, 'appeal', '$1,$2', ['Bu bildirim benim değil.', nt.id]))).toBe('not_found'); await rpc(a, 'appeal', '$1,$2', ['Gerçek deneyimimi yazdım.', nt.id]); await rpc(a, 'seen_notices');
  const it = (await rpc(mod, 'mod_appeals')).find((x: any) => x.name === 'Yorumcu'); expect(it).toMatchObject({ ban: false, kind: 'comment', reason: 'telif', evidence: { comment: 'Servis yavaştı, garson ilgisizdi.' } });
  await rpc(mod, 'mod_decide_appeal', '$1,$2', [it.id, true]); expect((await sql('select comment_hidden h from private.checkins where id = $1', [c]))[0].h).toBe(false); expect((await rpc(a, 'me')).notices).toMatchObject([{ kind: 'itiraz', reason: 'kabul' }]);
  expect(await code(rpc(a, 'appeal', '$1,$2', ['İtiraz sonucuna itiraz.', (await rpc(a, 'me')).notices[0].id]))).toBe('not_found');
});

test('bildirim anahtarı: oturumsuz sorulur, yalnızca sayı ve saat döner, engel ve kapatma sonrası susar', async () => {
  const a = await user('Uyuyan', CAFE), b = await user('Yazan', CAFE); const k = await rpc(a, 'notify_on') as string; const ask = async (key: string) => (await as('anon', null, 'select public.notify_check($1) r', [key]))[0].r;
  expect(k).toMatch(/^[0-9a-f]{64}$/); expect(JSON.stringify(await sql('select * from private.notice_keys'))).not.toContain(k); expect(await ask(k)).toMatchObject({ mesaj: 0, mesaj_at: null, esles_at: null, bulusma_at: null });
  const m = await match(a, b); await rpc(b, 'send_message', '$1,$2', [m, 'gizli kalacak söz']); await rpc(b, 'send_message', '$1,$2', [m, 'ikinci']); let r = await ask(k);
  expect(r.mesaj).toBe(2); expect(Math.abs(r.mesaj_at - Date.now() / 1000)).toBeLessThan(5); expect(r.esles_at).toBeGreaterThan(0); for (const x of ['gizli', 'Yazan', b, m]) expect(JSON.stringify(r)).not.toContain(x);
  await rpc(a, 'messages', '$1', [m]); expect((await ask(k)).mesaj).toBe(0);
  const g = await rpc(b, 'propose_meetup', '$1,$2,$3', [m, cafe, new Date(Date.now() + 40 * 60000).toISOString()]); expect((await ask(k)).bulusma_at).toBe(null); await rpc(a, 'answer_meetup', '$1,$2', [g.id, 'accepted']); expect((await ask(k)).bulusma_at).toBeGreaterThan(Date.now() / 1000);
  await rpc(a, 'send_city_message', '$1', ['selam oda']); await rpc(b, 'send_city_message', '$1,$2::uuid[]', ['@Uyuyan orada mısın', `{${a}}`]); expect((await ask(k)).etiket_at).toBeGreaterThan(0);
  await rpc(a, 'block_user', '$1', [b]); expect(await ask(k)).toMatchObject({ mesaj: 0, esles_at: null, etiket_at: null, bulusma_at: null });
  expect(await ask('0'.repeat(64))).toBe(null); expect(await code(as('anon', null, 'select public.notify_on()'))).toContain('permission denied');
  const more: string[] = []; for (let i = 0; i < 5; i++) more.push(await rpc(a, 'notify_on')); expect(await ask(k)).toBe(null); expect(await ask(more[4]!)).not.toBe(null);
  await rpc(a, 'notify_off', '$1', [more[4]]); expect(await ask(more[4]!)).toBe(null); await sql('update private.profiles set banned_at = now() where id = $1', [a]); expect(await ask(more[3]!)).toBe(null);
});

test('yardım, hata kaydı, bekleme listesi ve yönetim özeti', async () => {
  const mod = await moderator('Özet Mod'), a = await user('Testçi', NOWHERE), b = await user('Komşu', NOWHERE);
  for (let i = 0; i < 5; i++) await rpc(a, 'send_feedback', '$1,$2,$3', ['sorun', `Kamera açılmadı ${i}`, 'Android 15, 1.0.30']); expect(await code(rpc(a, 'send_feedback', '$1,$2', ['oneri', 'Bir öneri daha']))).toBe('rate_limit'); expect(await code(rpc(b, 'send_feedback', '$1,$2', ['oneri', 'x']))).toBe('bad_feedback');
  for (const x of [a, b, a]) await rpc(x, 'log_error', '$1,$2', ['TypeError: x is undefined', 'Android 15']); expect(await rpc(a, 'wish_city')).toBe(null); await rpc(a, 'wish_city', '$1', [6]); await rpc(a, 'wish_city', '$1', [35]); expect(await rpc(b, 'wish_city', '$1', [35])).toEqual({ plate: 35, count: 2 }); expect(await code(rpc(b, 'wish_city', '$1', [82]))).toBe('not_found');
  expect(await code(rpc(a, 'mod_stats'))).toBe('forbidden'); const s = await rpc(mod, 'mod_stats'); expect(s.wishes).toEqual([{ plate: 35, count: 2 }]); expect(s.errors[0]).toMatchObject({ n: 3 }); expect(s.feedback.length).toBe(5); expect(s.feedback[0]).toMatchObject({ name: 'Testçi', device: 'Android 15, 1.0.30' });
  expect(JSON.stringify(await sql('select * from private.client_errors'))).not.toContain(a); await rpc(mod, 'mod_feedback_done', '$1', [s.feedback[0].id]); expect((await rpc(mod, 'mod_stats')).feedback.length).toBe(4);
  const d = await rpc(a, 'export_me'); expect(d.geri_bildirimlerin.length).toBe(5); expect(d.bekledigin_sehir).toBe(35); await rpc(a, 'delete_account'); expect((await rpc(mod, 'mod_stats')).feedback.length).toBe(0);
});
