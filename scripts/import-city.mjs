// Bir ilin sınırını, mahallelerini ve mekânlarını OpenStreetMap'ten alıp Supabase'e yükler.
// Kullanım: SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... node scripts/import-city.mjs "Eskişehir"
// Veri lisansı ODbL: uygulamada "© OpenStreetMap katkıcıları" ibaresi görünmelidir (Check-in sekmesinde ve Profil > Hakkında ve yasal > Telif ve lisanslar sayfasında var).

const OVERPASS = process.env.OVERPASS_URL || 'https://overpass-api.de/api/interpreter';

// Hassas yerler (okul, hastane, ibadethane, konut) bilerek listede yok.
const CATEGORY = {
  amenity: { cafe: 'kafe', ice_cream: 'kafe', restaurant: 'restoran', fast_food: 'restoran', food_court: 'restoran', bar: 'bar', pub: 'bar',
             nightclub: 'bar', cinema: 'kultur', theatre: 'kultur', library: 'kultur', arts_centre: 'kultur', marketplace: 'alisveris' },
  leisure: { park: 'park', garden: 'park', fitness_centre: 'spor', sports_centre: 'spor', bowling_alley: 'spor', stadium: 'spor' },
  tourism: { museum: 'kultur', gallery: 'kultur', attraction: 'kultur', viewpoint: 'park', zoo: 'park' },
  shop: { mall: 'alisveris', books: 'kultur' },
};

export function categoryOf(tags = {}) {
  for (const key of Object.keys(CATEGORY)) if (CATEGORY[key][tags[key]]) return CATEGORY[key][tags[key]];
  return null;
}

// OSM bir sınırı parça parça yollar hâlinde tutar; uç uca ekleyip kapalı halkalar üretir.
export function assembleRings(relation) {
  const parts = (relation.members || [])
    .filter((m) => m.type === 'way' && m.role !== 'inner' && m.geometry?.length > 1)
    .map((m) => m.geometry.map((p) => [p.lon, p.lat]));
  const same = (a, b) => a[0] === b[0] && a[1] === b[1];
  const rings = [];
  while (parts.length) {
    let ring = parts.shift();
    for (let grown = true; grown && !same(ring[0], ring.at(-1)); ) {
      grown = false;
      for (let i = 0; i < parts.length; i++) {
        const p = parts[i], end = ring.at(-1), start = ring[0];
        if (same(p[0], end)) ring = ring.concat(p.slice(1));
        else if (same(p.at(-1), end)) ring = ring.concat([...p].reverse().slice(1));
        else if (same(p.at(-1), start)) ring = p.slice(0, -1).concat(ring);
        else if (same(p[0], start)) ring = [...p].reverse().slice(0, -1).concat(ring);
        else continue;
        parts.splice(i, 1); grown = true; break;
      }
    }
    if (ring.length >= 4 && same(ring[0], ring.at(-1))) rings.push(ring.slice(0, -1));
  }
  return rings;
}

function inside(ring, [x, y]) {
  let hit = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i], [xj, yj] = ring[j];
    if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) hit = !hit;
  }
  return hit;
}

// Halkanın içinde kaldığı kesin bir nokta: ortadan geçen yatay çizginin en uzun iç parçasının ortası.
export function innerPoint(ring) {
  const ys = ring.map((p) => p[1]), y = (Math.min(...ys) + Math.max(...ys)) / 2 + 1e-9;
  const xs = [];
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i], [xj, yj] = ring[j];
    if (yi > y !== yj > y) xs.push(((xj - xi) * (y - yi)) / (yj - yi) + xi);
  }
  xs.sort((a, b) => a - b);
  let best = [ring[0][0], ring[0][1], -1];
  for (let i = 0; i + 1 < xs.length; i += 2) if (xs[i + 1] - xs[i] > best[2]) best = [(xs[i] + xs[i + 1]) / 2, y, xs[i + 1] - xs[i]];
  return [best[0], best[1]];
}

export function convert({ city, districts, neighborhoods, venues }) {
  const rings = assembleRings(city);
  if (!rings.length) throw new Error('Şehir sınırı kapalı bir alan oluşturmuyor.');
  const big = [...rings].sort((a, b) => b.length - a.length)[0];
  const [lon, lat] = innerPoint(big);
  // Overpass sınır komşularını da döndürür; yalnızca ilin içinde kalanlar alınır.
  const inCity = (at) => rings.some((r) => inside(r, at));
  const ilce = districts.map((d) => ({ name: d.tags?.name, rings: assembleRings(d) })).filter((d) => d.name && d.rings.length);
  const mahalle = neighborhoods.map((n) => {
    const r = assembleRings(n);
    if (!r.length || !n.tags?.name) return null;
    const at = innerPoint(r[0]);
    if (!inCity(at)) return null;
    return { osm_id: n.id, name: n.tags.name, rings: r, district: ilce.find((d) => d.rings.some((x) => inside(x, at)))?.name ?? null };
  }).filter(Boolean);
  const mekan = venues.map((v) => {
    const b = v.bounds, category = categoryOf(v.tags);
    const c = b ? { lat: (b.minlat + b.maxlat) / 2, lon: (b.minlon + b.maxlon) / 2 } : v;
    if (!category || !v.tags?.name || c.lat == null || !inCity([c.lon, c.lat])) return null;
    // Büyük alanlarda (park, AVM) yarıçap alanın yarı köşegeni kadardır; noktalar için 80 m.
    const half = b ? Math.hypot((b.maxlat - b.minlat) * 111320, (b.maxlon - b.minlon) * 111320 * Math.cos((c.lat * Math.PI) / 180)) / 2 : 0;
    return { key: `${v.type}/${v.id}`, name: v.tags.name, category, lat: c.lat, lon: c.lon, radius_m: Math.round(Math.max(80, Math.min(600, half + 30))) };
  }).filter(Boolean);
  return { city: { osm_id: city.id, name: city.tags.name, lat, lon, rings }, neighborhoods: mahalle, venues: mekan };
}

async function overpass(query) {
  for (let attempt = 1; ; attempt++) {
    const res = await fetch(OVERPASS, {
      method: 'POST', body: new URLSearchParams({ data: `[out:json][timeout:300];${query}` }),
      headers: { 'User-Agent': 'semtdas-import/1.0' },
    });
    if (res.ok) return (await res.json()).elements;
    if (attempt === 4) throw new Error(`Overpass yanıt vermedi (${res.status}). Biraz sonra yeniden çalıştır.`);
    await new Promise((r) => setTimeout(r, attempt * 20000));
  }
}

async function rpc(name, body) {
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const res = await fetch(`${process.env.SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST', body: JSON.stringify(body),
    headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
  });
  if (!res.ok) throw new Error(`${name}: ${res.status} ${await res.text()}`);
  return res.json();
}

async function main(name) {
  if (!name || !process.env.SUPABASE_URL || !process.env.SUPABASE_SERVICE_ROLE_KEY) {
    throw new Error('Şehir adı, SUPABASE_URL ve SUPABASE_SERVICE_ROLE_KEY gerekli.');
  }
  const safe = name.replace(/["\\]/g, '');
  console.log(`${safe}: sınır aranıyor…`);
  const [city] = await overpass(`rel["boundary"="administrative"]["admin_level"="4"]["name"="${safe}"];out geom;`);
  if (!city) throw new Error(`"${safe}" adında bir il bulunamadı. Adı Türkçe karakterlerle tam yaz (örn. "İzmir").`);
  const area = `area(${3600000000 + city.id})->.a;`;
  const districts = await overpass(`${area}rel(area.a)["boundary"="administrative"]["admin_level"="6"];out geom;`);
  // Türkiye'de mahalleler çoğunlukla 8, bazı yerlerde 10 olarak işlenmiş.
  const neighborhoods = await overpass(`${area}rel(area.a)["boundary"="administrative"]["admin_level"~"^(8|10)$"];out geom;`);
  const filters = Object.entries(CATEGORY).map(([k, v]) => `nwr(area.a)["${k}"~"^(${Object.keys(v).join('|')})$"]["name"];`).join('');
  const venues = await overpass(`${area}(${filters});out bb;`);

  const data = convert({ city, districts, neighborhoods, venues });
  console.log(`${data.neighborhoods.length} mahalle, ${data.venues.length} mekân bulundu. Yükleniyor…`);
  if (!data.neighborhoods.length) console.warn('UYARI: Bu ilde mahalle sınırı yok; mahalle check-in çalışmaz, mekân check-in çalışır.');
  const id = await rpc('admin_import_city', { p: data.city });
  for (let i = 0; i < data.neighborhoods.length; i += 100) await rpc('admin_import_neighborhoods', { p_city: id, p: data.neighborhoods.slice(i, i + 100) });
  for (let i = 0; i < data.venues.length; i += 1000) await rpc('admin_import_venues', { p_city: id, p: data.venues.slice(i, i + 1000) });
  console.log('Bitti.');
}

if (process.argv[1]?.endsWith('import-city.mjs')) main(process.argv[2]).catch((e) => { console.error(e.message); process.exit(1); });
