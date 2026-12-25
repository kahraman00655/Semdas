// Görünüm tercihi yalnızca bu telefonda saklanır.
export type Mode = 'sistem' | 'acik' | 'koyu';
export const PLATES: Record<string, [string, string]> = { lacivert: ['Lacivert', '#14327f'], yesil: ['Yeşil', '#0f5b3c'], bordo: ['Bordo', '#7a1c2e'], mor: ['Mor', '#4a2a7a'], antrasit: ['Antrasit', '#2b303a'] };
const KEY = 'semtdas.gorunum'; const bridge = (window as any).SemtdasNative; const media = matchMedia('(prefers-color-scheme: dark)');
let night: boolean = bridge?.isNight ? bridge.isNight() : media.matches;
export let look: { mode: Mode; plate: string } = { mode: 'sistem', plate: 'lacivert' };
try { look = { ...look, ...JSON.parse(localStorage.getItem(KEY) || '{}') }; } catch { /* varsayılan */ }
export const isDark = () => (look.mode === 'sistem' ? night : look.mode === 'koyu');
function apply() { const r = document.documentElement; r.dataset.tema = isDark() ? 'koyu' : 'acik'; r.dataset.tabela = look.plate in PLATES ? look.plate : 'lacivert'; }
export function setLook(next: Partial<typeof look>) { look = { ...look, ...next }; try { localStorage.setItem(KEY, JSON.stringify(look)); } catch { /* özel mod */ } apply(); }
(window as any).__semtdasNight = (on: boolean) => { night = on; apply(); };
if (!bridge?.isNight) media.addEventListener('change', (e) => { night = e.matches; apply(); });
apply();
