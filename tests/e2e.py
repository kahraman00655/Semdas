"""İki gerçek kullanıcıyla uçtan uca deneme (Chrome + gerçek Postgres).  Önce: tests/pg.sh ve bun tests/server.ts"""
import re, sys, urllib.request, urllib.parse
from PIL import Image
from playwright.sync_api import sync_playwright, expect
URL='http://127.0.0.1:8787'; OUT='/tmp/e2e'; import os; os.makedirs(OUT, exist_ok=True)
CAFE={'latitude':39.0501,'longitude':30.0500,'accuracy':15}; STREET={'latitude':39.0545,'longitude':30.0500,'accuracy':15}; AWAY={'latitude':36.0,'longitude':28.0,'accuracy':15}
def sql(q): urllib.request.urlopen(urllib.request.Request(URL+'/test/sql', q.encode()))
def rest(): sql("update private.presence set updated_at = now() - interval '1 day'")
im=Image.new('RGB',(2400,3200),(200,80,60)); ex=im.getexif(); gps=ex.get_ifd(0x8825); gps[1]='N'; gps[2]=(39.0,3.0,0.0); ex[0x0110]='GizliKamera'; im.save('/tmp/p.jpg', exif=ex)
errors=[]; step=lambda s: print('✓', s)
def signup(ctx, name, birth='1995-05-05'):
    pg=ctx.new_page(); pg.on('pageerror', lambda e: errors.append(str(e))); pg.on('console', lambda m: m.type=='error' and 'status of 4' not in m.text and 'ERR_FAILED' not in m.text and errors.append(m.text))
    mail=f'{name.lower()}@test.local'; pg.goto(URL); pg.get_by_role('button',name='Hesap aç').click()
    pg.get_by_label('E-posta').fill(mail); pg.get_by_label('Şifre').fill('gizli1234'); pg.get_by_role('button',name='Hesap aç').click()
    pg.get_by_label('Kod').fill('000000'); pg.get_by_role('button',name='Doğrula').click(); expect(pg.get_by_role('alert')).to_contain_text('Kod yanlış')
    pg.get_by_label('Kod').fill('123456'); pg.get_by_role('button',name='Doğrula').click()
    pg.get_by_label('Fotoğraf ekle').set_input_files('/tmp/p.jpg'); expect(pg.locator('.foto img')).to_have_count(1)
    pg.get_by_label('Ad', exact=True).fill(name); pg.get_by_label('Doğum tarihi').fill(birth); pg.get_by_label('Hakkında').fill('Kahve ve uzun yürüyüş severim.')
    pg.get_by_role('checkbox').check(); pg.screenshot(path=f'{OUT}/profil-{name}.png'); pg.get_by_role('button',name='Profili oluştur').click()
    return pg
with sync_playwright() as p:
    b=p.chromium.launch(executable_path='/usr/bin/google-chrome')
    mk=lambda g: b.new_context(viewport={'width':392,'height':820}, device_scale_factor=2, has_touch=True, locale='tr-TR', geolocation=g, permissions=['geolocation'])
    A,B=mk(CAFE),mk(CAFE)
    young=mk(CAFE); y=signup(young,'Genc','2015-01-01'); expect(y.get_by_role('alert')).to_contain_text('18 yaş'); young.close(); step('18 yaş altı kayıt olamadı')
    a=signup(A,'Ayla'); expect(a.get_by_role('button',name='Konumu aç')).to_be_visible(); a.screenshot(path=f'{OUT}/izin.png'); a.get_by_role('button',name='Konumu aç').click()
    expect(a.locator('.tabela h1')).to_have_text('BATI MAHALLESİ'); step('konum doğrulandı, tabelada mahalle adı var')
    path=a.evaluate("fetch('/rest/v1/rpc/me',{method:'POST',body:'{}',headers:{authorization:'Bearer '+JSON.parse(localStorage['semtdas.session']).access_token}}).then(r=>r.json()).then(j=>j.profile.photos[0])")
    raw=urllib.request.urlopen(f'{URL}/storage/v1/object/public/photos/{path}').read(); open('/tmp/up.jpg','wb').write(raw); u=Image.open('/tmp/up.jpg')
    k=urllib.request.urlopen(f"{URL}/storage/v1/object/public/photos/{path.replace('.jpg','_k.jpg')}").read(); assert len(k)<len(raw) and b'GizliKamera' not in k
    assert max(u.size)==1280 and not dict(u.getexif()) and b'GizliKamera' not in raw; step(f'fotoğraf küçültüldü {u.size}, içindeki GPS/kamera bilgisi silindi')
    b2=signup(B,'Bora'); b2.get_by_role('button',name='Konumu aç').click(); expect(b2.locator('.kart .plaka').first).to_contain_text('Ayla'); step('Bora, Ayla’yı keşfette gördü')
    # check-in: uzaktan engel
    a.get_by_role('button',name='Check-in',exact=True).click(); expect(a.get_by_text('İnci Kahvesi')).to_be_visible(); a.screenshot(path=f'{OUT}/mekanlar.png')
    rest(); A.set_geolocation(STREET); a.get_by_role('button',name=re.compile('^İnci Kahvesi')).click(); a.get_by_role('button',name=re.compile('check-in yap|Konumumu yenile')).first.wait_for()
    if a.get_by_role('button',name='Buraya check-in yap').is_visible():
        a.get_by_role('button',name='Buraya check-in yap').click(); a.get_by_role('button',name='Check-in yap',exact=True).click(); expect(a.get_by_role('alert')).to_contain_text('Bu mekânda görünmüyorsun'); a.get_by_role('button',name='Kapat').click()
    expect(a.get_by_role('button',name='Konumumu yenile')).to_be_visible(); a.screenshot(path=f'{OUT}/uzakta.png'); step('mekândan 480 m ötede check-in engellendi')
    rest(); A.set_geolocation(CAFE); a.get_by_role('button',name='Konumumu yenile').click(); a.get_by_role('button',name='Buraya check-in yap').click()
    a.get_by_role('radio',name='5 yıldız').click(); a.get_by_label('Yorum (isteğe bağlı)').fill('Sabahları sakin.'); a.get_by_label('Fotoğraf ekle').set_input_files('/tmp/p.jpg'); expect(a.locator('.cekmece .foto img')).to_have_count(1)
    a.screenshot(path=f'{OUT}/form.png'); a.get_by_role('button',name='Check-in yap',exact=True).click(); expect(a.get_by_text('şimdi burada')).to_be_visible(); expect(a.locator('.serit img')).to_have_count(1); a.wait_for_timeout(300); a.screenshot(path=f'{OUT}/mekan.png')
    a.get_by_role('button',name='Geri').click(); expect(a.locator('.tabela.aktif h1')).to_have_text('İNCİ KAHVESİ'); step('mekânda check-in, puan, yorum ve fotoğraf geçti; tabela sarıya döndü')
    # Bora uzakta değil ama check-in yapmadı: kim olduğunu göremez
    b2.get_by_role('button',name='Check-in',exact=True).click(); b2.get_by_role('button',name=re.compile('^İnci Kahvesi')).click(); expect(b2.get_by_text('Şu an 1 kişi burada')).to_be_visible(); expect(b2.get_by_text('şimdi burada')).to_have_count(0); step('check-in yapmayan, mekânda kimin olduğunu göremedi')
    b2.get_by_role('button',name='Buraya check-in yap').click(); b2.get_by_role('button',name='Check-in yap',exact=True).click(); expect(b2.get_by_text('Ayla')).to_be_visible(); b2.get_by_role('button',name='Geri').click()
    # keşfet, sürükleyerek beğeni
    b2.get_by_role('button',name='Keşfet').click(); expect(b2.locator('.yakin.cok')).to_have_text('Aynı mekânda'); b2.wait_for_timeout(300); b2.screenshot(path=f'{OUT}/kesfet.png')
    box=b2.locator('.kart').last.bounding_box(); b2.mouse.move(box['x']+180,box['y']+300); b2.mouse.down(); b2.mouse.move(box['x']+240,box['y']+300,steps=4); b2.mouse.move(box['x']+330,box['y']+302,steps=6); b2.screenshot(path=f'{OUT}/surukle.png'); b2.mouse.up()
    expect(b2.get_by_text('Şimdilik bu kadar')).to_be_visible(); b2.get_by_role('button',name='Sohbetler').click(); expect(b2.get_by_text('Henüz eşleşmen yok')).to_be_visible(); step('tek taraflı beğeni sohbet açmadı')
    a.get_by_role('button',name='Keşfet').click(); a.get_by_role('button',name='Ayla için not').wait_for(state='detached'); a.get_by_role('button',name='Bora için not ekleyip beğen').click(); a.get_by_label('Notun').fill('Sabah kahvesi mi, akşam mı?'); a.get_by_role('button',name='Notla beğen').click(); expect(a.get_by_role('dialog',name='Eşleştiniz')).to_be_visible(); a.wait_for_timeout(300); a.screenshot(path=f'{OUT}/eslesme.png')
    a.get_by_role('button',name='Mesaj yaz').click(); a.get_by_role('textbox',name='Mesaj').fill('Selam! Cam kenarındayım.\n<b>kalın mı?</b>'); a.get_by_role('button',name='Gönder').click(); expect(a.locator('.balon.ben')).to_have_count(2); expect(a.locator('.balon-yazi').first).to_have_text('Sabah kahvesi mi, akşam mı?'); step('karşılıklı beğenide sohbet açıldı, not ilk mesaj oldu')
    expect(b2.locator('nav .rozet')).to_have_text('2',timeout=20000); expect(b2.get_by_role('heading',name='Sıra sende')).to_be_visible(); b2.locator('.sohbet-satir button').nth(1).click(); expect(b2.locator('.balon-yazi').nth(1)).to_have_text('Selam! Cam kenarındayım.\n<b>kalın mı?</b>'); expect(b2.get_by_text('Nereden başlasan?')).to_be_visible()
    b2.get_by_role('textbox',name='Mesaj').fill('Geliyorum.'); b2.get_by_role('button',name='Gönder').click(); expect(a.locator('.balon-yazi').nth(2)).to_have_text('Geliyorum.',timeout=8000); a.screenshot(path=f'{OUT}/sohbet.png'); step('mesajlar iki yönde ulaştı, HTML metin olarak kaldı')
    a.locator('.balon-yazi').nth(2).click(); a.get_by_role('button',name='👍 tepkisi').click(); expect(b2.locator('.balon.ben .tepki')).to_have_text('👍',timeout=8000); step('tepki karşı tarafa ulaştı')
    a.get_by_role('textbox',name='Mesaj').fill('salak'); a.get_by_role('button',name='Gönder').click(); expect(a.get_by_role('dialog',name='Emin misin?')).to_be_visible(); expect(a.locator('.balon')).to_have_count(3); a.get_by_role('button',name='Yine de gönder').click(); expect(b2.get_by_text('Bu mesaj seni rahatsız etti mi?')).to_be_visible(timeout=8000)
    a.locator('.balon-yazi').nth(3).click(); a.get_by_role('button',name='Geri al').click(); expect(b2.locator('.balon.gitti')).to_have_text(re.compile('Mesaj geri alındı'),timeout=8000); expect(b2.get_by_text('salak',exact=True)).to_have_count(0); step('kırıcı sözde uyarı çıktı, geri alınan mesaj iki tarafta da silindi')
    a.get_by_role('button',name='Soru sor ya da buluşma öner').click(); a.get_by_role('button',name=re.compile('^Soru oyunu')).click(); a.get_by_role('button',name='Ben yazayım').click(); a.get_by_label('Sorun').fill('En sevdiğin köşe neresi?'); a.get_by_label('Senin cevabın').fill('Cam kenarı'); a.get_by_role('button',name='Soruyu gönder').click(); expect(a.get_by_text('Bora cevaplayınca açılacak.')).to_be_visible()
    expect(b2.get_by_text('Ayla cevapladı')).to_be_visible(timeout=8000); expect(b2.get_by_text('Cam kenarı',exact=True)).to_have_count(0); b2.get_by_label('Cevabın').fill('cam kenarı'); b2.get_by_role('button',name='Cevapla').click(); expect(b2.get_by_text('Aynı cevap!')).to_be_visible(); expect(a.get_by_text('Aynı cevap!')).to_be_visible(timeout=8000); a.screenshot(path=f'{OUT}/soru.png'); step('soru oyunu: cevap önce gizli kaldı, ikisi de yazınca açıldı')
    b2.get_by_role('button',name='Soru sor ya da buluşma öner').click(); b2.get_by_role('button',name=re.compile('^Buluşma öner')).click(); b2.locator('.cekmece .liste').get_by_role('button',name=re.compile('^İnci Kahvesi')).click(); b2.get_by_role('button',name=re.compile('^Yarın')).click(); b2.locator('.cekmece').get_by_role('button',name='Buluşma öner').click(); expect(b2.locator('.bulusma-durum',has_text='Yanıt bekliyor')).to_be_visible()
    expect(a.locator('.bulusma-durum',has_text='Bora buluşmak istiyor')).to_be_visible(timeout=8000); a.get_by_role('button',name='Kabul et').click(); expect(b2.locator('.bulusma-durum',has_text='Buluşma kesinleşti')).to_be_visible(timeout=8000); expect(b2.get_by_role('button',name='Yakınımla paylaş')).to_be_visible(); b2.screenshot(path=f'{OUT}/bulusma.png')
    b2.get_by_role('button',name='İptal et').click(); expect(a.locator('.bulusma-durum',has_text='İptal edildi')).to_be_visible(timeout=8000); step('buluşma önerildi, kabul edildi, iptal edildi; iki taraf da gördü')
    # şehir sohbeti: iki yönlü, bağlantı engeli, silme, engelleme
    a.get_by_role('button',name='Geri').click(); b2.get_by_role('button',name='Geri').click(); b2.get_by_role('button',name='Sohbetler').click()
    for pg in (a,b2):
        pg.get_by_role('button',name=re.compile('^Sohbetler')).click(); pg.get_by_role('button',name=re.compile('Testşehir sohbeti')).click()
    say=lambda pg,t: (pg.get_by_role('textbox',name='Mesaj').fill(t), pg.get_by_role('button',name='Gönder').click())
    say(a,'Selam şehir <i>x</i>'); expect(b2.locator('.balon>p, .balon-yazi')).to_have_text('Selam şehir <i>x</i>',timeout=9000)
    say(b2,'kazan.com gelin'); expect(b2.get_by_text('bağlantı, telefon ya da IBAN')).to_be_visible(); expect(b2.get_by_role('textbox',name='Mesaj')).to_have_value('kazan.com gelin')
    say(b2,'Merhaba Ayla'); expect(a.locator('.balon>p, .balon-yazi').nth(1)).to_have_text('Merhaba Ayla',timeout=9000); a.wait_for_timeout(200); a.screenshot(path=f'{OUT}/sehir.png'); step('şehir sohbeti iki yönde çalıştı, bağlantı engellendi')
    b2.locator('.oda-satir.ben-yazdim').get_by_role('button',name='Sil').click(); expect(b2.locator('.balon')).to_have_count(1); step('kendi mesajını sildi')
    # @ ile etiketleme: seçiciden seç, karşıda sarı görünsün ve rozet çıksın
    b2.get_by_role('button',name='Geri').click()
    a.get_by_role('textbox',name='Mesaj').press_sequentially('Akşam @bo'); expect(a.get_by_role('list',name='Etiketlenecek kişi')).to_be_visible(); a.screenshot(path=f'{OUT}/etiket-sec.png'); a.locator('.etiket-sec button').first.click()
    expect(a.get_by_role('textbox',name='Mesaj')).to_have_value('Akşam @Bora '); a.keyboard.type('geliyor musun?'); a.get_by_role('button',name='Gönder').click(); expect(a.locator('.ben .etiket')).to_have_text('@Bora')
    expect(b2.locator('.sehir-kapi .rozet')).to_have_text('@ 1',timeout=20000); expect(b2.locator('nav .rozet')).to_have_text('1'); b2.screenshot(path=f'{OUT}/etiket-rozet.png')
    b2.get_by_role('button',name=re.compile('Testşehir sohbeti')).click(); expect(b2.locator('.oda-satir.bana .etiket')).to_have_text('@Bora'); b2.locator('.oda-satir.bana').get_by_role('button',name='Yanıtla').click(); expect(b2.get_by_role('textbox',name='Mesaj')).to_have_value('@Ayla '); b2.keyboard.type('evet'); b2.get_by_role('button',name='Gönder').click(); expect(b2.locator('.ben .etiket')).to_have_text('@Ayla'); step('etiketleme, yanıtla ve rozet çalıştı')
    b2.get_by_role('button',name='Geri').click(); expect(b2.locator('.sehir-kapi .rozet.sari')).to_have_count(0)
    # profil: şehir sohbetinden ve özel sohbetten
    a.locator('.oda-satir').get_by_role('button',name='Bora, profilini gör').first.click(); expect(a.get_by_text('Kahve ve uzun yürüyüş severim.')).to_be_visible(); expect(a.get_by_role('button',name='Mesaj yaz')).to_be_visible(); a.wait_for_timeout(300); a.screenshot(path=f'{OUT}/profil-sayfa.png'); a.get_by_role('button',name='Mesaj yaz').click(); expect(a.locator('.sayfa').last.locator('.balon')).to_have_count(6)
    b2.get_by_role('button',name='Ayla, profilini gör').click(); expect(b2.get_by_text('Kahve ve uzun yürüyüş severim.')).to_be_visible(); b2.get_by_role('button',name='Geri').last.click()
    b2.locator('.sohbet-satir button').nth(1).click(); expect(b2.locator('.balon')).to_have_count(6); b2.get_by_role('button',name='Ayla, profilini gör').last.click(); expect(b2.get_by_text('Kahve ve uzun yürüyüş severim.')).to_be_visible(); b2.get_by_role('button',name='Geri').last.click(); expect(b2.get_by_role('textbox',name='Mesaj')).to_be_visible(); step('profil şehir sohbetinden, listeden ve özel sohbetten açıldı')
    # profil ayrıntıları: biri doldurur, diğeri görür
    for pg,job in ((a,'Fırıncı'),(b2,'Öğretmen')):
        while pg.locator('.sayfa').count(): pg.locator('.sayfa').last.get_by_role('button',name='Geri',exact=True).click(); pg.wait_for_timeout(120)
        pg.get_by_role('button',name='Profil',exact=True).click(); pg.get_by_role('button',name='Ayrıntılar').click(); pg.get_by_label('İş ya da okul').fill(job); pg.get_by_role('button',name='Kediler').click(); pg.get_by_role('button',name='Sohbet',exact=True).click(); pg.get_by_role('button',name=re.compile('^İnci Kahvesi')).click()
        pg.get_by_role('button',name='Soru ekle').click(); pg.get_by_label('1. sorunun cevabı').fill('Uzun kahvaltı.'); pg.get_by_role('button',name='Kaydet').click(); expect(pg.get_by_text('4/6 bölümü dolu')).to_be_visible()
    b2.get_by_role('button',name=re.compile('^Sohbetler')).click(); b2.get_by_role('button',name='Ayla, profilini gör').click(); expect(b2.get_by_text('Fırıncı')).to_be_visible(); expect(b2.get_by_text('1 ortak ilginiz var')).to_be_visible(); expect(b2.get_by_text('Uzun kahvaltı.')).to_be_visible()
    b2.locator('.sayfa').get_by_role('button',name=re.compile('^İnci Kahvesi')).click(); expect(b2.locator('.mekan-ozet')).to_be_visible(); b2.locator('.sayfa').last.get_by_role('button',name='Geri',exact=True).click(); expect(b2.get_by_text('Fırıncı')).to_be_visible(); b2.locator('.sayfa').last.get_by_role('button',name='Geri',exact=True).click(); b2.locator('.sohbet-satir button').nth(1).click(); step('profil ayrıntıları karşı tarafta göründü, favori mekândan geri dönülebildi')
    # keşfet tercihleri: onaysız kaydedilmez, kaydedilince özet değişir
    b2.locator('.sayfa').last.get_by_role('button',name='Geri',exact=True).click(); b2.get_by_role('button',name='Keşfet',exact=True).click(); b2.get_by_role('button',name=re.compile('^Keşfet tercihleri')).click()
    b2.get_by_role('button',name='Kadınlar').click(); b2.get_by_role('button',name='Erkek',exact=True).click(); b2.get_by_label('En küçük').fill('25'); b2.get_by_label('En büyük').fill('40'); b2.get_by_role('button',name='Kaydet').click(); expect(b2.get_by_role('alert')).to_contain_text('onay kutusunu')
    b2.get_by_role('checkbox',name=re.compile('açık rıza')).check(); b2.wait_for_timeout(200); b2.screenshot(path=f'{OUT}/tercih.png'); b2.get_by_role('button',name='Kaydet').click(); expect(b2.locator('.suzgec').first).to_have_text('Kadınlar, 25-40'); expect(b2.get_by_text('Tercihlerine uyan herkesi gördün')).to_be_visible(); b2.screenshot(path=f'{OUT}/tercih-bos.png'); step('keşfet tercihleri onayla kaydedildi')
    b2.get_by_role('button',name=re.compile('^Sohbetler')).click(); b2.locator('.sohbet-satir button').nth(1).click()
    # yarım mesaj, haber çubuğu
    b2.get_by_role('button',name='Ayla, profilini gör').last.wait_for(); b2.get_by_role('textbox',name='Mesaj').fill('yarım kal'); b2.locator('.sayfa').last.get_by_role('button',name='Geri',exact=True).click(); b2.get_by_role('button',name='Keşfet',exact=True).click(); b2.wait_for_timeout(500)
    a.get_by_role('button',name=re.compile('^Sohbetler')).click(); a.locator('.sohbet-satir button').nth(1).click(); a.get_by_role('textbox',name='Mesaj').fill('Bak buradan yazdım'); a.get_by_role('button',name='Gönder').click(); a.get_by_role('button',name='Geri').click(); a.get_by_role('button',name='Profil',exact=True).click()
    expect(b2.locator('.haber')).to_contain_text('Bak buradan yazdım',timeout=20000); b2.screenshot(path=f'{OUT}/haber.png'); b2.locator('.haber').click(); expect(b2.get_by_role('textbox',name='Mesaj')).to_have_value('yarım kal'); step('başka ekrandayken haber çıktı, dokununca sohbet açıldı, yarım mesaj yerinde')
    # bağlantı kopması: sunucu yazdı ama yanıt kayboldu; yeniden denenince tek mesaj kalmalı
    lost=[0]
    def drop(r):
        lost[0]+=1; r.fetch(); r.abort()
    b2.route('**/rpc/send_message',drop); b2.get_by_role('textbox',name='Mesaj').fill('tünelden yazıyorum'); b2.get_by_role('button',name='Gönder').click(); expect(b2.get_by_role('button',name='Yeniden dene')).to_be_visible(timeout=15000); b2.screenshot(path=f'{OUT}/gitmedi.png')
    b2.unroute('**/rpc/send_message'); b2.get_by_role('button',name='Yeniden dene').click(); expect(b2.locator('.bekleyen')).to_have_count(0); b2.wait_for_timeout(3500); expect(b2.locator('.balon-yazi',has_text='tünelden yazıyorum')).to_have_count(1); assert lost[0]>=1; step('yanıtı kaybolan mesaj yeniden denendi, iki kez gitmedi')
    # plan, görünürlük, geçmiş, kayıtlı mekân
    a.get_by_role('button',name=re.compile('^Bugün ne yapıyorsun')).click(); a.get_by_label('Planın').fill('Ara 0532 123 45 67'); a.get_by_role('button',name='Planımı paylaş').click(); expect(a.get_by_role('alert')).to_contain_text('telefon'); a.get_by_label('Planın').fill('Sahilde yürüyüş'); a.get_by_role('button',name='Planımı paylaş').click(); expect(a.locator('.plan-satir')).to_contain_text('Sahilde yürüyüş')
    b2.get_by_role('button',name='Ayla, profilini gör').last.click(); expect(b2.locator('.plan')).to_contain_text('Sahilde yürüyüş'); b2.get_by_role('button',name='Geri').last.click(); step('günün planı paylaşıldı, telefon numarası reddedildi')
    a.get_by_role('button',name=re.compile('^Check-in geçmişim')).click(); expect(a.locator('.gecmis')).to_have_count(1); expect(a.locator('.rozetler .var').first).to_contain_text('İlk adım'); a.screenshot(path=f'{OUT}/gecmis.png'); a.get_by_role('button',name='Geri').click()
    a.get_by_role('button',name=re.compile('^Görünürlük')).click(); a.get_by_label(re.compile('^Mola')).check(); a.wait_for_timeout(400); a.get_by_role('button',name='Geri').click(); a.get_by_role('button',name='Keşfet',exact=True).click(); expect(a.get_by_text('Moladasın')).to_be_visible(); a.get_by_role('button',name='Moladan dön').click(); expect(a.get_by_text('Moladasın')).to_have_count(0)
    a.get_by_role('button',name='Check-in',exact=True).click(); a.get_by_role('button',name=re.compile('^İnci Kahvesi')).click(); a.get_by_role('button',name='Gitmek istiyorum').click(); expect(a.get_by_role('button',name='Listende')).to_be_visible(); a.get_by_role('button',name='Geri').click(); a.get_by_role('button',name='Gitmek istediklerim').click(); expect(a.locator('.liste li')).to_have_count(1); step('geçmiş, rozet, mola ve gidilecekler listesi çalıştı')
    n=a.evaluate("fetch('/rest/v1/rpc/export_me',{method:'POST',body:'{}',headers:{authorization:'Bearer '+JSON.parse(localStorage['semtdas.session']).access_token}}).then(r=>r.text())"); assert 'Fırıncı' in n and 'İnci Kahvesi' in n and 'Sabah kahvesi' in n; step('veri dökümü profil, check-in ve mesajları içeriyor')
    # şehir dışı kilidi
    rest(); A.set_geolocation(AWAY); a.reload(); expect(a.get_by_text('Burada Semtdaş yok')).to_be_visible(); a.screenshot(path=f'{OUT}/kilitli.png'); a.get_by_role('button',name='Hesabım').click(); expect(a.get_by_role('button',name='Hesabımı sil')).to_be_visible(); step('şehir dışında her şey kilitlendi, hesap silme açık kaldı')
    a.evaluate("document.querySelector('.sayfa .kaydir').scrollTo(0,0)"); a.screenshot(path=f'{OUT}/hesap.png')
    # şikayet ve moderasyon
    b2.get_by_role('button',name='Şikayet et').first.click(); b2.get_by_label('Taciz ya da tehdit').check(); b2.get_by_role('button',name='Şikayet et',exact=True).last.click(); expect(b2.get_by_text('Şikayetin alındı')).to_be_visible(); step('mesaj şikayet edildi')
    sql("insert into private.moderators select id from auth.users where email='bora@test.local'"); b2.reload(); b2.get_by_role('button',name='Profil').click(); b2.get_by_role('button',name='Şikayetleri incele').click(); expect(b2.get_by_text('Mesaj: Taciz ya da tehdit')).to_be_visible(); b2.wait_for_timeout(300); b2.screenshot(path=f'{OUT}/moderasyon.png'); b2.get_by_role('button',name='Kaldır').click(); expect(b2.get_by_text('Bekleyen şikayet yok')).to_be_visible(); step('moderatör şikayeti sonuçlandırdı')
    # fotoğraf onayı: kişi çeker, moderatör onaylar, işaret karşıda görünür
    b2.locator('.sayfa').last.get_by_role('button',name='Geri',exact=True).click(); b2.get_by_role('button',name=re.compile('^Fotoğraf onayı')).click(); b2.get_by_role('button',name='Başla').click(); b2.get_by_label('Özçekim yap').set_input_files('/tmp/p.jpg'); expect(b2.locator('.sayfa').get_by_text('İnceleniyor.')).to_be_visible(); b2.locator('.sayfa').last.get_by_role('button',name='Geri',exact=True).click()
    b2.get_by_role('button',name='Fotoğraf onaylarını incele').click(); expect(b2.get_by_alt_text('Onay çekimi')).to_be_visible(); b2.wait_for_timeout(300); b2.screenshot(path=f'{OUT}/onay.png'); b2.get_by_role('button',name='Aynı kişi, onayla').click(); expect(b2.get_by_text('Bekleyen onay yok')).to_be_visible(); b2.locator('.sayfa').last.get_by_role('button',name='Geri',exact=True).click(); b2.reload(); b2.get_by_role('button',name='Profil').click(); expect(b2.locator('.ben .onayli')).to_be_visible(); step('fotoğraf onayı: çekim, inceleme ve işaret')
    b2.get_by_role('button',name=re.compile('^Gizlilik')).click(); b2.wait_for_timeout(500); b2.screenshot(path=f'{OUT}/gizlilik.png'); b2.get_by_role('button',name='Geri').click()
    # hesap silme
    a.get_by_role('button',name='Hesabımı sil').click(); a.get_by_role('dialog').get_by_role('button',name='Hesabımı sil').click(); expect(a.get_by_role('button',name='Giriş yap')).to_be_visible()
    for x in (path,path.replace('.jpg','_k.jpg')):
        try: urllib.request.urlopen(f'{URL}/storage/v1/object/public/photos/{x}'); raise SystemExit('fotoğraf silinmedi: '+x)
        except urllib.error.HTTPError as e: assert e.code==404
    b2.get_by_role('button',name='Sohbetler').click(); expect(b2.get_by_text('Henüz eşleşmen yok')).to_be_visible(timeout=20000); step('hesap silindi: fotoğraflar ve sohbet de gitti')
    # şifre yenileme + yeniden giriş, süresi dolan oturum
    b2.get_by_role('button',name='Profil').click(); b2.get_by_role('button',name='Çıkış yap').click(); b2.get_by_role('dialog').get_by_role('button',name='Çıkış yap').click()
    b2.get_by_role('button',name='Giriş yap').click(); b2.get_by_label('E-posta').fill('bora@test.local'); b2.get_by_label('Şifre').fill('yanlis123'); b2.get_by_role('button',name='Giriş yap').click(); expect(b2.get_by_role('alert')).to_contain_text('yanlış')
    b2.get_by_role('button',name='Şifremi unuttum').click(); b2.get_by_role('button',name='Kod gönder').click(); b2.get_by_label('Kod').fill('654321'); b2.get_by_label('Yeni şifre').fill('yenisifre9'); b2.get_by_role('button',name='Şifreyi kaydet').click(); expect(b2.locator('.tabela h1')).to_be_visible(); step('şifre yenilendi')
    b2.evaluate("(()=>{const s=JSON.parse(localStorage['semtdas.session']);s.access_token='bozuk';localStorage['semtdas.session']=JSON.stringify(s)})()"); b2.reload(); expect(b2.locator('.tabela h1')).to_be_visible(); step('süresi dolan oturum kendiliğinden yenilendi')
    b.close()
assert not errors, errors
print('HATA YOK')
