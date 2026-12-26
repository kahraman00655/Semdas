"""Ekranda çalışan denetimler: ekran.py deneme modundaki, e2e.py gerçek sunucudaki ekranlarda kullanır."""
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
# Telefon kabuğunun (MainActivity.Bridge) yerine geçer.
def stub(lat=39.0501, lon=30.05):
    return """window.SemtdasNative={durum:'kapali',locate(id){setTimeout(()=>window.__semtdasLocation({id,lat:%s,lon:%s,accuracy:15,mocked:false}),40)},bars(){},isNight(){return false},buzz(){},share(t){window.paylasilan=t},openAppSettings(){},openLocationSettings(){},
about(){return JSON.stringify({code:5,version:'1.0.5',device:'Android 15, Samsung SM-A546E, WebView 131'})},noticeState(){return this.durum},noticeOn(...a){window.anahtar=a;this.durum='acik';window.__semtdasNotice('acik')},noticeOff(){this.durum='kapali';window.__semtdasNotice&&window.__semtdasNotice('kapali')},noticeTest(){window.denendi=1},openNoticeSettings(){}};""" % (lat, lon)
