import { BACK } from './net';
import React, { createContext, useContext, useEffect, useRef, useState } from 'react';
import { useBack } from './native';
import type { Backend, Me, Place } from './types';

export type Ctx = {
  api: Backend; me: Me; place: Place | null; setMe(m: Me): void;
  /** Sunucu çağrısı; konum bayatladıysa tazeleyip bir kez daha dener. */
  call<T = any>(fn: string, args?: Record<string, unknown>): Promise<T>;
  refreshPlace(silent?: boolean): Promise<void>;
  toast(text: string): void;
  openChat(matchId: string): void; openCity(): void; openPerson(id: string): void;
  /** Beğeni, engel ya da eşleşme değişti: açık listeler kendini yeniler. */
  changed(): void; tick: number; openVenue(id: string): void; go(tab: Tab): void;
};
export type Tab = 'kesfet' | 'checkin' | 'sohbet' | 'profil';
export const AppCtx = createContext<Ctx>(null as any);
export const useApp = () => useContext(AppCtx);

const PATHS: Record<string, React.ReactNode> = {
  kesfet: <><rect x="4" y="6" width="12" height="15" rx="2" /><path d="M9 3h9a2 2 0 0 1 2 2v12" /></>,
  checkin: <><path d="M12 21s7-6.2 7-11.5A7 7 0 0 0 5 9.5C5 14.8 12 21 12 21z" /><circle cx="12" cy="9.5" r="2.5" /></>,
  sohbet: <path d="M4 5h16v11H11l-5 4v-4H4z" />,
  profil: <><circle cx="12" cy="8" r="4" /><path d="M4 21c.8-4.5 4-6.5 8-6.500s7.2 2 8 6.5" /></>,
  kalp: <path d="M12 20S4 15 4 9.200A4.2 4.2 0 0 1 12 7.4 4.2 4.2 0 0 1 20 9.200C20 15 12 20 12 20z" />,
  carpi: <path d="M6 6l12 12M18 6L6 18" />,
  geri: <path d="M14.5 5L7.5 12l7 7" />,
  ileri: <path d="M9.5 5l7 7-7 7" />,
  nokta: <><circle cx="5" cy="12" r="1.3" /><circle cx="12" cy="12" r="1.3" /><circle cx="19" cy="12" r="1.3" /></>,
  arti: <path d="M12 5v14M5 12h14" />,
  ara: <><circle cx="10.5" cy="10.5" r="6" /><path d="M15 15l5 5" /></>,
  ayar: <path d="M4 7h9M19 7h1M4 17h1M11 17h9M16 4.5v5M8 14.5v5" />,
  'geri-al': <path d="M9 7H15a5 5 0 0 1 0 10H7M9 7l3.5-3.5M9 7l3.5 3.5" />,
  sehir: <path d="M3 21h18M5 21V9l5-3v15M10 21V11h9v10M13 14.5h3M13 18h3" />,
  kamera: <><path d="M4 7h4l1.5-2.5h5L16 7h4v12H4z" /><circle cx="12" cy="13" r="3.5" /></>,
  gonder: <path d="M4 12l16-7-5 15-3-6z" />,
  not: <path d="M4 20l1-4.5L16.5 4l3.500 3.5L8.500 19z" />,
  takvim: <><rect x="4" y="5.5" width="16" height="15" rx="2" /><path d="M4 10h16M8.500 3v4M15.500 3v4" /></>,
  onay: <path d="M5 12.500l4.500 4.500L19 7" />,
  soru: <><path d="M4 5h16v11H11l-5 4v-4H4z" /><path d="M10 8.800a2 2 0 1 1 2.700 1.900c-.5.2-.7.5-.7 1" /></>,
  yol: <path d="M12 3l9 9-9 9-9-9zM9 14v-3h5M12.500 9l2 2-2 2" />,
  yer: <path d="M6 4h12v17l-6-4.500L6 21z" />,
  'tur-kafe': <path d="M5 9h11v6a4 4 0 0 1-4 4H9a4 4 0 0 1-4-4zM16 10.500h1.500a2.500 2.500 0 0 1 0 5H16M8.500 3v2.500M12.500 3v2.500" />,
  'tur-restoran': <path d="M7 3v7M4.500 3v4.500a2.500 2.500 0 0 0 5 0V3M7 10v11M17 21v-7M17 14c-2.500 0-3-3-3-5.500S15.500 3 17 3z" />,
  'tur-bar': <path d="M5 4h14l-7 8zM12 12v8M8.500 20.500h7M15 8l3.500-5" />,
  'tur-park': <path d="M12 3l5 7h-3l4 6H6l4-6H7zM12 16v5" />,
  'tur-spor': <path d="M3 10v4M6 7.500v9M18 7.500v9M21 10v4M6 12h12" />,
  'tur-kultur': <path d="M4 5h16v3.500a2 2 0 0 0 0 4V16H4v-3.500a2 2 0 0 0 0-4zM14 5v2M14 9.500v2M14 14v2" />,
  'tur-alisveris': <path d="M5 8h14l-1 12H6zM9 10V7a3 3 0 0 1 6 0v3" />,
  'tur-diger': <><path d="M4 7h16v7H4zM8 14v7M16 14v7" /></>,
  kilit: <><rect x="5" y="11" width="14" height="9" rx="1.5" /><path d="M8 11V8a4 4 0 0 1 8 0v3" /></>,
};
export const Icon = ({ n, size = 24, fill }: { n: string; size?: number; fill?: boolean }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill={fill ? 'currentColor' : 'none'} stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">{PATHS[n]}</svg>
);
export const Star = ({ on, size = 16 }: { on: boolean; size?: number }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" className={on ? 'yildiz dolu' : 'yildiz'} aria-hidden="true"><path d="M12 2.500l2.9 6.2 6.7.8-5 4.6 1.4 6.7-6-3.4-6 3.4 1.4-6.7-5-4.6 6.7-.8z" /></svg>
);
export const upper = (s: string) => s.toLocaleUpperCase('tr');

/** Sokak tabelası: uygulamanın üst kısmı, bulunduğun yeri gösteren emaye bir tabeladır. */
export function Plate({ title, sub, active, children, onOpen }: { title: string; sub?: React.ReactNode; active?: boolean; children?: React.ReactNode; onOpen?(): void }) {
  const long = title.length > 16 ? ' uzun' : '';
  return (
    <header className={'tabela' + (active ? ' aktif' : '')} key={active ? 'a' : 'p'}>
      <div className="tabela-ic">
        <i /><i /><i /><i />
        <div className="tabela-yazi"><h1 className={'plaka' + long}>{upper(title)}</h1>{sub && <p>{sub}</p>}</div>
        {onOpen && <button type="button" className={'tabela-ac' + (active ? ' ortulu' : '')} aria-label={active ? `Sayfasını aç: ${title}` : `${title}: mahalle sayfası`} onClick={onOpen}>{!active && <Icon n="ileri" />}</button>}
        {children}
      </div>
    </header>
  );
}

export function Button({ busy, kind = 'ana', children, ...p }: { busy?: boolean; kind?: 'ana' | 'ikincil' | 'kirmizi' | 'sari' | 'duz' } & React.ButtonHTMLAttributes<HTMLButtonElement>) {
  // Beklerken "disabled" yapılmaz: odak kaybolurdu. Basış yok sayılır, adı ekran okuyucuda kalır.
  const click = (e: React.MouseEvent<HTMLButtonElement>) => { if (busy) { e.preventDefault(); e.stopPropagation(); } else p.onClick?.(e); };
  return <button type="button" {...p} onClick={click} aria-disabled={busy || undefined} aria-busy={busy} className={`dugme ${kind} ${p.className ?? ''}`}>{busy ? <><span className="donen" aria-hidden="true" /><span className="gizli-yazi">{children}</span></> : children}</button>;
}

// Üst üste açılan sayfa ve çekmeceler. Yalnızca en üstteki kullanılabilir; altındakiler ekran okuyucuya ve
// klavyeye kapanır (inert). Açılınca odak içeri girer, kapanınca açan düğmeye döner.
const layers: HTMLElement[] = [], heads: (HTMLElement | null)[] = []; let shut: HTMLElement[] = [];
const ALWAYS = '.bildirim,.haber,.cevrimdisi';
function settle() {
  shut.forEach((e) => { e.inert = false; }); shut = [];
  for (let n = layers.at(-1); n?.parentElement && !n.classList.contains('app'); n = n.parentElement)
    for (const s of n.parentElement.children as any as HTMLElement[]) if (s !== n && !s.inert && !s.matches(ALWAYS)) { s.inert = true; shut.push(s); }
}
// Basılan düğme ekrandan kalkarsa odak boşlukta kalmasın, katmanın başına gelsin.
let last: Element | null = null;
addEventListener('focusin', (e) => { last = e.target as Element; });
addEventListener('focusout', () => setTimeout(() => { if (last?.isConnected && document.activeElement !== last) last = null; }));
new MutationObserver(() => { if (last && !last.isConnected && layers.length && document.activeElement === document.body) { last = null; heads.at(-1)?.focus({ preventScroll: true }); } }).observe(document.documentElement, { childList: true, subtree: true });

function useLayer(layer: React.RefObject<HTMLElement | null>, first: React.RefObject<HTMLElement | null>) {
  useEffect(() => {
    const was = document.activeElement as HTMLElement | null, me = layer.current!;
    layers.push(me); heads.push(first.current); settle(); first.current?.focus({ preventScroll: true });
    return () => { const i = layers.indexOf(me); layers.splice(i, 1); heads.splice(i, 1); settle(); (was?.isConnected ? was : heads.at(-1))?.focus({ preventScroll: true }); };
  }, []);
}

export function Sheet({ title, onClose, children }: { title: string; onClose(): void; children: React.ReactNode }) {
  useBack(onClose);
  const ref = useRef<HTMLDivElement>(null), layer = useRef<HTMLDivElement>(null); useLayer(layer, ref);
  return (
    <div className="perde" ref={layer} onClick={(e) => e.target === e.currentTarget && onClose()}>
      <div className="cekmece" role="dialog" aria-modal="true" aria-label={title} tabIndex={-1} ref={ref}>
        <div className="cekmece-ust"><h2>{title}</h2><button type="button" className="ikon" onClick={onClose} aria-label="Kapat"><Icon n="carpi" /></button></div>
        {children}
      </div>
    </div>
  );
}

export function Page({ title, onBack, right, children, foot, photo, onTitle }: { title: string; onBack(): void; right?: React.ReactNode; children: React.ReactNode; foot?: React.ReactNode; photo?: string; onTitle?(): void }) {
  useBack(onBack);
  const layer = useRef<HTMLElement>(null), head = useRef<HTMLHeadingElement>(null); useLayer(layer, head);
  return (
    <section className="sayfa" aria-label={title} ref={layer}>
      <div className="sayfa-ust"><button type="button" className="ikon" onClick={onBack} aria-label="Geri"><Icon n="geri" /></button>{onTitle ? <h2 tabIndex={-1} ref={head}><button type="button" className="baslik-kisi" onClick={onTitle} aria-label={`${title}, profilini gör`}>{photo && <img src={photo} alt="" />}{title}</button></h2> : <h2 tabIndex={-1} ref={head}>{title}</h2>}{right ?? <span className="ikon" />}</div>
      <div className={'kaydir' + (foot ? '' : ' dipte')}>{children}</div>
      {foot && <div className="sayfa-alt">{foot}</div>}
    </section>
  );
}

export function Empty({ title, text, children }: { title: string; text: string; children?: React.ReactNode }) {
  return <div className="bos"><h2>{title}</h2><p>{text}</p>{children}</div>;
}
export const Failed = ({ text, onRetry }: { text: string; onRetry(): void }) => <Empty title="Yüklenemedi" text={text}><Button kind="ikincil" onClick={onRetry}>Yeniden dene</Button></Empty>;
export const Loading = () => <div className="bos"><span className="donen buyuk" role="status" aria-label="Yükleniyor" /></div>;

export function Confirm({ title, text, action, onYes, onClose }: { title: string; text: string; action: string; onYes(): Promise<void>; onClose(): void }) {
  const [busy, setBusy] = useState(false);
  return (
    <Sheet title={title} onClose={onClose}><p className="metin">{text}</p>
      <Button kind="kirmizi" busy={busy} onClick={async () => { setBusy(true); await onYes(); setBusy(false); }}>{action}</Button>
      <Button kind="duz" onClick={onClose}>Vazgeç</Button></Sheet>
  );
}

const REASONS: [string, string][] = [['taciz', 'Taciz ya da tehdit'], ['cinsel', 'Cinsel içerik'], ['yas', '18 yaşından küçük görünüyor'], ['sahte', 'Sahte profil ya da dolandırıcılık'], ['nefret', 'Nefret söylemi'], ['spam', 'Reklam ya da spam'], ['telif', 'İzinsiz fotoğraf ya da telif'], ['diger', 'Başka bir sorun']];
export const reasonText = (r: string) => REASONS.find((x) => x[0] === r)?.[1] ?? r;
export function ReportSheet({ kind, target, onClose }: { kind: string; target: string; onClose(): void }) {
  const { call, toast } = useApp();
  const [reason, setReason] = useState(''); const [details, setDetails] = useState(''); const [busy, setBusy] = useState(false);
  return (
    <Sheet title="Şikayet et" onClose={onClose}>
      <fieldset className="secenek">{REASONS.map(([k, t]) => <label key={k}><input type="radio" name="sebep" checked={reason === k} onChange={() => setReason(k)} />{t}</label>)}</fieldset>
      <label className="alan">Eklemek istediğin bir şey (isteğe bağlı)<textarea rows={3} maxLength={500} value={details} onChange={(e) => setDetails(e.target.value)} /></label>
      <p className="ipucu">Şikayetin karşı tarafa gösterilmez. Acil bir tehlike varsa 112’yi ara.</p>
      <Button kind="kirmizi" disabled={!reason} busy={busy} onClick={async () => {
        setBusy(true);
        try { await call('report', { p_kind: kind, p_target: target, p_reason: reason, p_details: details }); toast('Şikayetin alındı. İnceleyeceğiz.'); onClose(); }
        catch (e: any) { toast(e.message); setBusy(false); }
      }}>Şikayet et</Button>
    </Sheet>
  );
}

export function useLoad<T>(load: () => Promise<T>, deps: unknown[]) {
  const { toast } = useApp();
  const [data, setData] = useState<T | null>(null); const [failed, setFailed] = useState('');
  const fn = useRef(load); fn.current = load; const has = useRef(false); has.current = data !== null;
  // Ekranda veri varken hata kısa bildirimle söylenir; hiç veri yoksa ekran "Yeniden dene" gösterir.
  const fail = (e: any) => (has.current ? toast(e.message) : setFailed(e.message));
  const run = async () => { setFailed(''); try { setData(await fn.current()); } catch (e) { fail(e); } };
  useEffect(() => {
    let on = true; setFailed('');
    fn.current().then((d) => on && setData(d), (e) => on && fail(e));
    return () => { on = false; };
  }, deps);
  // Bağlantı gelince "Yeniden dene"ye basmadan dolsun.
  useEffect(() => { if (!failed) return; addEventListener(BACK, run); return () => removeEventListener(BACK, run); }, [failed]);
  return [data, run, setData, failed] as const;
}
export function useNow(ms: number) { const [, f] = useState(0); useEffect(() => { const t = setInterval(() => f((n) => n + 1), ms); return () => clearInterval(t); }, [ms]); return Date.now(); }
export const left = (iso: string, now: number) => { const m = Math.max(0, Math.ceil((+new Date(iso) - now) / 60000)); return m >= 60 ? `${Math.floor(m / 60)} sa${m % 60 ? ` ${m % 60} dk` : ''}` : `${m} dk`; };
export const dist = (m: number) => (m < 1000 ? `${Math.max(10, Math.round(m / 10) * 10)} m` : `${(m / 1000).toLocaleString('tr-TR', { maximumFractionDigits: 1 })} km`);
