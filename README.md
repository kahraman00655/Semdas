# Semtdaş

Bulunduğun şehirde çalışan, check-in tabanlı keşif uygulaması. Android uygulaması, sunucu kuralları ve Play Store hazırlığı bu depodadır.

"Semtdaş" geçici bir addır. `applicationId` (`com.semtdas.app`) Play Store'a ilk yüklemeden sonra **bir daha değiştirilemez**; adı değiştireceksen önce değiştir.

## Yayına giden yol

### 1. Sunucu (Supabase)
1. supabase.com'da yeni proje aç. Bölge olarak Avrupa'yı (örn. Frankfurt) seç.
2. **SQL Editor**'de `supabase/kurulum.sql` dosyasının tamamını yapıştır ve çalıştır. (Bütün `migrations/` dosyaları ile demo şehrini içerir.)
3. **Authentication > Emails**: "Confirm signup" ve "Reset password" şablonlarına kodu ekle: `Kodun: {{ .Token }}`. Uygulama bağlantı değil kod ister.
4. **Authentication > SMTP**: kendi e-posta gönderim hizmetini bağla. Supabase'in hazır göndericisi yalnızca deneme içindir, gerçek kullanıcılara göndermez.

### 2. GitHub ayarları
Depoda **Settings > Secrets and variables > Actions**:

| Tür | Ad | Değer |
|---|---|---|
| Variable | `SUPABASE_URL` | Proje adresi |
| Variable | `SUPABASE_KEY` | Publishable (anon) anahtar |
| Secret | `SUPABASE_SERVICE_ROLE_KEY` | Secret (service role) anahtar. Uygulamaya asla konmaz. |

### 3. Şehri aç
**Actions > Şehir verisini yükle > Run workflow**, il adını yaz. İl sınırı, mahalleler ve mekânlar OpenStreetMap'ten gelir. Her şehir için bir kez çalıştır.

### 4. Telefonda dene
`main` dalına her gönderimde **Actions > Android derlemesi** bir deneme APK'sı üretir. Sunucu ayarı yoksa APK deneme modunda açılır.

### 5. Yasal metinler
`docs/*.html` içindeki `{{GELISTIRICI}}`, `{{EPOSTA}}`, `{{TARIH}}`, `{{SUNUCU_BOLGESI}}` alanlarını doldur. Metinler taslaktır; yayından önce KVKK bilen bir avukata göster (özellikle verinin yurt dışındaki sunucuda tutulması ve cinsiyet/tercih bilgisi için alınan açık rıza). `docs/` klasörünü herkese açık bir adreste yayınla (GitHub Pages olur; ücretsiz planda depo herkese açık olmalı).

### 6. Yaş doğrulama
Türkiye'de sosyal ağlar için e-Devlet belirteciyle yaş doğrulama zorunluluğu geldi. Yayından önce `store/yas-dogrulama.md` dosyasındaki adımları izle.

### 7. Play Store paketi
Yükleme anahtarı üret, güvenli bir yerde yedekle:

    keytool -genkeypair -v -keystore yukleme.jks -alias semtdas -keyalg RSA -keysize 2048 -validity 10000
    base64 -w0 yukleme.jks

Secret olarak ekle: `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`. Sonraki derleme AAB dosyasını da üretir. Play Console adımları: `store/play-console.md`.

### 8. Moderatör ol
Uygulamada hesabını aç, sonra SQL Editor'de:

    insert into private.moderators select id from auth.users where email = 'senin@adresin.com';

Profil sekmesinde "Yönetim" başlığı açılır: Durum, Şikayetler, İtirazlar, Fotoğraf onayları. Fotoğraf onayı, en az bir moderatör olunca kullanıcılara açılır.

## Kurallar nerede

Hepsi `supabase/migrations/` içindeki SQL dosyalarında, sunucuda:

| Kural | Değer |
|---|---|
| Şehir kilidi | Son 15 dakikada şehir sınırı içinde doğrulanmış konum |
| Mekân check-in | Mekânın yarıçapı içinde (nokta 80 m, park ve AVM en fazla 600 m) |
| Konum doğruluğu | En kötü 150 m |
| Sahte konum | Android işareti + inandırıcı olmayan hız |
| Check-in süresi | 3 saat; şehirden çıkınca hemen biter |
| Mesafe gösterimi | Yaklaşık 1 km'lik kareye yuvarlanır, aralık olarak verilir |
| Şehir sohbeti | O an şehirde olanlar; mesaj 24 saat kalır; dakikada 6, günde 150 mesaj; bağlantı, telefon ve IBAN engelli |
| Etiketleme | Mesaj başına 3 kişi; yalnızca odada yazmış ya da eşleştiğin, şehirdeki kişiler |
| Profil görme | Aynı şehirdekiler ve eşleştiğin kişiler |
| Keşfet tercihleri | Cinsiyet ve yaş aralığı iki taraflı uygulanır; cinsiyet/tercih açık rıza olmadan kaydedilmez, kimseye gösterilmez |
| Geçmeyi ya da mesajı geri alma | 10 dakika içinde; geri alınan metin şikayet için 30 gün saklanır |
| Beğeniye not | En fazla 140 karakter; eşleşene kadar kimse görmez, sonra ilk mesaj olur |
| Buluşma önerisi | Şehirdeki bir mekân, 30 gün içinde bir saat; kişi başına yanıt bekleyen en fazla 3 öneri |
| Görünürlük | Açık, Gizli gezinme (yalnızca beğendiklerin görür), Mola |
| Günün planı | 80 karakter, 24 saat; bağlantı, telefon ve IBAN engelli |
| Soru oyunu | Soran kendi cevabını da yazar; cevaplar ikisi de yazınca açılır; aynı anda 1 açık soru |
| Fotoğraf onayı | Moderatör gözle bakar; poz 15 dakika geçerli, günde 5 deneme; yeni fotoğraf eklenince işaret düşer |
| Hareketli saatler | Son 90 gün; en az 5 farklı kişi uğradıysa gösterilir |
| Şikayet sonucu | Şikayet eden sonucu, içeriği kaldırılan nedeni görür; kimin şikayet ettiği söylenmez |
| Yeniden gönderim | Her özel mesajın numarası var; aynı gönderim iki kez denenirse tek mesaj yazılır |
| Mekân fotoğrafı | Check-in sürerken yalnızca oradakiler görür; check-in'ini gizleyeninki hiç görünmez |
| Herkese açık yazı | Ad, tanıtım, cevap, yorum ve mekân adında telefon, bağlantı ve IBAN engelli |
| Yükleme | Günde 200 dosya; profilde, onayda ya da açık şikayette geçen dosya aynı adla değiştirilemez |
| Yazma sınırı | Mesaj, soru ve buluşma önerisi birlikte dakikada 30 |
| Rozet ve geçmiş | Yalnızca kişinin kendisi görür |
| Günlük sınırlar | 100 beğeni, 20 check-in, 5 yeni mekân, 30 şikayet |

Saklama süreleri (30 gün, 24 saat, 12 ay) saat başı çalışan `private.sweep()` ile uygulanır. Kurulum bunu pg_cron ile kendisi zamanlar; Supabase'de **Integrations > Cron** altında `semtdas-temizlik` işini görmüyorsan pg_cron'u açıp kurulumdaki son bloğu yeniden çalıştır.

Root'lu telefonda sahte GPS işareti gizlenebilir; istemciden gelen konum hiçbir uygulamada yüzde yüz kanıt değildir. Sonraki adım Play Integrity API'dir.

## Geliştirme

    tests/pg.sh                 # yerel Postgres (sistemde PostgreSQL 15+ gerekir)
    bun test tests/             # sunucu kuralları
    bun tests/server.ts &       # yerel sunucu
    python3 tests/e2e.py        # iki kullanıcıyla uçtan uca deneme
    tests/hepsi.sh              # aşağıdakilerin hepsi; göndermeden önce
    python3 tests/yavas.py          # kopan ve yavaş ağ, çift dokunma, internetsiz açılış
    python3 tests/maymun.py 1500 7    # rastgele dokunuşlarla çökme ve sıkışma arar
    python3 tests/ekran.py koyu 1.3   # her ekran: taşma, kontrast, küçük düğme (tema, yazı ölçeği)
    cd web && bun install && bun run build   # arayüz -> app/src/main/assets/www

Arayüzü değiştirince derleyip `app/src/main/assets/www` klasörünü de gönder.

Mağaza görselleri: `python3 scripts/magaza-gorselleri.py` (yerel sunucu açıkken).

Yazı tipleri: Anton ve Fira Sans (SIL OFL). Mekân verisi: © OpenStreetMap katkıcıları (ODbL). Uygulamadaki lisans sayfası derlemede üretilir (`web/build.ts`, `PARTS`); yeni kütüphane ekleyince oraya da ekle.

Eski sürümleri durdurmak için: `update private.settings set value = '25' where key = 'min_app';` (25: Android derlemesinin numarası). Daha eski sürümler "Güncelleme gerekli" ekranını görür.
