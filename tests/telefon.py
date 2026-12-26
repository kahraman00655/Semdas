"""Uygulamayı Android emülatöründe dener: giriş, izin pencereleri, GPS, geri tuşu, arka plan bildirimi, koyu tema, büyük yazı.
Kullanım: python3 tests/telefon.py uygulama.apk     Önce: tests/pg.sh, bun tests/server.ts ve açık bir emülatör.  (.github/workflows/telefon.yml hepsini kurar)"""
import base64, io, json, re, subprocess, sys, threading, time, urllib.request, xml.etree.ElementTree as ET
from PIL import Image
URL='http://127.0.0.1:8787'; PKG='com.semtdas.app.deneme'; CAFE=(39.0501,30.0500); step=lambda s: print('✓',s,flush=True)
def adb(*a, raw=False, ok=False):
    r=subprocess.run(['adb',*a],capture_output=True,timeout=120)
    if r.returncode and not ok: raise SystemExit(f'adb {a}: {r.stderr.decode()[:400]}')
    return r.stdout if raw else r.stdout.decode(errors='replace')
def sh(c, **k): return adb('shell',c,**k)
def shot(name):
    im=Image.open(io.BytesIO(adb('exec-out','screencap','-p',raw=True))).convert('RGB'); im.thumbnail((300,700)); b=io.BytesIO(); im.save(b,'JPEG',quality=45); t=base64.b64encode(b.getvalue()).decode()
    for i in range(0,len(t),4000): print(f'RESIM {name} {i//4000:02d} {t[i:i+4000]}',flush=True)
def nodes():
    for _ in range(6):
        out=sh('uiautomator dump /sdcard/u.xml >/dev/null 2>&1 && cat /sdcard/u.xml',ok=True); i=out.find('<?xml')
        if i>=0:
            try: return [(n.get('text') or '',n.get('content-desc') or '',n.get('class') or '',tuple(map(int,re.findall(r'\d+',n.get('bounds')))),n.get('checked')=='true') for n in ET.fromstring(out[i:].strip()).iter('node')]
            except ET.ParseError: pass
        time.sleep(1)
    return []
def find(pat, cls=None, last=False):
    hit=[n for n in nodes() if (re.search(pat,n[0]) or re.search(pat,n[1])) and (not cls or cls in n[2]) and n[3][3]>n[3][1] and n[3][2]>n[3][0]]
    return hit[-1 if last else 0] if hit else None
def wait(pat, t=40, **k):
    end=time.time()+t
    while time.time()<end:
        n=find(pat,**k)
        if n: return n
        time.sleep(.7)
    shot('BULUNAMADI'); print('EKRANDA:',[x[0] or x[1] for x in nodes() if x[0] or x[1]][:60]); raise SystemExit(f'bulunamadı: {pat}')
def tap(pat, t=40, **k):
    x1,y1,x2,y2=wait(pat,t,**k)[3]; sh(f'input tap {(x1+x2)//2} {(y1+y2)//2}'); time.sleep(.9)
def field(i=0):
    # WebView alanın etiketini vermiyor; sırayla bulunur.
    for _ in range(20):
        e=[n for n in nodes() if 'EditText' in n[2]]
        if len(e)>i: x1,y1,x2,y2=e[i][3]; sh(f'input tap {(x1+x2)//2} {(y1+y2)//2}'); time.sleep(1); return
        time.sleep(.7)
    raise SystemExit('yazı alanı yok')
def back(): sh('input keyevent 4'); time.sleep(1)
def scroll(n=1):
    for _ in range(n): sh('input swipe 540 1700 540 700 250'); time.sleep(.6)
def scroll_to(pat, tries=9, end=2050):
    for _ in range(tries):
        n=find(pat)
        if n and 300<n[3][1] and n[3][3]<end: return
        scroll()
    raise SystemExit(f'kaydırınca bulunamadı: {pat}')
def notes(): return sh(f'dumpsys notification --noredact | grep -A45 "pkg={PKG}" | grep -E "android.(title|text)="',ok=True)
def post(path, body, token=None, kind='application/json'):
    h={'content-type':kind,'apikey':'yerel'}; token and h.update(authorization='Bearer '+token); r=urllib.request.urlopen(urllib.request.Request(URL+path, body if isinstance(body,bytes) else json.dumps(body).encode(), h)).read(); return json.loads(r) if r else None
def sql(q): urllib.request.urlopen(urllib.request.Request(URL+'/test/sql', q.encode()))
def person(name, mail):
    post('/auth/v1/signup',{'email':mail,'password':'gizli1234'}); s=post('/auth/v1/verify',{'type':'signup','email':mail,'token':'123456'}); t,u=s['access_token'],s['user']['id']
    b=io.BytesIO(); Image.new('RGB',(600,800),(40,110,90) if name=='Bora' else (190,80,60)).save(b,'JPEG'); photo=f'{u}/profilfoto1.jpg'
    for p in (photo,photo.replace('.jpg','_k.jpg')): post(f'/storage/v1/object/photos/{p}',b.getvalue(),t,'image/jpeg')
    rpc=lambda fn,**a: post('/rest/v1/rpc/'+fn,a,t); rpc('save_profile',p_name=name,p_birth_date='1995-05-05',p_bio='Kahve ve uzun yürüyüş severim.',p_photos=[photo],p_accept_terms=True); return u,rpc
def job(): sh(f'cmd jobscheduler run -f {PKG} 1',ok=True); time.sleep(6)
def crash(): return adb('logcat','-d','-b','crash')

emu,_=person('Ayla','ayla@test.local'); bora,B=person('Bora','bora@test.local'); ping=lambda: B('ping',p_lat=CAFE[0],p_lon=CAFE[1],p_accuracy=12,p_mocked=False); ping()
def gps():
    while True: subprocess.run(['adb','emu','geo','fix',str(CAFE[1]),str(CAFE[0])],capture_output=True); time.sleep(2)
threading.Thread(target=gps,daemon=True).start()
sh('settings put global window_animation_scale 0; settings put global transition_animation_scale 0; settings put global animator_duration_scale 0; settings put secure show_ime_with_hard_keyboard 1; svc power stayon true; wm dismiss-keyguard; logcat -c')
print('Android',sh('getprop ro.build.version.release').strip(),'WebView',re.findall(r'versionName=(\S+)',sh('dumpsys package com.google.android.webview'))[:1])
adb('install','-r',sys.argv[1]); adb('reverse','tcp:8787','tcp:8787'); sh(f'am start -W -n {PKG}/com.semtdas.app.MainActivity')

bad=[]
def launch(): sh(f'am force-stop {PKG}; am start -W -n {PKG}/com.semtdas.app.MainActivity')
def home(): launch(); wait('BATI MAHALLESİ',90); time.sleep(1.5)
def part(f):
    # Bir bölüm takılırsa ötekiler yine denensin: tek çalıştırmada bütün sorunlar görünür.
    try: f(); step(f.__doc__)
    except (SystemExit,AssertionError) as e: bad.append(f.__name__); print('✗',f.__doc__,'|',str(e)[:900],flush=True); shot('HATA-'+f.__name__); sh('cmd statusbar collapse'); home()
def on_top(): return sh('dumpsys activity activities | grep -m1 -E "topResumedActivity|mResumedActivity"').strip()
def shade(name): sh('cmd statusbar expand-notifications'); time.sleep(1.5); shot(name)

wait('Giriş yap',90); shot('01-karsilama'); tap('Giriş yap'); wait('E-posta'); field(0); sh('input text ayla@test.local'); time.sleep(1); shot('02-klavye'); field(1); sh('input text gizli1234'); time.sleep(.6); tap('^Giriş yap$',cls='Button',last=True); step('klavyeyle giriş yapıldı')
tap('Konumu aç'); time.sleep(1.5); shot('03-izin'); tap('(?i)while using the app|Uygulama kullanıl'); wait('BATI MAHALLESİ',90); shot('04-kesfet'); step('sistem izin penceresi ve gerçek GPS yolu: mahalle tabelası çıktı')

def izin():
    'bildirim izni ve deneme bildirimi'
    tap('^Profil$',last=True); scroll_to('^Bildirimler'); tap('^Bildirimler'); tap('Uygulama kapalıyken haber ver'); time.sleep(1); shot('05-bildirim-izni'); tap('^(Allow|İzin ver)$'); wait('Deneme bildirimi gönder'); shot('06-bildirim-acik'); tap('Deneme bildirimi gönder'); time.sleep(1.5)
    assert 'Bildirimler çalışıyor' in notes(), notes(); shade('07-deneme-bildirimi'); sh('cmd statusbar collapse'); time.sleep(1)
def sorgu():
    '15 dakikalık sorgu kuruldu, yeniden başlatmada sürecek'
    j=sh(f'dumpsys jobscheduler | grep -A25 "{PKG}/com.semtdas.app.NoticeJob"'); assert 'PERIODIC' in j and 'PERSISTED' in j, j[:800]
def geri():
    'geri tuşu önce sayfayı, sonra uygulamayı kapattı'
    back(); assert find('^Profil$'), 'sayfa kapanmadı'; back(); time.sleep(1); assert PKG not in on_top(), on_top()
def arka():
    'uygulama arkadayken mesaj ve eşleşme bildirimi geldi, ad ve metin yok; dokununca Sohbetler açıldı'
    global m
    sh('input keyevent 3'); time.sleep(3); ping(); sql(f"insert into private.swipes (from_id,to_id,liked) values ('{emu}','{bora}',true)"); m=B('swipe',p_to=emu,p_like=True)['match_id']; B('send_message',p_match=m,p_body='gizli kalacak cümle'); job(); n=notes(); print(n)
    assert 'Yeni bir mesajın var' in n and 'Yeni bir eşleşmen var.' in n and 'gizli' not in n and 'Bora' not in n, n; shade('08-arka-plan'); tap('Yeni bir mesajın var'); wait('Sıra sende',60); shot('09-bildirimden'); assert 'Yeni bir mesaj' not in notes(), 'bildirim kalkmadı'
def acik():
    'uygulama açıkken bildirim çıkmadı, sohbet klavyeyle birlikte görünüyor'
    B('send_message',p_match=m,p_body='açıkken gelen'); job(); assert 'Yeni bir mesaj' not in notes(), notes(); tap('^Sohbetler',last=True); tap('^Bora',last=True); wait('açıkken gelen'); time.sleep(1); field(0); shot('10-sohbet-klavye')
def okunan():
    'okunan mesaj için yeniden bildirim gelmedi'
    sh('input keyevent 3'); time.sleep(2); job(); assert 'mesaj' not in notes(), notes()
def bulusma():
    'yaklaşan buluşma hatırlatıldı'
    sh('input keyevent 3'); sql(f"with g as (insert into private.messages (match_id,sender,kind,body) values ('{m}','{bora}','meetup','Buluşma önerisi') returning id) insert into private.meetups (message_id,venue_id,starts_at,status) select g.id,(select id from private.venues where name='İnci Kahvesi'),now()+interval '40 minutes','accepted' from g"); job(); assert 'Buluşman yaklaşıyor' in notes() and 'Saat ' in notes(), notes(); shade('11-bulusma'); sh('cmd statusbar collapse')
def zorla():
    'zorla durdurulup yeniden açılınca bildirim sorgusu yeniden kuruldu'
    sh(f'am force-stop {PKG}'); time.sleep(1); find_job=lambda: sh(f'dumpsys jobscheduler | grep "JOB #" | grep "{PKG}/com.semtdas.app.NoticeJob"',ok=True).strip(); assert not find_job(), 'beklenen: Android sorguyu siler'; home(); assert find_job(), 'sorgu yok'
def koyu():
    'koyu tema ve %130 yazı'
    sh('cmd uimode night yes; settings put system font_scale 1.3'); home(); shot('12-koyu-buyuk'); tap('^Profil$',last=True); shot('13-koyu-profil')
def foto():
    'telefonun fotoğraf seçicisinden fotoğraf eklendi ve kaydedildi'
    Image.new('RGB',(3000,4000),(30,60,140)).save('/tmp/foto.jpg'); adb('push','/tmp/foto.jpg','/sdcard/Pictures/foto.jpg'); sh('content call --uri content://media --method scan_volume --arg external_primary'); sh('cmd uimode night no; settings put system font_scale 1.0'); home(); tap('^Profil$',last=True); tap('Fotoğraf ve yazı'); wait('Profili düzenle'); time.sleep(1); tap('Fotoğraf ekle|Choose|Dosya seç'); time.sleep(3); shot('14-foto-secici'); top=on_top(); assert 'photo' in top.lower() or 'documentsui' in top.lower(), top; tap('(?i)^photo taken|^Photo'); time.sleep(1); add=find('(?i)^add|^done|^select$'); add and tap('(?i)^add|^done|^select$'); wait('Profili düzenle'); time.sleep(4); shot('16-foto-eklendi'); scroll_to('Değişiklikleri kaydet',end=2330); tap('Değişiklikleri kaydet'); wait('Değişiklikler kaydedildi|^Profil$'); time.sleep(2)
    n=json.loads(urllib.request.urlopen(urllib.request.Request(URL+'/test/sor',f"select count(*)::int n from private.profile_photos where user_id='{emu}' and not hidden".encode())).read())[0]['n']; assert n==2, f'fotoğraf sayısı {n}'
def paylas():
    'paylaş menüsü açıldı'
    home(); tap('^Profil$',last=True); scroll_to('Arkadaşını çağır'); tap('Arkadaşını çağır'); time.sleep(2.5); shot('15-paylas'); assert PKG+'/' not in on_top(), on_top(); back()
def cikis():
    'çıkışta sorgu durdu'
    home(); tap('^Profil$',last=True); scroll_to('^Çıkış yap'); tap('^Çıkış yap'); tap('^Çıkış yap$',cls='Button',last=True); wait('Hesap aç'); time.sleep(1); j=sh(f'dumpsys jobscheduler | grep "JOB #" | grep "{PKG}/com.semtdas.app.NoticeJob"',ok=True); assert not j.strip(), j
for f in (izin,sorgu,geri,arka,acik,okunan,bulusma,zorla,koyu,foto,paylas,cikis): part(f)
c=crash(); assert PKG not in c, c[-3000:]
if bad: raise SystemExit('GEÇMEYEN: '+', '.join(bad))
print('HATA YOK')
