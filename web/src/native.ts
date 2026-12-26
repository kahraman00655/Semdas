// Telefonla konuşan katman: Android'de yerel konum servisi, tarayıcıda navigator.geolocation.
import { useEffect, useRef, useState } from 'react';
import { AppError } from './errors';
import type { Backend, Fix } from './types';

type Bridge = { locate(id: string): void; openAppSettings(): void; openLocationSettings(): void; bars(darkStatus: boolean, darkNav: boolean): void;
  share?(text: string): void; buzz?(kind: string): void; saveFile?(name: string, text: string): void; calendar?(title: string, place: string, start: string): void;
  about?(): string; noticeState?(): NoticeState; noticeOn?(url: string, key: string, token: string): void; noticeOff?(): void; noticeTest?(): void; openNoticeSettings?(): void };
/** yok: bu telefon ya da tarayıcı desteklemiyor. engelli: kişi açmış ama telefon ayarları kapatıyor. */
export type NoticeState = 'yok' | 'kapali' | 'acik' | 'engelli';
const bridge: Bridge | undefined = (window as any).SemtdasNative;
export const isAndroid = !!bridge;

const waiting = new Map<string, (r: any) => void>();
(window as any).__semtdasLocation = (r: any) => { waiting.get(r.id)?.(r); waiting.delete(r.id); };

let demoSpot: (() => { lat: number; lon: number }) | null = null;
export const useDemoLocation = (f: () => { lat: number; lon: number }) => { demoSpot = f; };

export async function locate(): Promise<Fix> {
  if (demoSpot) { const s = demoSpot(); return { p_lat: s.lat, p_lon: s.lon, p_accuracy: 12, p_mocked: false }; }
  if (bridge) {
    const id = Math.random().toString(36).slice(2);
    const r = await new Promise<any>((ok) => {
      waiting.set(id, ok);
      setTimeout(() => { if (waiting.delete(id)) ok({ error: 'timeout' }); }, 90000); // izin penceresi açık kalabilir
      bridge.locate(id);
    });
    if (r.error) throw new AppError(r.error);
    return { p_lat: r.lat, p_lon: r.lon, p_accuracy: r.accuracy, p_mocked: !!r.mocked };
  }
  return new Promise((ok, no) => navigator.geolocation.getCurrentPosition(
    (p) => ok({ p_lat: p.coords.latitude, p_lon: p.coords.longitude, p_accuracy: p.coords.accuracy, p_mocked: false }),
    (e) => no(new AppError(e.code === 1 ? 'denied_forever' : e.code === 3 ? 'timeout' : 'off')),
    { enableHighAccuracy: true, timeout: 15000, maximumAge: 0 }));
}
export const openSettings = (what: 'app' | 'location') => (what === 'app' ? bridge?.openAppSettings() : bridge?.openLocationSettings());

/** Telefonun paylaş menüsü; tarayıcıda yoksa metni kopyalar. */
export async function share(text: string): Promise<'shared' | 'copied' | 'failed'> {
  if (bridge?.share) { bridge.share(text); return 'shared'; }
  try { if (navigator.share) { await navigator.share({ text }); return 'shared'; } } catch (e: any) { if (e?.name === 'AbortError') return 'shared'; }
  try { await navigator.clipboard.writeText(text); return 'copied'; } catch { return 'failed'; }
}
/** Yol tarifi: telefonda harita uygulamasını kişi seçer, tarayıcıda Google Haritalar açılır. Yalnızca mekânın yeri gönderilir. */
export const directions = (v: { lat: number; lon: number }, name: string) => (bridge ? `geo:${v.lat},${v.lon}?q=${v.lat},${v.lon}(${encodeURIComponent(name)})` : `https://www.google.com/maps/dir/?api=1&destination=${v.lat},${v.lon}`);
export const addToCalendar = bridge?.calendar ? (title: string, place: string, start: string) => bridge.calendar!(title, place, String(+new Date(start))) : null;
/** Kısa dokunsal geri bildirim. Telefonun "dokunma titreşimi" ayarı kapalıysa titremez. */
export const buzz = (kind: 'tik' | 'onay' | 'kutla') => bridge?.buzz?.(kind);
export async function saveFile(name: string, text: string): Promise<'saved' | 'copied' | 'failed'> {
  if (bridge?.saveFile) { bridge.saveFile(name, text); return 'saved'; }
  try { await navigator.clipboard.writeText(text); return 'copied'; } catch { return 'failed'; }
}

/** Sürüm ve telefon bilgisi. Tarayıcıda sürüm sınırı uygulanmaz. */
export const about = () => { let x: any = {}; try { x = JSON.parse(bridge?.about?.() ?? '{}'); } catch { /* eski sürüm */ } return { code: (x.code as number) ?? Infinity, version: (x.version as string) ?? '', line: x.device ? `sürüm ${x.version}, ${x.device}` : 'tarayıcı önizlemesi' }; };

// Uygulama kapalıyken bildirim: sorguyu telefon yapar (NoticeJob.java), arayüz yalnızca açar ve kapatır.
let notice: NoticeState = bridge?.noticeState?.() ?? 'yok'; const NOTICE = 'semtdas:bildirim';
(window as any).__semtdasNotice = (s: NoticeState) => { notice = s; dispatchEvent(new Event(NOTICE)); };
export function useNotice() { const [s, set] = useState(notice); useEffect(() => { const f = () => set(notice); f(); addEventListener(NOTICE, f); return () => removeEventListener(NOTICE, f); }, []); return s; }
export const bridgeNotice = {
  async on(api: Backend) { const k = await api.noticeOn(); bridge?.noticeOn?.(k.url, k.key, k.token); },
  off: () => bridge?.noticeOff?.(), test: () => bridge?.noticeTest?.(), settings: () => bridge?.openNoticeSettings?.(),
};
addEventListener('semtdas:out', () => bridge?.noticeOff?.());

// Android geri tuşu: en üstte açık olan şeyi kapatır. Hiçbir şey açık değilse uygulamadan çıkılır.
const backStack: (() => void)[] = [];
(window as any).__semtdasBack = () => { const top = backStack.at(-1); top?.(); return top ? '1' : '0'; };
export function useBack(handler: () => void) {
  const ref = useRef(handler); ref.current = handler;
  useEffect(() => {
    const f = () => ref.current();
    backStack.push(f);
    return () => { backStack.splice(backStack.indexOf(f), 1); };
  }, []);
}
// Durum çubuğu simgeleri: lacivert tabelanın üstünde açık, sarı tabelada ve beyaz sayfada koyu.
if (bridge) {
  let was = '';
  new MutationObserver(() => {
    const night = document.documentElement.dataset.tema === 'koyu', page = !!document.querySelector('.sayfa');
    const dark = night ? !page && !document.querySelector('.demo') && !!document.querySelector('.tabela.aktif') : page || !document.querySelector('.tabela:not(.aktif), .karsilama, .demo');
    if (document.querySelector('.cevrimdisi')) { if (was !== 'yok') { was = 'yok'; bridge.bars(false, !night); } return; }
    const nav = !night && !document.querySelector('.karsilama');
    if (was !== `${dark}${nav}`) { was = `${dark}${nav}`; bridge.bars(dark, nav); }
  }).observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['data-tema'] });
}
if (!isAndroid) addEventListener('keydown', (e) => { if (e.key === 'Escape') backStack.at(-1)?.(); });
