# Geliştirmeler

## 25-26 Aralık 2026

Her madde: ne değişti, neden. Kaynağı olanların bağlantısı sonda.

### Sohbet
1. **Sıra sende.** Yanıtını bekleyen sohbetler listenin başında ayrı grupta. Hinge benzer bir özellikle yanıtsız kalan sohbetlerin azaldığını açıkladı. [1] [2]
2. **Konuşma konuları.** Boş sohbette karşı tarafın profilinden üç konu görünür. Hazır cümle verilmez: araştırma, kişinin kendi sözünün daha iyi karşılandığını söylüyor. [3]
3. **Beğeniye not.** En fazla 140 karakter; eşleşene kadar kimse görmez, eşleşince ilk mesaj olur. [3]
4. **Tepki.** Altı emoji.
5. **Mesajı geri alma.** 10 dakika. Metin, "yaz, incit, sil" kaçışını önlemek için 30 gün yalnızca şikayet incelemesinde kullanılır.
6. **Eski mesajlar ve gün başlıkları.** Son 50 mesaj açılır, eskiler istenince gelir.
7. **Şehir sohbetinde "yeni mesaj" düğmesi.** Yukarıda okurken ekran zıplamaz.

### Güvenlik
8. **"Emin misin?"** Kırıcı olabilecek sözde bir kez sorar; karar yine kişide. Tinder benzer uyarının kötü dili azalttığını açıkladı. [4]
9. **"Bu mesaj seni rahatsız etti mi?" ve para uyarısı.** Alıcıya şikayet yolunu gösterir; para, IBAN ve kripto geçen mesajda uyarır. [4] [5]
10. **Buluşma önerisi.** Mekân ve saat seçilir; kabul, ret ve iptal iki tarafta da görünür.
11. **Yakınımla paylaş ve Güvenli buluşma sayfası.** 112, ALO 183, KADES. [6]

### Profil ve keşfet
12. **Görünürlük.** Açık, Gizli gezinme, Mola. [7]
13. **Günün planı.** 24 saatlik kısa yazı, kartta ve profilde.
14. **Fotoğraf sırası.** Sürüklemeden, düğmeyle; ilk fotoğraf "Ana fotoğraf". Profil 3 fotoğrafa yönlendirir. [8] [9]

### Mekân ve kayıt
15. **Mekân süzgeci.** Yakın, şu an hareketli, en iyi puanlı; türe göre.
16. **Gitmek istediklerim.**
17. **Check-in geçmişim.** Tek tek silinebilir.
18. **Rozetler.** Yalnızca kişi kendisi görür. Kaçırınca bozulan "seri" bilerek yok.
19. **Verilerimi indir.** KVKK kopyası, tek dosya.

### Tema
20. **Koyu tema.** Telefonla aynı, açık ya da koyu.
21. **Beş tabela rengi.**
22. **Titreşim, eşleşme kutlaması, açılış ekranı.** Titreşim izin istemez; telefonda "hareketi azalt" açıksa kutlama oynamaz.

### Hız, erişilebilirlik, bakım
23. **Listelerde küçük fotoğraf**, sıradaki kartların fotoğrafı önden yüklenir.
24. **Büyük yazı.** Telefonun yazı boyutu %150'ye kadar uygulanır; kart fotoğrafı kaybolmaz.
25. **Ekran taraması.** `tests/ekran.py` her ekranda taşma, düşük kontrast, adsız ve küçük düğme arar; iki temada ve büyük yazıda çalışır.
26. **Gizlilik süreleri kendiliğinden uygulanır.** Saat başı temizlik; 30 gün açılmayan hesabın son konumu da silinir.

### İkinci tur
27. **Soru oyunu.** Soran kendi cevabını da yazar, cevaplar ikisi de yazınca açılır; aynı cevabı verince kutlar. 20 hazır soru ya da kendi sorun. Bumble aynı yöntemle iyi sohbet oranının arttığını söylüyor. [11] [12]
28. **Fotoğraf onayı.** İstenen pozla özçekim, moderatör gözle karşılaştırır, yüz tanıma yok. Onaydan sonra yeni fotoğraf eklenirse işaret düşer. Tinder onaylı genç kullanıcılarda daha çok eşleşme bildirdi. [13]
29. **Haber çubuğu.** Uygulama açıkken başka ekrandaysan yeni mesaj, eşleşme, kabul edilen buluşma ve açılan cevaplar üstte görünür.
30. **Yol tarifi ve takvime ekle.** Mekân sayfasında ve kesinleşen buluşmada.
31. **Yarım mesaj kaybolmaz.** Sohbetten çıkıp dönünce yazdığın durur.
32. **Simge kısayolları.** Uygulama simgesine basılı tutunca Check-in ve Sohbetler.
33. **Keşfet sıralaması.** Eşit yakınlıkta seni beğenmiş olan önce gelir; kim olduğu söylenmez.

### Üçüncü tur
34. **Veri tasarrufu.** Düzenli yoklamada liste değişmediyse yalnızca özet iner: 80 eşleşmede 39 KB yerine 1 KB'den az.
35. **Mesaj anında görünür.** Gitmezse "Yeniden dene" çıkar; yanıt yolda kaybolsa bile iki kez yazılmaz.
36. **Geç açılan sohbet düzeltildi.** Yavaş ağda "Mesaj yaz"dan sonra başka yere geçince sohbet kendiliğinden üste atlıyordu. Rastgele dokunma testi buldu.
37. **Mahalle sayfası.** Üstteki tabelaya dokun: şu an ve bu hafta kaç kişi, en çok uğranan yerler.
38. **Hareketli saatler.** Mekân sayfasında; en az 5 farklı kişi uğradıysa.
39. **Tür simgeleri.** Mekân listesinde küçük tabela biçiminde.
40. **Arkadaşını çağır.** Profilde, mahalle sayfasında ve keşfet boşken.
41. **Şikayetlerim.** Şikayetin sonucu görünür.
42. **Kaldırılan içerik bildirimi.** İçeriği kaldırılan kişi nedenini öğrenir.

20 bin kişi ve 5 bin mekânla ölçüldü: en yavaş sorgu 84 ms. Altı kat yavaşlatılmış işlemcide açılış 1,3 saniye.

### Dördüncü tur: zor telefon koşulları
43. **Bağlantı kopunca.** Üstte kısa bir şerit çıkar. Açık sayfa ve yazdıkların kapanmaz; bağlantı gelince ekran kendiliğinden dolar, bekleyen mesajlar sırayla ve birer kez gider.
44. **Geçici sunucu hatasında oturum düşmüyor.** Önceden sunucu bakımdayken oturum yenilenirse kişi hesabından atılıyordu.
45. **Yarıda kalan fotoğraf.** Yavaş ağda yükleme artık 20 değil 90 saniye bekler. Yüklenemeyenler yeniden seçmeden denenir; yükleme bitmeden kaydedilmez, yüklenirken silinen fotoğraf geri gelmez.
46. **Profil taslağı.** Kamera açıkken telefon uygulamayı kapatırsa yazdıkların durur.
47. **Eski telefonlar.** Sistem tarayıcısı (WebView) çok eskiyse boş ekran yerine ne yapılacağı yazar ve güncelleme düğmesi çıkar.
48. **Verilerimi indir güvenli.** Kayıt yeri seçilirken uygulama yeniden başlarsa boş dosya kalmaz.
49. **Yeniden deneme her yerde güvenli.** Yanıtı kaybolan check-in, şehir mesajı, buluşma önerisi ve soru iki kez yazılmaz.
50. **Küçük ekran.** 320 piksellik telefonda ve bölünmüş ekranda "Beğen" ve "Geç" düğmeleri menünün arkasında kalıyordu; artık görünüyor ya da kaydırarak ulaşılıyor. Ekran taraması bu tür ulaşılamayan düğmeleri de arıyor.
51. **Küçük düzeltmeler.** Yarım ekranda "Burada Semtdaş yok" sayfası kayar; internetsiz açılan sohbette "Önceki mesajlar" düğmesi kaybolmaz.

`tests/yavas.py` bu koşulların hepsini gerçek sunucu kurallarıyla dener. 320, 360 ve 412 piksel genişlik ile yarım ekran yüksekliği tarandı.

### Beşinci tur: güvenlik ve erişilebilirlik
Sunucudaki bütün işlevler saldırgan gözüyle okundu, her şüphe için saldırı testi yazıldı. İlk çalıştırmada sekizi de başarılı oldu; şimdi hepsi engelleniyor.
52. **Mekân fotoğrafı yerini ele vermiyor.** Check-in sürerken eklenen fotoğraf, dışarıdakine o kişinin o an orada olduğunu gösteriyordu. Check-in'ini gizleyenin fotoğrafı da görünüyordu.
53. **Onay işareti atlatılamıyor.** Onay aldıktan sonra dosyayı silip aynı adla başka fotoğraf yüklenebiliyordu. Onay pozları da 6 yaygın hareketten 16 alışılmadık birleşime çıktı.
54. **Mola gerçekten mola.** Molada ya da gizli gezinen kişinin uzaklığı, kimliğini bilen biri tarafından sorulabiliyordu.
55. **Sınırlar aynı anda gelen isteklerle aşılamıyor.** Beğeni, soru ve buluşma sınırları yarışa dayanıklı; mesaj, soru ve öneri birlikte dakikada 30.
56. **Herkese açık yazıda telefon, bağlantı, IBAN yok.** Ad, tanıtım, cevap, yorum ve mekân adında. "Moderatör" gibi yetkili sanılacak ya da görünmez karakterli adlar alınmıyor.
57. **Depo korunuyor.** Günlük yükleme sınırı var, kapatılan hesap yükleyemiyor.
58. **Moderasyon.** Profil kaldırılınca tanıtım yazısı da kalkıyor. Haritadan gelen mekân üç şikayetle gizlenemiyor, moderatör bakıyor.
59. **Verilerimi indir eksiksiz.** Geri alınan mesajlar, beğeni notları, favoriler, tepkiler ve bildirimler eklendi. Gizlilik metni gerçek davranışla satır satır karşılaştırılıp düzeltildi.
60. **Ekran okuyucu ve klavye.** Açılan sayfanın arkası artık okunmuyor, odak doğru yere gidip geri dönüyor, bekleyen düğmenin adı kaybolmuyor, sohbette mesajı kimin yazdığı okunuyor. Ekran taraması bunları da denetliyor.

### Son tur: bütün ekranlara gözle bakış
61. **Kaybolan dokunuş düzeltildi.** Profil ekranındaki satırlar her yenilemede baştan kuruluyordu; parmak basılıyken yenilenirse dokunuş boşa gidiyordu. Ekran taraması artık bunu her ekranda deniyor.
62. **Bildirim balonu çekiliyor.** Başka bir yere dokununca kapanır, yeni açılan sayfanın düğmesini örtmez.
63. **Küçük düzeltmeler.** Profil doluluk çubuğu soldan dolar; cumartesi günü buluşma önerisi "Haftaya cumartesi" der; deneme APK'sında yasal metnin boş alanları okunur görünür.

### Bilerek eklenmeyenler
- **"Görüldü" işareti:** araştırmalarda kaygıyı artırıyor. [10]
- **Herkese açık sıralama ve seri:** rekabet ve yorgunluk yaratıyor.
- **Hazır sohbet cümleleri ve otomatik mesaj.**

### Kaynaklar
[1] https://techcrunch.com/2017/12/20/dating-app-hinge-rolls-out-a-new-feature-to-reduce-ghosting
[2] https://hinge.co/press/your-turn-limits
[3] https://hinge.co/newsroom/convo-starters
[4] https://mtch.com/?p=514
[5] ABD Federal Ticaret Komisyonu, tanışma dolandırıcılığı uyarıları (ftc.gov)
[6] Bumble "Share Date" haberi, TechCrunch, 17 Mart 2025
[7] https://bumble.com/safety
[8] Psychology Today, fotoğraf sayısı ve eşleşme
[9] https://www.w3.org/WAI/WCAG22/Understanding/dragging-movements
[10] Hoyle ve ark., CHI 2017, "Was my message read?"
[11] https://bumble.com/the-buzz/bumble-question-game
[12] https://www.thedrum.com/news/2023/01/23/bumble-partners-with-netflix-help-users-connect-over-their-favorite-tv-shows
[13] https://mtch.com/?p=1304
