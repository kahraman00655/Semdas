"""Deneme modundaki her ekranı gezer; sistem çubuğu çakışması, yatay taşma, düşük kontrast, adsız düğme ve küçük dokunma alanı arar.
Kullanım: python3 tests/ekran.py [acik|koyu] [yazı ölçeği, örn 1.3] [tabela rengi]     Önce: bun tests/server.ts (veya herhangi bir statik sunucu)"""
import re, sys, os, json
from playwright.sync_api import sync_playwright, expect
TEMA=(sys.argv+['acik'])[1] if len(sys.argv)>1 else 'acik'; OLCEK=float(sys.argv[2]) if len(sys.argv)>2 else 1.0; TABELA=sys.argv[3] if len(sys.argv)>3 else 'lacivert'
OUT=f"/tmp/ekran/{TEMA}-{OLCEK}-{TABELA}"+('-'+os.environ['EKRAN'] if 'EKRAN' in os.environ else ''); os.makedirs(OUT,exist_ok=True); URL=os.environ.get('URL','http://127.0.0.1:8787/'); EN,BOY=map(int,os.environ.get('EKRAN','360x780').split('x'))
TOP,BOT=28,48
CHECK=r"""([t,b])=>{const H=innerHeight,W=innerWidth,out=[];const pages=[...document.querySelectorAll('.sayfa')];const sheet=[...document.querySelectorAll('.cekmece')].at(-1);const top=sheet||pages.at(-1)||document.querySelector('.app');
const name=e=>(e.textContent||e.getAttribute('aria-label')||'').trim().slice(0,28);
const seen=e=>{const r=e.getBoundingClientRect();if(!r.width||!r.height||r.bottom<=0||r.top>=H||r.right<=0||r.left>=W)return null;const at=document.elementFromPoint(Math.min(W-1,Math.max(0,r.left+r.width/2)),Math.min(H-1,Math.max(0,r.top+r.height/2)));return at&&(e.contains(at)||at.contains(e))?r:null};
for(const e of top.querySelectorAll('button,h1,h2,input,textarea,select,a,p,b,small')){const r=seen(e);if(!r)continue;const s=e.closest('.kaydir,.cekmece,.form.tam,.karsilama,.izin,.kilitli');
 if(r.top<t-.5&&!s)out.push('ÜST '+name(e));if(r.bottom>H-b+.5&&!s)out.push('ALT '+name(e));
 if((r.right>W+1||r.left<-1)&&!e.closest('.kaydirmali,.serit,.galeri-serit,.kart,.cipler.tek,.gizli-yazi'))out.push('YAN '+name(e));
 if(e.tagName=='BUTTON'){if(!name(e))out.push('ADSIZ düğme '+e.className);if(Math.min(r.width,r.height)<40&&!e.closest('p,small,.balon,.uyari')&&!e.classList.contains('bag')&&!e.classList.contains('kisi-adi'))out.push('KÜÇÜK '+name(e)+' '+Math.round(r.width)+'x'+Math.round(r.height))}}
// Bir kutunun kenarında kesilen ve kaydırarak da ulaşılamayan düğme
for(const e of top.querySelectorAll('button')){const r=e.getBoundingClientRect();if(!r.width||e.closest('.arkada,.haber'))continue;let clip=H-b,ok=false,abs=getComputedStyle(e).position=='absolute';for(let p=e.parentElement;p;p=p.parentElement){const c=getComputedStyle(p),o=c.overflowY;if(abs&&c.position=='static')continue;abs=c.position=='absolute';if(/auto|scroll/.test(o)&&p.scrollHeight>p.clientHeight){ok=true;break}if(o!='visible')clip=Math.min(clip,p.getBoundingClientRect().bottom)}if(!ok&&r.top+r.height/2>clip)out.push('ULAŞILMAZ '+name(e))}
// Ekran okuyucu ve klavye: en üst katmanın dışına çıkılamamalı, odak içeride olmalı, resim ve alanların adı olmalı
const layer=sheet?sheet.closest('.perde'):pages.at(-1);const live='.bildirim,.haber,.cevrimdisi';
if(layer){for(const e of document.querySelectorAll('button,input,textarea,select,a[href],iframe,h1,h2'))if(!layer.contains(e)&&!e.closest('[inert]')&&!e.closest(live))out.push('ARKADAN OKUNUR '+(name(e)||e.tagName));
 if(!layer.contains(document.activeElement))out.push('ODAK DIŞARIDA '+document.activeElement.tagName)}
for(const e of top.querySelectorAll('img'))if(!e.hasAttribute('alt'))out.push('ALT YOK '+e.src.slice(-20));
for(const e of top.querySelectorAll('input,textarea,select'))if(!e.closest('[inert]')&&!(e.labels&&e.labels.length&&[...e.labels].some(l=>l.textContent.trim()))&&!e.getAttribute('aria-label'))out.push('ETİKETSİZ '+(e.placeholder||e.type));
for(const e of top.querySelectorAll('.arkada button'))if(!e.closest('[inert],[aria-hidden=true]'))out.push('ARKA KART '+name(e));
for(const e of top.querySelectorAll('svg'))if(e.getAttribute('aria-hidden')!='true'&&!e.getAttribute('aria-label'))out.push('SVG OKUNUR '+e.outerHTML.slice(0,40));
for(const s of top.querySelectorAll('.kaydir,.kilitli')){if(s.scrollHeight<=s.clientHeight+1)continue;const o=s.scrollTop;s.scrollTop=1e6;const l=[...s.querySelectorAll('button,p,input')].filter(x=>x.getClientRects().length).at(-1);if(l&&l.getBoundingClientRect().bottom>H-b+.5)out.push('DİP '+name(l));s.scrollTop=o}
if(document.documentElement.scrollWidth>W)out.push('YATAY TAŞMA');
// Kontrast: yazının gerçek zemini bulunur; fotoğrafın üstündekiler atlanır.
const c=document.createElement('canvas').getContext('2d',{willReadFrequently:true});const rgb=x=>{c.clearRect(0,0,1,1);c.fillStyle=x;c.fillRect(0,0,1,1);const d=c.getImageData(0,0,1,1).data;return [d[0],d[1],d[2],d[3]/255]};
const lum=v=>{const f=x=>{x/=255;return x<=.03928?x/12.92:((x+.055)/1.055)**2.4};return .2126*f(v[0])+.7152*f(v[1])+.0722*f(v[2])};
const bg=e=>{const stack=[];for(let x=e;x;x=x.parentElement){const v=rgb(getComputedStyle(x).backgroundColor);if(v[3]>0)stack.push(v);if(v[3]>=1)break}let r=[255,255,255];for(const v of stack.reverse())r=r.map((q,i)=>q*(1-v[3])+v[i]*v[3]);return r};
const done=new Set();for(const e of top.querySelectorAll('*')){if(![...e.childNodes].some(n=>n.nodeType==3&&n.textContent.trim()))continue;const s=getComputedStyle(e);if(!seen(e)||+s.opacity<1||e.closest('.gizli-yazi,.demo'))continue;
 const f=rgb(s.color).slice(0,3),g=bg(e),a=lum(f),z=lum(g),k=(Math.max(a,z)+.05)/(Math.min(a,z)+.05),px=parseFloat(s.fontSize),big=px>=24||(px>=18.6&&+s.fontWeight>=700);if(/^\p{Extended_Pictographic}/u.test(e.textContent.trim()))continue;
 if(k<(big?3:4.5)){const m='KONTRAST '+k.toFixed(1)+' '+name(e);if(!done.has(m)){done.add(m);out.push(m)}}}
return out}"""
# Ekran yenilenince (15 saniyede bir olur) görünen düğmeler yeniden yaratılmamalı: parmak basılıyken olursa dokunuş kaybolur.
STABLE="""async()=>{const b=[...document.querySelectorAll('button')].filter(e=>e.getClientRects().length&&!e.closest('[inert],.haber,.balon,.mesajlar'));dispatchEvent(new Event('semtdas:baglandi'));await new Promise(r=>setTimeout(r,350));return b.filter(e=>!e.isConnected).map(e=>'YENİDEN KURULDU '+(e.textContent||e.getAttribute('aria-label')||'').trim().slice(0,28))}"""
SETUP=f"""addEventListener('DOMContentLoaded',()=>{{const r=document.documentElement.style;r.setProperty('--ust','{TOP}px');r.setProperty('--alt','{BOT}px')}});
try{{localStorage.setItem('semtdas.gorunum',JSON.stringify({{mode:'{TEMA}',plate:'{TABELA}'}}))}}catch(e){{}}"""
with sync_playwright() as p:
    b=p.chromium.launch(executable_path='/usr/bin/google-chrome'); bad=[]; errs=[]
    for enter in ('true','false'):
        cx=b.new_context(viewport={'width':EN,'height':BOY},device_scale_factor=2,locale='tr-TR',timezone_id='Europe/Istanbul',reduced_motion='reduce',has_touch=True); pg=cx.new_page(); pg.set_default_timeout(8000)
        pg.on('pageerror',lambda e:errs.append(str(e))); pg.add_init_script(SETUP)
        body='window.SEMTDAS_CONFIG={enter:'+enter+'}'; pg.route('**/config.js',lambda r:r.fulfill(body=body,content_type='text/javascript')); pg.goto(URL)
        # Android yazı büyütmesi WebView'da text-size-adjust ile gelir; aynı etkiyi tüm punto değerlerini çarparak denetle.
        if OLCEK!=1: pg.evaluate("k=>{for(const s of document.styleSheets)for(const r of s.cssRules){const w=r=>{if(r.cssRules&&!r.style)[...r.cssRules].forEach(w);if(r.style){const f=r.style.fontSize;if(/px|vw|calc|min/.test(f))r.style.fontSize=`calc((${f})*${k})`}};document.documentElement.style.setProperty('--yazi',k);w(r)}document.body.style.fontSize=16*k+'px'}",OLCEK)
        def look(n):
            pg.wait_for_timeout(260); r=pg.evaluate(CHECK,[TOP,BOT]); r+=(pg.evaluate(STABLE) if OLCEK==1 and EN==360 and BOY==780 else []); pg.screenshot(path=f'{OUT}/{n}.png'); print(('✗ ' if r else '✓ ')+n,r or ''); bad.extend(r)
        btn=lambda n,**k: pg.get_by_role('button',name=n,**k); back=lambda: btn('Geri',exact=True).last.click(); tab=lambda n: btn(re.compile('^'+n)).last.click()
        end=lambda: pg.locator('.sayfa .kaydir').last.evaluate('e=>e.scrollTo(0,1e6)')
        if enter=='false':
            btn('Hesap aç').wait_for(); look('karsilama'); btn('Hesap aç').click(); look('kayit'); pg.get_by_label('E-posta').fill('a@b.co'); pg.get_by_label('Şifre').fill('gizli1234'); btn('Hesap aç').click(); pg.get_by_role('heading',name='Profilini oluştur').wait_for(); look('profil-olustur'); continue
        pg.locator('.kart').first.wait_for(); look('kesfet'); btn(re.compile('mahalle sayfası')).click(); pg.locator('.sayilar').wait_for(); look('mahalle'); back(); btn(re.compile('için not ekleyip')).click(); pg.locator('.konular').wait_for(); look('not'); btn('Kapat').click()
        btn(re.compile('^Keşfet tercihleri')).click(); look('tercih'); btn('Kadınlar').click(); btn('Kadın',exact=True).click(); end(); look('tercih-alt'); back()
        pg.locator('.kart:not(.arkada) .kart-yazi').click(); pg.locator('.galeri').wait_for(); look('kisi'); end(); look('kisi-alt'); btn('Beğen',exact=True).last.click(); pg.get_by_role('textbox',name='Mesaj').wait_for(); look('sohbet-bos')
        say=lambda t:(pg.get_by_role('textbox',name='Mesaj').fill(t),btn('Gönder').click())
        say('Selam! Akşam yürüyüşe var mısın?'); pg.wait_for_timeout(2100); say('Aptal mısın'); look('emin-misin'); btn('Mesajı değiştir').click(); say('😂😂'); pg.wait_for_timeout(2200)
        pg.locator('.balon-yazi').first.click(); look('tepki-sec'); btn('❤️ tepkisi').click(); btn('Soru sor ya da buluşma öner').click(); look('ekle'); btn(re.compile('^Soru oyunu')).click(); look('soru'); btn('Ben yazayım').click(); pg.get_by_label('Sorun').fill('Çay mı, kahve mi?'); btn('Çay',exact=True).click(); look('soru-kendi'); btn('Soruyu gönder').click(); pg.locator('.soru-kart').wait_for(); look('soru-bekliyor'); pg.locator('.ayni').wait_for(); look('soru-acildi'); btn('Soru sor ya da buluşma öner').click(); btn(re.compile('^Buluşma öner')).click(); pg.locator('.cekmece .liste li').first.wait_for(); look('bulusma-yer'); pg.locator('.cekmece .liste button').first.click(); look('bulusma-zaman'); btn(re.compile('^Yarın')).click(); pg.locator('.cekmece').get_by_role('button',name='Buluşma öner').click(); pg.locator('.bulusma').wait_for(); look('bulusma-kart'); pg.locator('.bulusma.accepted').wait_for(); look('bulusma-kabul')
        btn('Sohbet seçenekleri').click(); look('menu'); btn('Güvenli buluşma önerileri').click(); look('guven'); end(); look('guven-alt'); back(); back()
        tab('Sohbetler'); look('sohbetler'); btn(re.compile('Şehri sohbeti')).click(); pg.locator('.balon').first.wait_for(); look('sehir'); back()
        btn('Check-in',exact=True).click(); pg.locator('.liste li').first.wait_for(); look('mekanlar'); btn('Gitmek istediklerim').click(); look('mekan-kayitli'); btn('Yakınımda').click(); btn(re.compile('^Köşe Kahve')).click(); pg.locator('.mekan-ozet').wait_for(); look('mekan'); end(); look('mekan-alt'); btn('Buraya check-in yap').click(); look('form'); pg.get_by_role('radio',name='4 yıldız').click(); btn('Check-in yap',exact=True).click(); btn('Defne').wait_for(); look('mekan-sonra'); back(); btn(re.compile('^Sayfasını aç')).click(); pg.locator('.mekan-ozet').wait_for(); back()
        btn('Profil',exact=True).click(); look('ben'); pg.locator('.kaydir').evaluate('e=>e.scrollTo(0,1e6)'); look('ben-alt'); btn(re.compile('^Bugün ne')).click(); pg.get_by_label('Planın').fill('Akşam sahilde yürüyüş, eşlik eden?'); look('plan'); btn('Planımı paylaş').click(); pg.locator('.cekmece').wait_for(state='detached')
        btn(re.compile('^Check-in geçmişim')).click(); pg.locator('.gecmis').wait_for(); look('gecmis'); back(); btn(re.compile('^Fotoğraf onayı')).click(); look('onay'); btn('Başla').click(); pg.locator('.cekim').wait_for(); look('onay-poz'); pg.get_by_label('Özçekim yap').set_input_files('/tmp/p.jpg'); pg.get_by_text('İnceleniyor').first.wait_for(); look('onay-bekliyor'); back(); btn(re.compile('^Şikayetlerim')).click(); look('sikayetlerim'); back(); btn(re.compile('^Görünürlük')).click(); look('gorunurluk'); back(); btn(re.compile('^Görünüm')).click(); look('gorunum'); back()
        btn('Ayrıntılar').click(); btn(re.compile('^Köşe Kahve')).wait_for(); look('ayrinti'); pg.get_by_label('İş ya da okul').fill('Öğretmen'); btn('Yeni arkadaşlar').click(); btn('Kediler').click(); btn('Soru ekle').click(); pg.get_by_label('1. sorunun cevabı').fill('Sahilde yürüyüş, sonra kahve.'); btn(re.compile('^Köşe Kahve')).click(); end(); look('ayrinti-alt'); btn('Kaydet').click(); pg.locator('.sayfa').wait_for(state='detached'); look('ben-dolu')
        btn('Başkaları nasıl görüyor?').click(); pg.locator('.soru').wait_for(); look('onizleme'); back(); btn(re.compile('^Gizlilik')).click(); look('gizlilik'); back()
        pg.locator('.demo select').select_option('disari'); pg.get_by_text('Burada Semtdaş yok').wait_for(); look('kilitli'); btn('Hesabım').click(); look('hesabim')
    print('JS hataları',errs); print('TOPLAM SORUN',len(bad)); b.close(); sys.exit(1 if bad or errs else 0)
