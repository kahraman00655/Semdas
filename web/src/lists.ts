// Profil ayrıntılarındaki seçenekler. Anahtarlar sunucudakiyle (0004_profil_ayrintilari.sql) aynı olmalı.
export const INTERESTS: Record<string, string> = {
  kahve: 'Kahve', yuruyus: 'Yürüyüş', bisiklet: 'Bisiklet', kosu: 'Koşu', yuzme: 'Yüzme', futbol: 'Futbol', basketbol: 'Basketbol', fitness: 'Fitness', yoga: 'Yoga',
  kamp: 'Kamp', seyahat: 'Seyahat', fotograf: 'Fotoğraf', sinema: 'Sinema', dizi: 'Dizi', tiyatro: 'Tiyatro', konser: 'Konser', muzik: 'Müzik yapmak', plak: 'Plak',
  kitap: 'Kitap', yemek: 'Yemek yapmak', tatli: 'Tatlı', sokak: 'Sokak lezzetleri', oyun: 'Video oyunu', kutuoyunu: 'Kutu oyunu', satranc: 'Satranç', resim: 'Resim',
  seramik: 'Seramik', dans: 'Dans', kedi: 'Kediler', kopek: 'Köpekler', dil: 'Yeni dil', muze: 'Müze', gonullu: 'Gönüllülük', motosiklet: 'Motosiklet',
};
export const GENDERS: Record<string, string> = { kadin: 'Kadın', erkek: 'Erkek', diger: 'Diğer' };
export const WANTS: Record<string, string> = { kadin: 'Kadınlar', erkek: 'Erkekler', diger: 'Diğer' };
export const INTENTS: Record<string, string> = { arkadas: 'Yeni arkadaşlar', sohbet: 'Sohbet', etkinlik: 'Etkinlik arkadaşı', iliski: 'Ciddi ilişki', bakalim: 'Zaman gösterir' };
export const PROMPTS: Record<string, string> = {
  pazar: 'Pazar günüm şöyle geçer', kose: 'Bu şehirde en sevdiğim köşe', sor: 'Bana şunu sor', guldur: 'Beni en çok güldüren şey', kesif: 'Son keşfettiğim yer', onsuz: 'Onsuz yapamam',
};
export const CATEGORIES: [string, string][] = [['kafe', 'Kafe'], ['restoran', 'Restoran'], ['bar', 'Bar'], ['park', 'Park'], ['spor', 'Spor'], ['kultur', 'Kültür sanat'], ['alisveris', 'Alışveriş'], ['diger', 'Diğer']];
export const catText = (c: string) => CATEGORIES.find((x) => x[0] === c)?.[1] ?? c;
export const monthText = (ym: string) => new Date(ym + '-15').toLocaleDateString('tr-TR', { month: 'long', year: 'numeric' });
// Rozetler yalnızca kişinin kendisine görünür; kaçırınca bozulan "seri" ya da başkasıyla yarış bilerek yok.
export const BADGES: { name: string; text: string; stat: import('./types').Stats extends Record<infer K, number> ? K : never; need: number }[] = [
  { name: 'İlk adım', text: 'İlk check-in', stat: 'checkins', need: 1 }, { name: 'Semtli', text: '10 check-in', stat: 'checkins', need: 10 },
  { name: 'Kaşif', text: '5 farklı mekân', stat: 'venues', need: 5 }, { name: 'Gezgin', text: '5 farklı mahalle', stat: 'hoods', need: 5 },
  { name: 'Müdavim', text: 'Aynı mekânda 5 kez', stat: 'regular', need: 5 }, { name: 'Meraklı', text: '4 farklı türde mekân', stat: 'categories', need: 4 },
  { name: 'Eleştirmen', text: '10 mekâna puan', stat: 'rated', need: 10 }, { name: 'Fotoğrafçı', text: '10 mekân fotoğrafı', stat: 'photos', need: 10 },
  { name: 'Erkenci', text: 'Sabah 9’dan önce 3 kez', stat: 'mornings', need: 3 }, { name: 'Gece kuşu', text: '22’den sonra 3 kez', stat: 'nights', need: 3 },
];
export const REPORT_KIND: Record<string, string> = { user: 'Profil', venue: 'Mekân', venue_photo: 'Mekân fotoğrafı', comment: 'Yorum', message: 'Mesaj', city_message: 'Şehir sohbeti' };
// Plaka sırasıyla iller: PROVINCES[plaka - 1].
export const PROVINCES = ('Adana,Adıyaman,Afyonkarahisar,Ağrı,Amasya,Ankara,Antalya,Artvin,Aydın,Balıkesir,Bilecik,Bingöl,Bitlis,Bolu,Burdur,Bursa,Çanakkale,Çankırı,Çorum,Denizli,Diyarbakır,Edirne,Elazığ,Erzincan,Erzurum,Eskişehir,Gaziantep,Giresun,Gümüşhane,Hakkâri,Hatay,Isparta,Mersin,İstanbul,İzmir,Kars,Kastamonu,Kayseri,Kırklareli,Kırşehir,Kocaeli,Konya,Kütahya,Malatya,Manisa,Kahramanmaraş,Mardin,Muğla,Muş,Nevşehir,Niğde,Ordu,Rize,Sakarya,Samsun,Siirt,Sinop,Sivas,Tekirdağ,Tokat,Trabzon,Tunceli,Şanlıurfa,Uşak,Van,Yozgat,Zonguldak,Aksaray,Bayburt,Karaman,Kırıkkale,Batman,Şırnak,Bartın,Ardahan,Iğdır,Yalova,Karabük,Kilis,Osmaniye,Düzce').split(',');
