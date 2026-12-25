// Bağlantı durumu. Yalnızca telefona değil, sunucuya gerçekten ulaşılıp ulaşılamadığına bakar:
// son istek ağ yüzünden düştüyse "yok", bir istek yanıt alınca yeniden "var".
import { useSyncExternalStore } from 'react';

let up = true, shown = true, timer: any; const subs = new Set<() => void>();
const show = (v: boolean) => { if (shown !== v) { shown = v; subs.forEach((f) => f()); } };
export function mark(ok: boolean) {
  if (ok === up) return; up = ok; clearTimeout(timer);
  // Anlık kopmada şerit yanıp sönmesin; ama bekleyen işler yine de yeniden denensin.
  if (ok) { show(true); dispatchEvent(new Event(BACK)); } else timer = setTimeout(() => show(false), 800);
}
/** Bağlantı geri gelince yayılan olay. */
export const BACK = 'semtdas:baglandi';
export const useUp = () => useSyncExternalStore((f) => { subs.add(f); return () => subs.delete(f); }, () => shown);
