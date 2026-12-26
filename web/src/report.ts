// Uygulamanın kendi hataları: yazdıkların değil, yalnızca hatanın adı ve koddaki yeri gönderilir.
import { AppError } from './errors';
let send: ((text: string) => void) | null = null; const waiting: string[] = [], had = new Set<string>();
export function logError(e: unknown) {
  if (e instanceof AppError || had.size >= 5) return;
  const x = e as Error | undefined, where = (x?.stack ?? '').split('\n').filter((l) => /:\d+:\d+/.test(l)).slice(0, 2).map((l) => l.replace(/https?:\/\/[^\s)]*\//g, '').trim()).join(' < ');
  const text = `${x?.name ?? 'Hata'}: ${String(x?.message ?? e).slice(0, 200)} ${where}`.slice(0, 500);
  if (had.has(text)) return; had.add(text); send ? send(text) : waiting.push(text);
}
export const reportTo = (f: typeof send) => { send = f; if (f) waiting.splice(0).forEach(f); };
addEventListener('error', (e) => { if ((e as ErrorEvent).error) logError((e as ErrorEvent).error); });
addEventListener('unhandledrejection', (e) => logError(e.reason));
