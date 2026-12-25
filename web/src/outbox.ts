// Gönderilmekte olan ya da gönderilemeyen mesajlar. Sohbetten çıkınca da durur (uygulama açıkken),
// bağlantı gelince kendiliğinden gider. Her gönderimin numarası (nonce) olduğu için iki kez yazılmaz.
import { useEffect, useState } from 'react';
import { codeOf, textOf } from './errors';
import type { Message } from './types';

type Call = <T = any>(fn: string, args?: Record<string, unknown>) => Promise<T>;
export type Pending = { nonce: string; body: string; error?: string; offline?: boolean };
const box = new Map<string, Pending[]>(); const subs = new Set<(match: string, g?: Message) => void>();
const set = (match: string, f: (l: Pending[]) => Pending[], g?: Message) => { box.set(match, f(box.get(match) ?? [])); subs.forEach((s) => s(match, g)); };

export async function deliver(call: Call, match: string, x: Pending) {
  set(match, (l) => l.map((y) => (y.nonce === x.nonce ? { ...y, error: undefined, offline: false } : y)));
  try { const g = await call<Message>('send_message', { p_match: match, p_body: x.body, p_nonce: x.nonce }); set(match, (l) => l.filter((y) => y.nonce !== x.nonce), g); }
  catch (e) { const offline = codeOf(e) === 'offline'; set(match, (l) => l.map((y) => (y.nonce === x.nonce ? { ...y, offline, error: offline ? 'Bağlantı yok, gelince gönderilecek.' : textOf(e) } : y))); }
}
export function enqueue(call: Call, match: string, body: string) { const x = { nonce: crypto.randomUUID(), body }; set(match, (l) => [...l, x]); deliver(call, match, x); }
export const discard = (match: string, nonce: string) => set(match, (l) => l.filter((y) => y.nonce !== nonce));
/** Ağ yüzünden bekleyenleri yazıldıkları sırayla gönderir. */
export async function flush(call: Call) { for (const [match, l] of box) for (const x of l.filter((y) => y.offline)) await deliver(call, match, x); }
/** Hesaptan çıkınca başkasının hesabına kalmasın. */
export const forget = () => box.clear();
export function usePending(match: string, onSent: (g: Message) => void) {
  const [, redraw] = useState(0);
  useEffect(() => { const f = (id: string, g?: Message) => { if (id !== match) return; if (g) onSent(g); redraw((n) => n + 1); }; subs.add(f); return () => { subs.delete(f); }; }, [match]);
  return box.get(match) ?? [];
}
