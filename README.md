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

### 6. Play Store paketi
Yükleme anahtarı üret, güvenli bir yerde yedekle:

    keytool -genkeypair -v -keystore yukleme.jks -alias semtdas -keyalg RSA -keysize 2048 -validity 10000
    base64 -w0 yukleme.jks

Secret olarak ekle: `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`. Sonraki derleme AAB dosyasını da üretir. Play Console adımları: `store/play-console.md`.

### 7. Moderatör ol
Uygulamada hesabını aç, sonra SQL Editor'de:

    insert into private.moderators select id from auth.users where email = 'senin@adresin.com';

Profil sekmesinde "Şikayetleri incele" görünür.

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
| Geçmeyi geri alma | 10 dakika içinde |
| Günlük sınırlar | 100 beğeni, 20 check-in, 5 yeni mekân, 30 şikayet |

Root'lu telefonda sahte GPS işareti gizlenebilir; istemciden gelen konum hiçbir uygulamada yüzde yüz kanıt değildir. Sonraki adım Play Integrity API'dir.

## Geliştirme

    tests/pg.sh                 # yerel Postgres (sistemde PostgreSQL 15+ gerekir)
    bun test tests/             # sunucu kuralları
    bun tests/server.ts &       # yerel sunucu
    python3 tests/e2e.py        # iki kullanıcıyla uçtan uca deneme
    cd web && bun install && bun run build   # arayüz -> app/src/main/assets/www

Arayüzü değiştirince derleyip `app/src/main/assets/www` klasörünü de gönder.

Yazı tipleri: Anton ve Fira Sans (SIL OFL). Mekân verisi: © OpenStreetMap katkıcıları (ODbL).
