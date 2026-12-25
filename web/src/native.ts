// Telefonla konuşan katman: Android'de yerel konum servisi, tarayıcıda navigator.geolocation.
import { useEffect, useRef } from 'react';
import { AppError } from './errors';
import type { Fix } from './types';

type Bridge = { locate(id: string): void; openAppSettings(): void; openLocationSettings(): void; bars(darkStatus: boolean, darkNav: boolean): void };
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
    const dark = !!document.querySelector('.sayfa') || !document.querySelector('.tabela:not(.aktif), .karsilama, .demo');
    const nav = !document.querySelector('.karsilama');
    if (was !== `${dark}${nav}`) { was = `${dark}${nav}`; bridge.bars(dark, nav); }
  }).observe(document.documentElement, { childList: true, subtree: true });
}
if (!isAndroid) addEventListener('keydown', (e) => { if (e.key === 'Escape') backStack.at(-1)?.(); });
