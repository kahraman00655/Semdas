// OpenStreetMap (Overpass) yanıtına benzeyen küçük, uydurma iki şehir.
const pts = (a) => a.map(([lon, lat]) => ({ lon, lat }));
const way = (a, role = 'outer') => ({ type: 'way', role, geometry: pts(a) });
const rel = (id, name, level, members) => ({ type: 'relation', id, tags: { name, admin_level: level, boundary: 'administrative' }, members });

export const cityA = {
  // Sınır üç parça; biri ters yönde, sıraları karışık.
  city: rel(1, 'Testşehir', '4', [
    way([[30.0, 39.0], [30.2, 39.0]]), way([[30.0, 39.0], [30.0, 39.2]]), way([[30.2, 39.0], [30.2, 39.2], [30.0, 39.2]]),
    way([[30.05, 39.18], [30.06, 39.18], [30.06, 39.19], [30.05, 39.18]], 'inner'),
  ]),
  districts: [rel(2, 'Merkez', '6', [way([[30.0, 39.0], [30.2, 39.0], [30.2, 39.2], [30.0, 39.2], [30.0, 39.0]])])],
  neighborhoods: [
    rel(3, 'Batı Mahallesi', '8', [way([[30.0, 39.0], [30.1, 39.0], [30.1, 39.2], [30.0, 39.2], [30.0, 39.0]])]),
    rel(4, 'Doğu Mahallesi', '10', [way([[30.1, 39.0], [30.2, 39.0], [30.2, 39.2]]), way([[30.1, 39.0], [30.1, 39.2], [30.2, 39.2]])]),
    rel(5, 'Kopuk Mahallesi', '8', [way([[30.1, 39.0], [30.2, 39.0]])]),
    // Sınır komşusu: başka ilin mahallesi, bu ile yazılmamalı.
    rel(7, 'Liman Mahallesi', '8', [way([[30.2, 39.0], [30.4, 39.0], [30.4, 39.2], [30.2, 39.2], [30.2, 39.0]])]),
  ],
  venues: [
    { type: 'node', id: 10, lat: 39.05, lon: 30.05, tags: { name: 'İnci Kahvesi', amenity: 'cafe' } },
    { type: 'way', id: 11, bounds: { minlat: 39.05, maxlat: 39.054, minlon: 30.15, maxlon: 30.155 }, tags: { name: 'Şehir Parkı', leisure: 'park' } },
    { type: 'node', id: 12, lat: 39.051, lon: 30.051, tags: { name: 'Bir İlkokul', amenity: 'school' } },
    { type: 'node', id: 13, lat: 39.0512, lon: 30.05, tags: { name: 'Arka Oda', amenity: 'bar' } },
    { type: 'node', id: 14, lat: 39.05, lon: 30.05, tags: { amenity: 'cafe' } },
  ],
};
export const cityB = {
  city: rel(6, 'Komşuşehir', '4', [way([[30.2, 39.0], [30.4, 39.0], [30.4, 39.2], [30.2, 39.2], [30.2, 39.0]])]),
  districts: [], neighborhoods: [rel(7, 'Liman Mahallesi', '8', [way([[30.2, 39.0], [30.4, 39.0], [30.4, 39.2], [30.2, 39.2], [30.2, 39.0]])])],
  venues: [{ type: 'node', id: 20, lat: 39.1, lon: 30.3, tags: { name: 'Liman Lokantası', amenity: 'restaurant' } }],
};
