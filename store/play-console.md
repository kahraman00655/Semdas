# Play Console formu

Kurallar 25 Aralık 2026'da Google'ın yardım sayfalarından kontrol edildi.

## Zorunlu ayarlar

| Yer | Ne yapılacak |
|---|---|
| Uygulama içeriği > Hedef kitle | Yalnızca **18 yaş ve üzeri** |
| Yaş kısıtlı içerik | **Restrict Minor Access** özelliğini aç. Beğeni ve eşleşme uygulamanın çekirdeğinde olduğu için Google bunu tanışma uygulaması sayar. |
| Çocuk güvenliği standartları | `cocuk-guvenligi.html` sayfasının herkese açık adresi, uygulama içi bildirim beyanı, bir sorumlu kişi |
| Gizlilik politikası | `gizlilik.html` adresi |
| Veri güvenliği > Veri silme | `hesap-silme.html` adresi |
| Hedef API | 36 (projede ayarlı) |
| Ülkeler | Başlangıçta yalnızca **Türkiye**. Şehirler zaten Türkiye'de; ayrıca kart kaydırmayla eşleşme üzerinde ABD'de patent ve "Swipe" markası davaları görüldü (Match - Bumble, 2018-2020). Başka ülkeye açmadan önce marka ve patent vekiline sor. Mağaza metinlerinde "swipe" sözü kullanılmaz. |
| Yaş doğrulama (5651 / 7578) | **Yayından önce çözülmeli:** `yas-dogrulama.md` |
| Kapalı test | 13 Kasım 2023'ten sonra açılmış kişisel hesaplarda en az 12 test kullanıcısı, kesintisiz 14 gün |

## Uygulama erişimi (inceleme hesabı)

Google'ın incelemecisi şehrin dışındadır; inceleme hesabı olmadan yalnızca kilit ekranını görür ve uygulama reddedilir.

1. Supabase > Authentication > Users > Add user: `inceleme@alanadin.com`, güçlü bir şifre, "Auto confirm" açık.
2. SQL Editor: `select private.make_reviewer('inceleme@alanadin.com');`
3. Play Console > Uygulama erişimi alanına e-posta ve şifreyi, talimat olarak şunu yaz:

> The app only works inside supported cities and checks GPS on the server. This review account is placed in a closed demo city from any location, so no special location is needed. Grant the location permission when asked. Discover: tap "Beğen" to like; every demo profile likes back, so a chat opens. Check-in: open "Köşe Kahve" and tap "Buraya check-in yap". City chat: Sohbetler > Demo Şehri sohbeti. Reporting and blocking: three-dot menu on any profile or chat; in the city chat use "Şikayet et" under a message, or tap the sender's photo to open the profile and use its three-dot menu. Account deletion: Profil > Hesabımı sil. Demo people are fictional and visible only to this account.

## Veri güvenliği yanıtları

Aktarımda şifreli: evet. Kullanıcı silme isteyebilir: evet. Üçüncü tarafla paylaşım: hayır (Supabase hizmet sağlayıcıdır).

| Veri | Toplanıyor | Amaç |
|---|---|---|
| Kesin ve yaklaşık konum | Evet, zorunlu | Uygulama işlevi, sahteciliği önleme |
| Ad, e-posta, kullanıcı kimliği, doğum tarihi | Evet, zorunlu | Uygulama işlevi, hesap yönetimi |
| Fotoğraflar | Evet, zorunlu | Uygulama işlevi |
| Cinsiyet ve kimleri görmek istediği (Google formunda "Cinsel yönelim" ve "Diğer bilgiler") | Evet, isteğe bağlı, açık rızayla | Uygulama işlevi |
| İş, ilgi alanları, ne aradığı, kısa cevaplar, günün planı | Evet, isteğe bağlı | Uygulama işlevi |
| Fotoğraf onayı çekimi (karar verilince silinir) | Evet, isteğe bağlı | Sahteciliği önleme, güvenlik |
| Uygulama içi mesajlar (özel ve şehir sohbeti, tepkiler, soru oyunu, beğeni notu, buluşma önerisi) | Evet | Uygulama işlevi, güvenlik |
| Yorum, puan, check-in, kaydedilen mekânlar | Evet, isteğe bağlı | Uygulama işlevi |
| Yardım ve öneri yazıları, itirazlar | Evet, isteğe bağlı | Geliştirici iletişimi, destek |
| Kilitlenme ve teşhis bilgisi (hata adı, koddaki yeri, telefon modeli; kişiyle eşleştirilmez) | Evet | Analiz (hata düzeltme) |

Arka plan konumu istenmez; ek konum beyanı gerekmez.

## Mağaza metni

**Ad (30):** Semtdaş: Check-in ve Tanışma

**Kısa açıklama (80):** Bulunduğun mahalleye check-in yap, aynı yerdeki insanlarla tanış.

**Uzun açıklama:**

Semtdaş yalnızca bulunduğun şehirde çalışır. Karşına çıkan herkes gerçekten senin şehrinde.

ORADAYSAN CHECK-IN YAP
Mahallene ya da oturduğun mekâna check-in yap. Konumun o anda doğrulanır, uzaktan check-in yapılamaz. Check-in 3 saat sonra kendiliğinden biter.

AYNI YERDEKİLERİ ÖNCE GÖR
Aynı mekânda ya da aynı mahallede check-in yapanlar keşfette en önde çıkar.

ŞEHİR SOHBETİ
O an şehirde olan herkesin yazabildiği tek oda. @ ile kişileri etiketle, profillerine bak. Mesajlar 24 saat sonra silinir.

KARŞILIKLI BEĞENİDE ÖZEL SOHBET
İkiniz de beğenirse özel sohbet açılır. Eşleşmediğin kimse sana özelden yazamaz. Beğenine not ekleyebilir, mesaja tepki verebilir, yazdığını geri alabilirsin.

BULUŞMAYI KONUŞMADA AYARLA
Sohbete soru oyunuyla başla: ikiniz de yazınca cevaplar açılır. Mekânı ve saati seç, buluşma öner. Kabul edilince buluşma bilgisini tek dokunuşla bir yakınınla paylaş.

BUGÜN NE YAPIYORSUN?
Planını yaz, 24 saat görünsün: "Akşam sahilde yürüyüş, eşlik eden?"

MEKÂNLARI PUANLA
Check-in yaparken 1-5 yıldız ver, en fazla 3 fotoğraf ve kısa bir yorum ekle.

KONUMUN SENDE KALIR
Tam konumun kimseye gösterilmez; yalnızca "aynı mahallede" ya da "2-5 km uzakta" gibi yaklaşık bilgi görünür. Uygulama kapalıyken konumun alınmaz. Check-in'lerini tek dokunuşla gizleyebilir, gizli gezebilir ya da mola verebilirsin.

Fotoğraflarının sana ait olduğunu onaylatıp adının yanında onay işareti gösterebilirsin.

Her profil, mesaj, yorum ve fotoğraf şikayet edilebilir. 18 yaş ve üzeri içindir.

## Görseller

`simge-512.png`, `one-cikan-1024x500.png`, `ekran-1` ... `ekran-8` (1080x1920). Kişiler çizimdir, gerçek insan değildir.
