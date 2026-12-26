// Şehir sohbetinin günlük sorusu. Boş odayı açmak ve söze başlamayı kolaylaştırmak için; herkes aynı gün aynı soruyu görür.
// Kural: adres, telefon ya da kişisel durum sordurmaz; herkesin cevabı vardır.
const QUESTIONS = [
  'Bu şehirde çayı en iyi yapan yer neresi?', 'Şehre gelen bir misafiri ilk nereye götürürsün?', 'Yağmur yağınca en güzel hangi köşe oluyor?', 'Mahallenin en iyi fırını hangisi?',
  'Kimsenin bilmediği ama bilmesi gereken bir yer söyle.', 'Bu şehrin en güzel gün batımı nereden izlenir?', 'Gece acıkınca ne yenir, nerede yenir?', 'Şehirde en sevdiğin yürüyüş yolu hangisi?',
  'Bir dükkân açsan ne satardın?', 'Bu şehrin maskotu ne olmalı?', 'Hafta sonu sabahı mı, akşamı mı daha güzel?', 'Şehirde değiştirebileceğin tek şey ne olurdu?',
  'En son hangi filmi izledin, önerir misin?', 'Kahvaltıda olmazsa olmazın ne?', 'Bu hafta seni ne güldürdü?', 'Şehre bir renk seçsen hangisi olurdu?',
  'En sevdiğin sokak lezzeti hangisi?', 'Şehrin en iyi kitapçısı ya da sahafı neresi?', 'Sence bu şehrin sesi ne?', 'Tek kişilik bir öğle yemeği için neresi iyi?',
  'Bisikletle gezmek için en iyi yol hangisi?', 'Bu akşam ne pişiriyorsun?', 'Mahallenin en ünlü kedisi ya da köpeği kim?', 'Kalabalıktan kaçınca nereye gidiyorsun?',
  'Telefonunda en çok dinlediğin şarkı türü ne?', 'Şehrin en iyi manzaralı bankı nerede?', 'Hangi mevsim bu şehre daha çok yakışıyor?', 'Yeni taşınan birine tek bir öğüt ver.',
  'Tatlı mı, tuzlu mu? Ve nereden?', 'Çocukken şehirde en sevdiğin yer neresiydi?', 'Bu hafta sonu için bir plan öner.', 'Şehirde canlı müzik dinlemek için neresi iyi?',
  'Bir öğleden sonran boş: müze mi, park mı, kafe mi?', 'Hangi işi bedava bile yapardın?', 'Şehrin en iyi çorbası nerede?', 'Kapanınca en çok üzüldüğün yer hangisi?',
  'Bu ay öğrendiğin yeni bir şey ne?', 'Oyun gecesi olsa hangi oyunu getirirdin?', 'Sabah insanı mısın, gece insanı mı?', 'Şehri üç kelimeyle anlat.',
];
/** Gün, telefonun saat diliminden bağımsız olarak Türkiye saatiyle değişir. */
export const today = () => Math.floor((Date.now() + 3 * 36e5) / 864e5);
export const question = (day = today()) => QUESTIONS[(day * 7) % QUESTIONS.length]!;   // 7 ile 40 aralarında asal: sıra karışır, 40 gün boyunca yinelenmez.
