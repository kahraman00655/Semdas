"""Mağaza ekran görüntülerini deneme modundan üretir (1080x1920).  Önce: tests/pg.sh && bun tests/server.ts"""
import re, os
from playwright.sync_api import sync_playwright, expect
OUT=os.path.join(os.path.dirname(__file__),'..','store','')
with sync_playwright() as p:
    b=p.chromium.launch(executable_path='/usr/bin/google-chrome'); errs=[]
    def open_app(mode='acik'):
        cx=b.new_context(viewport={'width':432,'height':768},device_scale_factor=2.5,locale='tr-TR',timezone_id='Europe/Istanbul',reduced_motion='reduce'); pg=cx.new_page(); pg.on('pageerror',lambda e:errs.append(str(e)))
        pg.add_init_script(f"localStorage.setItem('semtdas.gorunum',JSON.stringify({{mode:'{mode}',plate:'lacivert'}}))")
        pg.route('**/config.js',lambda r:r.fulfill(body='window.SEMTDAS_CONFIG={enter:true}',content_type='text/javascript')); pg.goto(os.environ.get('URL','http://127.0.0.1:8787/')); pg.add_style_tag(content='.demo,.bildirim,.haber{display:none!important}'); pg.locator('.kart').first.wait_for(); return pg
    pg=open_app(); shot=lambda n:(pg.evaluate('document.activeElement.blur()'),pg.wait_for_timeout(300),pg.screenshot(path=OUT+n)); B=lambda n,**k: pg.get_by_role('button',name=n,**k); back=lambda: B('Geri',exact=True).last.click()
    B(re.compile('mahalle sayfası')).click(); pg.locator('.sayilar').wait_for(); shot('ekran-7-mahalle.png'); back()
    B('Check-in',exact=True).click(); B(re.compile('Köşe Kahve')).wait_for(); shot('ekran-2-mekanlar.png')
    B(re.compile('Köşe Kahve')).click(); B('Buraya check-in yap').click(); pg.get_by_role('radio',name='5 yıldız').click(); pg.get_by_label('Yorum (isteğe bağlı)').fill('Cam kenarı akşamüstü çok güzel.'); B('Check-in yap',exact=True).click(); B('Defne').wait_for(); shot('ekran-3-mekan.png'); back()
    B('Keşfet',exact=True).click(); pg.get_by_text('Aynı mekânda').first.wait_for(); shot('ekran-1-kesfet.png')
    pg.locator('.kart:not(.arkada) .kart-yazi').click(); pg.locator('.soru').first.wait_for(); pg.locator('.sayfa .kaydir').evaluate('e=>e.scrollTo(0,190)'); shot('ekran-4-profil.png'); B('Beğen',exact=True).last.click(); pg.get_by_role('textbox',name='Mesaj').wait_for()
    B('Soru oyunuyla başla').click(); B('Ben yazayım').click(); pg.get_by_label('Sorun').fill('Çay mı, kahve mi?'); B('Çay',exact=True).click(); B('Soruyu gönder').click(); pg.locator('.ayni').wait_for()
    B('Soru sor ya da buluşma öner').click(); B(re.compile('^Buluşma öner')).click(); pg.locator('.cekmece .liste button').first.click(); B(re.compile('^Yarın')).click(); pg.locator('.cekmece').get_by_role('button',name='Buluşma öner').click(); pg.locator('.bulusma.accepted').wait_for(); pg.wait_for_timeout(1500); pg.locator('.sayfa .kaydir').evaluate('e=>e.scrollTo(0,46)'); shot('ekran-5-sohbet.png'); back()
    B(re.compile('^Sohbetler')).click(); B(re.compile('Şehri sohbeti')).click(); pg.locator('.balon').first.wait_for(); pg.locator('.oda-satir').nth(3).get_by_role('button',name='Yanıtla').click(); pg.keyboard.type('sağ ol, evden çıkmak üzereydim!'); B('Gönder').click(); expect(pg.locator('.oda-satir.bana')).to_have_count(1,timeout=9000); shot('ekran-6-sehir-sohbeti.png')
    pg=open_app('koyu'); shot('ekran-8-koyu-tema.png'); print('hatalar',errs); b.close()
