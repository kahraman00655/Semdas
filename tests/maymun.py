"""Rastgele dokunan "maymun": deneme modunda binlerce rastgele işlem yapar; çökme, boş ekran ve sıkışan sayfa arar.  python3 tests/maymun.py [adım] [tohum]"""
import random, sys, os
from playwright.sync_api import sync_playwright
STEPS=int(sys.argv[1]) if len(sys.argv)>1 else 600; SEED=int(sys.argv[2]) if len(sys.argv)>2 else 1; random.seed(SEED); URL=os.environ.get('URL','http://127.0.0.1:8787/')
WORDS=['Selam','aptal','@De','iban atar mısın','😂','a'*500,'<b>x</b>','   ','Akşam yürüyüş?','0532 123 45 67','ğüşıöç İĞÜŞÖÇ']
VISIBLE="""()=>{const top=[...document.querySelectorAll('.perde')].at(-1)||[...document.querySelectorAll('.sayfa')].at(-1)||document.querySelector('.app');return [...top.querySelectorAll('button:not(:disabled),input,textarea,select')].filter(e=>{const r=e.getBoundingClientRect();if(!r.width||r.bottom<0||r.top>innerHeight||r.right<0||r.left>innerWidth)return false;const a=document.elementFromPoint(Math.min(innerWidth-1,Math.max(0,r.left+r.width/2)),Math.min(innerHeight-1,Math.max(0,r.top+r.height/2)));return a&&(e.contains(a)||a.contains(e))}).map((e,i)=>{e.dataset.m=i;return [i,e.tagName,e.type||'',(e.textContent||e.getAttribute('aria-label')||'').trim().slice(0,40),e.getBoundingClientRect().x+e.getBoundingClientRect().width/2,Math.min(innerHeight-2,Math.max(2,e.getBoundingClientRect().y+e.getBoundingClientRect().height/2))]})}"""
SKIP=('Çıkış yap','Hesabımı sil','Verilerimi indir','Yakınımla paylaş')
with sync_playwright() as p:
    b=p.chromium.launch(executable_path='/usr/bin/google-chrome'); cx=b.new_context(viewport={'width':360,'height':780},locale='tr-TR',timezone_id='Europe/Istanbul',reduced_motion='reduce'); pg=cx.new_page(); pg.set_default_timeout(3000); errs=[]; trail=[]
    pg.on('pageerror',lambda e:errs.append((str(e),trail[-6:]))); pg.on('console',lambda m:m.type=='error' and 'net::' not in m.text and errs.append((m.text[:300],trail[-6:])))
    pg.route('**/config.js',lambda r:r.fulfill(body='window.SEMTDAS_CONFIG={enter:true}',content_type='text/javascript')); pg.goto(URL); pg.locator('.kart').first.wait_for(); empty=0; seen=set()
    for n in range(STEPS):
        els=pg.evaluate(VISIBLE)
        if not els:
            empty+=1; pg.wait_for_timeout(200)
            if empty>15: errs.append(('SIKIŞTI: dokunulacak hiçbir şey yok',trail[-8:])); pg.screenshot(path='/tmp/maymun.png'); print(pg.evaluate("[...document.querySelectorAll('.perde,.sayfa')].map(e=>e.className+' | '+(e.getAttribute('aria-label')||e.firstElementChild?.getAttribute('aria-label'))+' | '+JSON.stringify(e.getBoundingClientRect())+' in '+e.parentElement.className)")); break
            continue
        empty=0
        if random.random()<.08: trail.append('GERİ'); pg.evaluate("window.__semtdasBack&&window.__semtdasBack()"); continue
        i,tag,typ,name,x,y=random.choice(els)
        if any(s in name for s in SKIP): continue
        el=pg.locator(f'[data-m="{i}"]').first; trail.append(f'{tag} {name}'); seen.add(name)
        try:
            if tag=='TEXTAREA' or (tag=='INPUT' and typ in('text','search')): el.fill(random.choice(WORDS)[:140],timeout=400)
            elif tag=='SELECT': el.select_option(index=random.choice([0,0,1,2]),timeout=400)
            elif tag=='INPUT' and typ=='file': el.set_input_files('/tmp/p.jpg',timeout=400)
            elif tag=='INPUT' and typ=='range': el.fill(str(random.randint(18,60)),timeout=400)
            elif tag=='INPUT' and typ in('date','datetime-local'): pass
            else: pg.mouse.click(min(358,max(2,x)),y)
        except Exception as e:
            if 'Timeout' not in str(e) and 'detached' not in str(e): trail.append('! '+str(e)[:80])
        if n%5==0: pg.wait_for_timeout(random.choice([0,60,300]))
        if not pg.evaluate("document.querySelector('.app')&&document.querySelector('.app').children.length>0"): errs.append(('BOŞ EKRAN',trail[-8:])); break
    print(f'{n+1} adım, {len(seen)} farklı düğme, hata: {len(errs)}'); [print('✗',e) for e in errs[:6]]; b.close(); sys.exit(1 if errs else 0)
