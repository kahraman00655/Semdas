"""Zor ağ koşulları: kopan ve yavaş bağlantı, çift dokunma, yarıda kalan yükleme, internetsiz açılış.  Önce: tests/pg.sh ve bun tests/server.ts"""
import re, json, time, urllib.request
from PIL import Image
from playwright.sync_api import sync_playwright, expect
URL='http://127.0.0.1:8787'; CAFE={'latitude':39.0501,'longitude':30.0500,'accuracy':15}
def sor(q): return json.loads(urllib.request.urlopen(urllib.request.Request(URL+'/test/sor',q.encode())).read())
def sql(q): urllib.request.urlopen(urllib.request.Request(URL+'/test/sql',q.encode()))
for i in range(3): Image.new('RGB',(900,1200),(60*i,120,90)).save(f'/tmp/f{i}.jpg')
step=lambda s: print('✓',s); errors=[]
API=re.compile(r'/(rest|auth|storage)/v1/')
with sync_playwright() as p:
    b=p.chromium.launch(executable_path='/usr/bin/google-chrome')
    def ctx(): return b.new_context(viewport={'width':360,'height':740},locale='tr-TR',timezone_id='Europe/Istanbul',geolocation=CAFE,permissions=['geolocation'])
    def page(c):
        g=c.new_page(); g.set_default_timeout(12000); g.on('pageerror',lambda e:errors.append(str(e))); return g
    B=lambda g,n,**k: g.get_by_role('button',name=n,**k)
    def cut(c): c.route(API,lambda r:r.abort())
    def join(c): c.unroute(API)
    def account(g,mail):
        g.goto(URL); B(g,'Hesap aç').click(); g.get_by_label('E-posta').fill(mail); g.get_by_label('Şifre').fill('gizli1234'); B(g,'Hesap aç').click(); g.get_by_label('Kod').fill('123456'); B(g,'Doğrula').click(); g.get_by_label('Fotoğraf ekle').wait_for()
    # 1. yarıda kalan yükleme + 2. taslak
    A=ctx(); a=page(A); account(a,'kopuk@test.local'); n=[0]
    def second(r):
        if r.request.url.endswith('_k.jpg'): return r.continue_()
        n[0]+=1; r.abort() if n[0]==2 else r.continue_()
    A.route('**/storage/v1/object/photos/**',second); a.get_by_label('Fotoğraf ekle').set_input_files(['/tmp/f0.jpg','/tmp/f1.jpg','/tmp/f2.jpg'])
    expect(a.locator('.foto img')).to_have_count(1); expect(B(a,'Kalan 2 fotoğrafı yeniden dene')).to_be_visible(); B(a,'Kalan 2 fotoğrafı yeniden dene').click(); expect(a.locator('.foto img')).to_have_count(3); expect(a.get_by_role('alert')).to_have_count(0); step('yarıda kalan yükleme yeniden seçmeden tamamlandı'); A.unroute('**/storage/v1/object/photos/**')
    a.get_by_label('Ad',exact=True).fill('Aslı'); a.get_by_label('Doğum tarihi').fill('1996-04-04'); a.get_by_label('Hakkında').fill('Kahve ve uzun yürüyüş severim.'); a.reload(); expect(a.get_by_label('Ad',exact=True)).to_have_value('Aslı'); expect(a.locator('.foto img')).to_have_count(3); expect(a.get_by_label('Doğum tarihi')).to_have_value('1996-04-04'); step('uygulama kapanınca profil taslağı durdu')
    # yavaş yüklemede Kaydet beklemeli
    A.route('**/storage/v1/object/photos/**',lambda r:(time.sleep(.6),r.continue_())); a.get_by_label('Fotoğraf ekle').set_input_files('/tmp/p.jpg'); expect(B(a,'Fotoğraf yükleniyor')).to_be_disabled(); expect(a.locator('.foto img')).to_have_count(4); A.unroute('**/storage/v1/object/photos/**'); a.get_by_role('checkbox').check(); B(a,'Profili oluştur').click(); B(a,'Konumu aç').click(); a.locator('.tabela').wait_for(); assert a.evaluate("localStorage['semtdas.taslak']") is None; step('yükleme sürerken kaydetme bekledi, taslak temizlendi')
    C=ctx(); c=page(C); account(c,'yavas@test.local'); c.get_by_label('Fotoğraf ekle').set_input_files('/tmp/f1.jpg'); expect(c.locator('.foto img')).to_have_count(1); c.get_by_label('Ad',exact=True).fill('Cem'); c.get_by_label('Doğum tarihi').fill('1994-04-04'); c.get_by_label('Hakkında').fill('Kahve ve uzun yürüyüş severim.'); c.get_by_role('checkbox').check(); B(c,'Profili oluştur').click(); B(c,'Konumu aç').click(); c.locator('.kart').first.wait_for()
    # 6. yavaş ağda çift dokunma
    def slow(r): time.sleep(.35); r.continue_()
    for x in (A,C): x.route('**/rest/v1/rpc/*',slow)
    B(c,'Beğen',exact=True).dblclick(); c.wait_for_timeout(1500); a.reload(); a.locator('.kart').first.wait_for(); B(a,'Beğen',exact=True).dblclick(); a.get_by_role('dialog',name='Eşleştiniz').wait_for(); B(a,'Mesaj yaz').dblclick(); a.get_by_role('textbox',name='Mesaj').fill('bir kez'); B(a,'Gönder').dblclick(); a.wait_for_timeout(2500)
    assert sor("select count(*)::int n from private.messages where body='bir kez'")[0]['n']==1; assert a.locator('.sayfa').count()==1; assert sor('select count(*)::int n from private.swipes')[0]['n']==2; step('yavaş ağda çift dokunma: tek beğeni, tek mesaj, tek sayfa')
    for x in (A,C): x.unroute('**/rest/v1/rpc/*')
    # 4 + 7. bağlantı kopunca sayfa kapanmaz, mesaj kendiliğinden gider
    cut(A); a.get_by_role('textbox',name='Mesaj').fill('tünelde yazdım'); B(a,'Gönder').click(); expect(a.get_by_text('Bağlantı yok, gelince gönderilecek.')).to_be_visible(); expect(a.locator('.cevrimdisi')).to_be_visible(); assert a.evaluate("getComputedStyle(document.querySelector('.cevrimdisi')).opacity")=='1'; a.screenshot(path='/tmp/e2e/cevrimdisi.png'); a.get_by_role('textbox',name='Mesaj').fill('ikinci'); B(a,'Gönder').click(); expect(a.locator('.olmadi')).to_have_count(2)
    B(a,'Geri',exact=True).last.click(); B(a,'Check-in',exact=True).click(); expect(a.get_by_text('Bağlantı kurulamadı').first).to_be_visible(); a.screenshot(path='/tmp/e2e/cevrimdisi2.png'); expect(a.locator('nav')).to_be_visible(); join(A)
    expect(a.locator('.cevrimdisi')).to_have_count(0,timeout=12000); expect(a.get_by_text('İnci Kahvesi').first).to_be_visible(); a.wait_for_timeout(1500); r=sor("select body from private.messages where body in ('tünelde yazdım','ikinci') order by id"); assert [x['body'] for x in r]==['tünelde yazdım','ikinci'],r; step('bağlantı gelince ekran kendiliğinden doldu, bekleyen iki mesaj sırayla ve birer kez gitti')
    # 5. sunucu geçici hata verince oturum düşmez
    a.evaluate("(()=>{const s=JSON.parse(localStorage['semtdas.session']);s.expires_at=0;localStorage['semtdas.session']=JSON.stringify(s)})()"); A.route('**/auth/v1/token*',lambda r:r.fulfill(status=503,body='bakım')); a.reload(); expect(B(a,'Yeniden dene')).to_be_visible(); assert a.evaluate("!!localStorage['semtdas.session']"); A.unroute('**/auth/v1/token*'); B(a,'Yeniden dene').click(); a.locator('.tabela').wait_for(); step('sunucu bakımdayken oturum korundu')
    # 3. internetsiz açılış
    cut(A); a.reload(); expect(a.get_by_text('Açılamadı')).to_be_visible(); expect(a.locator('.cevrimdisi')).to_be_visible(); join(A); a.locator('.tabela').wait_for(timeout=15000); step('internetsiz açıldı, bağlantı gelince kendiliğinden girdi')
    # yavaş check-in: çift dokunma ve kayıp yanıt
    B(a,'Check-in',exact=True).click(); B(a,re.compile('^İnci Kahvesi')).click(); B(a,'Buraya check-in yap').click(); a.get_by_role('radio',name='4 yıldız').click(); lost=[0]
    def drop(r):
        lost[0]+=1; r.fetch(); r.abort()
    A.route('**/rpc/check_in_venue',drop); B(a,'Check-in yap',exact=True).dblclick(); expect(a.locator('.cekmece').get_by_role('alert')).to_be_visible(); A.unroute('**/rpc/check_in_venue'); B(a,'Check-in yap',exact=True).click(); a.locator('.cekmece').wait_for(state='detached'); assert sor('select count(*)::int n from private.checkins where created_at > now() - interval \'1 hour\'')[0]['n']==1; step('yanıtı kaybolan check-in iki kez yazılmadı')
    print('HATA YOK' if not errors else f'HATALAR {errors}'); b.close(); raise SystemExit(1 if errors else 0)
