import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Auth } from './auth';
import { Chat, Matches } from './chat';
import { CityChat } from './city';
import { getSpot, setSpot, SPOTS } from './demo';
import { Discover } from './discover';
import { AppError, codeOf, textFor, textOf } from './errors';
import { HoodPage, NoticeSheet } from './hood';
import { MeScreen } from './me';
import { about, buzz, locate, openSettings } from './native';
import { BACK, useUp } from './net';
import { flush, forget } from './outbox';
import { Places, VenuePage } from './places';
import { reportTo } from './report';
import { Banned, CityWish, UpdateScreen } from './support';
import { PersonPage } from './person';
import { ProfileForm } from './profile-form';
import type { Backend, CityStatus, Match, Me, Place } from './types';
import { AppCtx, Button, Confirm, Ctx, Icon, left, Loading, Page, Plate, Tab, useNow } from './ui';

// Üst üste açılan sayfalar. Aynı sayfa yeniden istenirse yığın o sayfaya kadar kapanır, sonsuza uzamaz.
type Sheet = { k: 'mekan' | 'sohbet' | 'sehir' | 'kisi' | 'mahalle'; id: string };
const push = (k: Sheet['k'], id = '') => (s: Sheet[]) => { const i = s.findIndex((x) => x.k === k && x.id === id); return i >= 0 ? s.slice(0, i + 1) : [...s, { k, id }]; };
const ASKED = 'semtdas.konum';
const asked = () => { try { return localStorage.getItem(ASKED) === '1'; } catch { return false; } };

export function App({ api }: { api: Backend }) {
  const [inside, setInside] = useState(api.signedIn()); const [me, setMe] = useState<Me | null>(null);
  const [ready, setReady] = useState(api.demo || asked()); const [place, setPlace] = useState<Place | null>(null); const [problem, setProblem] = useState('');
  const [tab, setTab] = useState<Tab>('kesfet'); const [stack, setStack] = useState<Sheet[]>([]); const [status, setStatus] = useState<CityStatus | null>(null); const [tick, setTick] = useState(0);
  const [matches, setMatches] = useState<Match[] | null>(null); const [note, setNote] = useState(''); const [boot, setBoot] = useState('');
  // Uygulama açıkken gelen haber: başka ekrandayken üstte kısa süre görünür, dokununca sohbet açılır.
  const [news, setNews] = useState<{ id: string; name: string; photo?: string; text: string } | null>(null); const seen = useRef<Map<string, string> | null>(null); const own = useRef(new Set<string>());
  const [leaving, setLeaving] = useState(false); const [account, setAccount] = useState(false);
  const lastPing = useRef(0); const pinging = useRef<Promise<void> | null>(null); const noteTimer = useRef<any>(0);
  const now = useNow(20000);

  // Kişi başka bir şeye dokununca bildirim çekilir; yeni açılan sayfanın düğmesini örtmesin.
  useEffect(() => { if (!note) return; const hide = () => setNote(''); addEventListener('pointerdown', hide); return () => removeEventListener('pointerdown', hide); }, [note]);
  const toast = useCallback((t: string) => { setNote(t); clearTimeout(noteTimer.current); noteTimer.current = setTimeout(() => setNote(''), 3500); }, []);
  const loadMe = useCallback(async () => { setBoot(''); try { setMe(await api.rpc<Me>('me')); } catch (e) { setBoot(textOf(e)); } }, [api]);

  useEffect(() => {
    const out = () => { setInside(false); setMe(null); setPlace(null); setMatches(null); setProblem(''); setTab('kesfet'); setStack([]); setStatus(null); setAccount(false); setNews(null); seen.current = null; forget(); };
    addEventListener('semtdas:out', out); return () => removeEventListener('semtdas:out', out);
  }, []);
  useEffect(() => { if (inside) loadMe(); }, [inside, loadMe]);

  const here = useRef(false); here.current = !!place?.in_city;
  const refreshPlace = useCallback((silent = false) => (pinging.current ??= (async () => {
    try { const p = await api.rpc<Place>('ping', await locate()); lastPing.current = Date.now(); setPlace(p); setProblem(''); if (!p.in_city) setStack([]);
      // Beklenmez: beklenirse bu sırada istenen yeni konum isteği yutulur ve ekran bekler durumda kalır.
      api.rpc<Me>('me').then(setMe, () => {}); }
    catch (e) {
      const c = codeOf(e); if (c === 'banned') return void loadMe();
      // Şehirdeyken geçici bir aksama açık sayfayı, yazılan mesajı kapatmasın: kısa bildirim yeter.
      if (here.current && ['offline', 'timeout', 'unknown'].includes(c)) { if (!silent) toast(textOf(e)); }
      else if (!silent || c === 'mock_location') setProblem(c);
    }
    finally { pinging.current = null; }
  })()), [api, loadMe, toast]);

  const call = useCallback(async <T = any,>(fn: string, args?: Record<string, unknown>): Promise<T> => {
    try { const r: any = await api.rpc<T>(fn, args); if (fn === 'swipe' && r?.matched) own.current.add(r.match_id); return r; }
    catch (e) {
      const c = codeOf(e);
      if (c === 'location_stale') { await refreshPlace(); return api.rpc<T>(fn, args); }
      if (c === 'outside_city') setPlace({ in_city: false, city: null, neighborhood: null, district: null });
      if (c === 'banned') loadMe();
      throw e;
    }
  }, [api, refreshPlace, loadMe]);

  const profiled = !!me?.profile && !me.banned;
  useEffect(() => {
    if (!profiled || !ready) return;
    refreshPlace();
    const tick = () => { if (document.visibilityState === 'visible' && Date.now() - lastPing.current > 4 * 60000) refreshPlace(true); };
    const t = setInterval(tick, 30000); document.addEventListener('visibilitychange', tick);
    return () => { clearInterval(t); document.removeEventListener('visibilitychange', tick); };
  }, [profiled, ready, refreshPlace]);

  useEffect(() => { if (!profiled) return; reportTo((t) => api.rpc('log_error', { p_text: t, p_device: about().line }).catch(() => {})); return () => reportTo(null); }, [profiled, api]);

  const active = profiled && !!place?.in_city;
  const loadMatches = useCallback(async () => { try { setMatches(await call<Match[]>('matches')); } catch { /* bir sonraki yoklamada */ } }, [call]);
  const loadStatus = useCallback(async () => { try { setStatus(await call<CityStatus>('city_status')); } catch { /* bir sonraki yoklamada */ } }, [call]);
  // Düzenli yoklama: liste değişmediyse sunucu yalnızca özet gönderir, mobil veri harcanmaz.
  useEffect(() => {
    if (!active) return; let tag = '';
    const all = async () => { try { const r = await call<{ tag: string; matches?: Match[]; city: CityStatus }>('pulse', { p_tag: tag }); tag = r.tag; if (r.matches) setMatches(r.matches); setStatus(r.city); } catch { /* bir sonraki yoklamada */ } };
    const wake = () => document.visibilityState === 'visible' && all(); all(); const t = setInterval(wake, 15000); document.addEventListener('visibilitychange', wake);
    return () => { clearInterval(t); document.removeEventListener('visibilitychange', wake); };
  }, [active, call]);

  // Bağlantı: yokken 5 saniyede bir yoklanır, gelince açık ekranlar yenilenir ve bekleyen mesajlar gider.
  const up = useUp(); const again = useRef(() => {});
  again.current = () => { if (boot || !me) loadMe(); if (problem === 'offline' || (profiled && ready && !place)) { setProblem(''); refreshPlace(); } setTick((n) => n + 1); if (active) flush(call).then(loadMatches); };
  useEffect(() => { const f = () => again.current(); addEventListener(BACK, f); return () => removeEventListener(BACK, f); }, []);
  useEffect(() => {
    if (up || !inside) return;
    const probe = () => { if (document.visibilityState === 'visible') api.rpc('me').catch(() => {}); };
    const t = setInterval(probe, 5000); addEventListener('online', probe); return () => { clearInterval(t); removeEventListener('online', probe); };
  }, [up, inside, api]);

  // Karşı taraf eşleşmeyi kaldırırsa açık sohbet yığından da çıksın.
  useEffect(() => { if (matches) setStack((s) => (s.every((x) => x.k !== 'sohbet' || matches.some((m) => m.id === x.id)) ? s : s.filter((x) => x.k !== 'sohbet' || matches.some((m) => m.id === x.id)))); }, [matches]);

  const watching = useRef<(id: string) => boolean>(() => false); watching.current = (id: string) => (stack.at(-1)?.k === 'sohbet' && stack.at(-1)!.id === id) || (tab === 'sohbet' && !stack.length);
  useEffect(() => {
    if (!matches) return;
    const key = (m: Match) => `${m.last?.at ?? ''}|${m.last?.body ?? ''}`, before = seen.current; seen.current = new Map(matches.map((m) => [m.id, key(m)])); if (!before) return;
    const m = matches.find((x) => (before.has(x.id) ? before.get(x.id) !== key(x) && ((x.last && !x.last.mine && x.unread > 0) || x.news) : !own.current.has(x.id)) && !watching.current(x.id)); if (!m) return;
    setNews({ id: m.id, name: m.name, photo: m.photos[0], text: before.has(m.id) ? m.last!.body : 'Eşleştiniz. İlk mesajı sen yaz.' }); buzz('onay');
  }, [matches]);
  useEffect(() => { if (!news) return; const t = setTimeout(() => setNews(null), 6000); return () => clearTimeout(t); }, [news]);
  // Uygulama simgesine basılı tutunca çıkan kısayollar.
  useEffect(() => { const f = (t: string) => { if (['kesfet', 'checkin', 'sohbet', 'profil'].includes(t)) { setTab(t as Tab); setStack([]); } }; (window as any).__semtdasTab = f; f(location.hash.slice(1)); }, []);

  const ctx = useMemo<Ctx | null>(() => me && ({ api, me, place, setMe, call, refreshPlace, toast, openVenue: (id) => setStack(push('mekan', id)), go: setTab, openCity: () => setStack(push('sehir')), openPerson: (id) => setStack(push('kisi', id)), tick, changed: () => { setTick((n) => n + 1); loadMatches(); },
    openChat: (id) => {
      const open = () => setStack((s) => push('sohbet', id)(s.filter((x) => x.k !== 'kisi')));
      if (known.current.has(id)) return open();
      // Yeni eşleşme listede henüz yok: önce liste gelir. Bu arada kişi başka yere geçtiyse sohbet kendiliğinden üste atlamaz.
      const from = where.current; loadMatches().then(() => where.current === from && open());
    } }), [api, me, place, call, refreshPlace, toast, loadMatches, tick]);
  const known = useRef(new Set<string>()); known.current = new Set((matches ?? []).map((m) => m.id));
  const where = useRef(''); where.current = tab + stack.map((x) => x.k + x.id).join();

  const checkin = me?.checkin && +new Date(me.checkin.expires_at) > now ? me.checkin : null;
  const unread = (matches ?? []).reduce((n, m) => n + m.unread, 0) + (status?.mentions ?? 0); const pop = () => setStack((s) => s.slice(0, -1));
  let body: React.ReactNode;

  if (!inside) body = <Auth api={api} onIn={() => setInside(true)} />;
  else if (!me || !ctx) body = boot ? <div className="bos tam"><h2>Açılamadı</h2><p>{boot}</p><Button onClick={loadMe}>Yeniden dene</Button><Button kind="duz" onClick={() => api.signOut()}>Çıkış yap</Button></div> : <Loading />;
  else if ((me.min_app ?? 0) > about().code) body = <UpdateScreen />;
  else if (me.banned) body = <AppCtx.Provider value={ctx}><Banned /></AppCtx.Provider>;
  else if (!me.profile) body = <ProfileForm api={api} me={me} onSaved={setMe} onCancel={() => api.signOut()} />;
  // Bütün fotoğrafları kaldırılmış ya da hesabı yeniden açılmış kişi önce fotoğraf ekler.
  else if (!me.profile.photos.length) body = <div className="kaydir ic"><h1 className="yeni-foto">Yeni bir fotoğraf ekle</h1><p className="metin">Profilinde fotoğraf kalmadı. Devam etmek için en az bir tane ekle.</p><ProfileForm api={api} me={me} onSaved={setMe} /></div>;
  else if (!ready) body = (
    <div className="izin"><Plate title="Konum izni" sub="Uygulama yalnızca bulunduğun şehirde çalışır" />
      <div className="ic"><p className="metin"><b>Neden gerekli?</b> Hangi şehirde ve mahallede olduğunu bulmak, check-in sırasında gerçekten orada olduğunu doğrulamak için.</p>
        <p className="metin"><b>Ne zaman alınır?</b> Yalnızca uygulama açıkken. Kapalıyken konumun izlenmez.</p>
        <p className="metin"><b>Kim görür?</b> Tam konumunu kimse görmez. Diğer kişiler “aynı mahallede” ya da “2-5 km uzakta” gibi yaklaşık bilgi görür.</p>
        <Button onClick={() => { try { localStorage.setItem(ASKED, '1'); } catch { /* özel mod */ } setReady(true); }}>Konumu aç</Button><Button kind="duz" onClick={() => api.signOut()}>Çıkış yap</Button></div></div>);
  else if (account && !active) body = <AppCtx.Provider value={ctx}><Page title="Hesabım" onBack={() => setAccount(false)}><MeScreen /></Page></AppCtx.Provider>;
  else if (problem) body = (
    <div className="kilitli"><div className="kilit"><Icon n="kilit" size={56} /></div><h1>Konumun doğrulanamadı</h1><p>{textFor(problem)}</p>
      <Button onClick={() => { setProblem(''); setPlace(null); refreshPlace(); }}>Yeniden dene</Button>
      {problem === 'denied_forever' && <Button kind="ikincil" onClick={() => openSettings('app')}>Uygulama izinlerini aç</Button>}{problem === 'low_accuracy' && <Button kind="ikincil" onClick={() => openSettings('app')}>Kesin konum iznini aç</Button>}
      {problem === 'off' && <Button kind="ikincil" onClick={() => openSettings('location')}>Konum ayarını aç</Button>}<Button kind="duz" onClick={() => setAccount(true)}>Hesabım</Button></div>);
  else if (!place) body = <div className="bos tam"><span className="donen buyuk" role="status" aria-label="Yükleniyor" /><p>Konumun doğrulanıyor</p></div>;
  else if (!place.in_city) body = (
    <div className="kilitli"><div className="kilit"><Icon n="kilit" size={56} /></div><h1>Burada Semtdaş yok</h1><p>Uygulama yalnızca açık olduğu şehirlerin içinde çalışır. Şehre döndüğünde her şey yerinde olacak.</p>
      <Button onClick={() => { setPlace(null); refreshPlace(); }}>Konumumu yenile</Button><AppCtx.Provider value={ctx}><CityWish /></AppCtx.Provider><Button kind="duz" onClick={() => setAccount(true)}>Hesabım</Button></div>);
  else body = (
    <AppCtx.Provider value={ctx}>
      {checkin ? <Plate active title={checkin.name} onOpen={() => setStack(checkin.venue_id ? push('mekan', checkin.venue_id) : push('mahalle'))} sub={<>{left(checkin.expires_at, now)} kaldı</>}><button type="button" className="ayril" onClick={() => setLeaving(true)}>Ayrıl</button></Plate>
        : <Plate title={place.neighborhood ?? place.city ?? ''} sub={[place.district, place.city].filter(Boolean).join(', ')} onOpen={place.neighborhood ? () => setStack(push('mahalle')) : undefined} />}
      <main>{tab === 'kesfet' && <Discover />}{tab === 'checkin' && <Places />}{tab === 'sohbet' && <Matches list={matches} status={status} />}{tab === 'profil' && <MeScreen />}</main>
      <nav aria-label="Ana menü">{([['kesfet', 'Keşfet'], ['checkin', 'Check-in'], ['sohbet', 'Sohbetler'], ['profil', 'Profil']] as [Tab, string][]).map(([k, t]) => (
        <button type="button" key={k} aria-current={tab === k ? 'page' : undefined} onClick={() => setTab(k)}><Icon n={k} fill={false} />{t}{k === 'sohbet' && unread > 0 && <span className="rozet" aria-label={`${unread} okunmamış`}>{unread}</span>}</button>))}</nav>
      {stack.map(({ k, id }) => {
        if (k === 'mekan') return <VenuePage key={k + id} id={id} onBack={pop} />;
        if (k === 'kisi') return <PersonPage key={k + id} id={id} onBack={pop} />;
        if (k === 'mahalle') return <HoodPage key={k} onBack={pop} />;
        if (k === 'sehir') return <CityChat key={k} matches={matches ?? []} onSeen={loadStatus} onBack={() => { pop(); loadStatus(); }} />;
        const m = matches?.find((x) => x.id === id);
        return m && <Chat key={k + id} match={m} onBack={() => setStack((s) => s.filter((x) => !(x.k === 'sohbet' && x.id === id)))} onChange={loadMatches} />;
      })}
      {!!me.notices?.length && <NoticeSheet list={me.notices} onSeen={() => setMe({ ...me, notices: [] })} />}
      {leaving && <Confirm title="Check-in bitsin mi?" text="Aynı yerdekiler seni artık önde görmez. İstersen yeniden check-in yapabilirsin." action="Check-in’i bitir" onClose={() => setLeaving(false)}
        onYes={async () => { try { setMe(await call<Me>('check_out')); } catch (e) { toast(textOf(e)); } setLeaving(false); }} />}
    </AppCtx.Provider>);

  return <div className="app">{!up && inside && <p className="cevrimdisi" role="status">Bağlantı yok. Gelince kendiliğinden yenilenir.</p>}<div className="govde">{news && active && <button type="button" className={'haber' + (stack.length ? ' altta' : '')} onClick={() => { ctx?.openChat(news.id); setNews(null); }}><img src={api.photoUrl(news.photo ?? '', true)} alt="" /><span className="orta"><b>{news.name}</b><small>{news.text}</small></span></button>}{api.demo && inside && <DemoBar onMove={() => refreshPlace()} />}{body}<div className="bildirim" role="status">{note && <span>{note}</span>}</div></div></div>;
}

function DemoBar({ onMove }: { onMove(): void }) {
  const [s, set] = useState(getSpot());
  return <label className="demo">Deneme modu, konumun:<select value={s} onChange={(e) => { const v = e.target.value as typeof s; set(v); setSpot(v); onMove(); }}>{Object.entries(SPOTS).map(([k, v]) => <option key={k} value={k}>{v.label}</option>)}</select></label>;
}
export { AppError };
