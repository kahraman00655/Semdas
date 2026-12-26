// Sunucudan gelen hata kodlarının kullanıcıya söylenen karşılığı: ne oldu, ne yapmalı.
const TEXT: Record<string, string> = {
  offline: 'Bağlantı kurulamadı. İnternetini kontrol edip yeniden dene.',
  unknown: 'Bir sorun oluştu. Biraz sonra yeniden dene.',
  // konum
  outside_city: 'Şu an desteklenen bir şehirde değilsin.',
  location_stale: 'Konumun güncel değil. Konumu yeniden al.',
  not_at_venue: 'Bu mekânda görünmüyorsun. Check-in için içeride olman gerekiyor.',
  no_neighborhood: 'Bulunduğun yerin mahalle sınırı kayıtlı değil. Bir mekâna check-in yapabilirsin.',
  mock_location: 'Sahte konum uygulaması açık. Kapatıp yeniden dene.',
  low_accuracy: 'Konum yeterince kesin değil. "Kesin konum" iznini aç ya da pencereye yaklaş.',
  impossible_speed: 'Konumun çok hızlı değişti. Birkaç dakika sonra yeniden dene.',
  bad_location: 'Konum okunamadı. Yeniden dene.',
  denied: 'Konum izni verilmedi.', denied_forever: 'Konum izni kapalı. Ayarlardan açman gerekiyor.',
  off: 'Telefonun konumu kapalı. Açıp yeniden dene.', timeout: 'Konum alınamadı. Açık bir yerde yeniden dene.',
  // profil
  bad_name: 'Ad 2-30 karakter olmalı.', bad_bio: 'Hakkında yazısı 10-300 karakter olmalı.',
  photo_required: 'En az 1 fotoğraf ekle.', bad_photo: 'Bu fotoğraf kullanılamıyor. Başka bir tane seç.',
  bad_ages: 'Yaş aralığını kontrol et.', consent_required: 'Bu bilgileri kaydetmek için onay kutusunu işaretle.',
  bad_job: 'İş ya da okul 2-40 karakter olmalı.', bad_answer: 'Cevaplar 3-120 karakter olmalı.', bad_details: 'Seçimlerinden biri geçersiz. Sayfayı kapatıp yeniden dene.',
  bad_birth_date: 'Doğum tarihini kontrol et.', underage: 'Semtdaş 18 yaş ve üzeri içindir.',
  terms_required: 'Devam etmek için koşulları kabul etmelisin.', banned: 'Bu hesap topluluk kuralları nedeniyle kapatıldı.',
  // diğer
  rate_limit: 'Kısa sürede çok fazla işlem yaptın. Biraz bekleyip yeniden dene.',
  like_limit: 'Bugünkü 100 beğeni hakkın doldu. Yarın devam edebilirsin.',
  not_found: 'Bu içerik artık yok.', no_match: 'Bu sohbet kapanmış.', bad_message: 'Mesaj 1-1000 karakter olmalı.',
  bad_city_message: 'Mesaj 1-300 karakter olmalı.', no_contact: 'Şehir sohbetinde bağlantı, telefon ya da IBAN paylaşılamaz.',
  too_many_mentions: 'Bir mesajda en fazla 3 kişiyi etiketleyebilirsin.',
  bad_question: 'Soru 5-140 karakter olmalı.', bad_reply: 'Cevap 1-200 karakter olmalı.', question_open: 'Önceki soruna henüz cevap gelmedi. Önce onu beklemelisin.',
  no_contact_public: 'Herkese açık yazıya bağlantı, telefon ya da IBAN ekleyemezsin.', reserved_name: 'Bu ad kullanılamaz, uygulama yetkilisi sanılabilir.',
  bad_note: 'Not en fazla 140 karakter olabilir.', too_late: 'Bunun için süre geçti.', bad_time: 'Buluşma şu andan sonra ve 30 gün içinde olmalı.',
  too_many_meetups: 'Yanıt bekleyen 3 önerin var. Önce onları beklemelisin.', bad_status: 'Plan 2-80 karakter olmalı.', no_contact_status: 'Planına bağlantı, telefon ya da IBAN yazamazsın.',
  duplicate: 'Bu mesajı az önce yazdın.',
  bad_appeal: 'İtirazın 10-1000 karakter olmalı.', appeal_sent: 'Bu karara daha önce itiraz ettin.', bad_feedback: 'Yazın 5-1000 karakter olmalı.',
  bad_comment: 'Yorum en fazla 280 karakter olabilir.', too_many_photos: 'En fazla 3 fotoğraf ekleyebilirsin.',
  bad_category: 'Bir tür seç.', image: 'Bu dosya açılamadı. JPEG ya da PNG bir fotoğraf seç.',
  // oturum
  invalid_credentials: 'E-posta ya da şifre yanlış.', user_already_exists: 'Bu e-postayla zaten bir hesap var. Giriş yap.',
  email_exists: 'Bu e-postayla zaten bir hesap var. Giriş yap.', email_not_confirmed: 'E-postanı henüz doğrulamadın.',
  reauthentication_needed: 'Güvenlik için önce çıkış yapıp yeniden gir, sonra şifreni değiştir.', weak_password: 'Şifre çok zayıf. En az 8 karakter, harf ve rakam kullan.', same_password: 'Yeni şifre eskisinden farklı olmalı.',
  otp_expired: 'Kod yanlış ya da süresi dolmuş. Yeni kod iste.', over_email_send_rate_limit: 'Çok sık kod istedin. Bir dakika bekle.',
  over_request_rate_limit: 'Çok fazla deneme yaptın. Biraz bekle.', email_address_invalid: 'E-posta adresini kontrol et.',
  validation_failed: 'E-posta adresini kontrol et.',
};
export class AppError extends Error {
  constructor(public code: string, public status = 0) { super(TEXT[code] ?? TEXT.unknown); }
}
export const codeOf = (e: unknown) => (e instanceof AppError ? e.code : 'unknown');
export const textOf = (e: unknown) => (e instanceof AppError ? e.message : TEXT.unknown);
export const textFor = (code: string) => TEXT[code] ?? TEXT.unknown;
