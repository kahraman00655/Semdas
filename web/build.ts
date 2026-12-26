// web/ arayüzünü derleyip Android projesinin içine koyar.  Çalıştır: cd web && bun install && bun run build
import { cpSync, mkdirSync, readFileSync, rmSync } from 'node:fs';
const out = new URL('../app/src/main/assets/www/', import.meta.url).pathname, here = new URL('.', import.meta.url).pathname;
rmSync(out, { recursive: true, force: true }); mkdirSync(out, { recursive: true });
const r = await Bun.build({ entrypoints: [here + 'src/main.tsx'], target: 'browser', format: 'iife', minify: true, define: { 'process.env.NODE_ENV': '"production"' } });
if (!r.success) { console.error(...r.logs); process.exit(1); }
await Bun.write(out + 'app.js', r.outputs[0]!);
cpSync(here + 'public', out, { recursive: true });
for (const f of ['gizlilik', 'kosullar', 'cocuk-guvenligi']) cpSync(`${here}../docs/${f}.html`, `${out}yasal/${f}.html`);
cpSync(here + '../docs/yasal.css', out + 'yasal/yasal.css');
// "Telif ve lisanslar" sayfası: uygulamaya giren her parçanın lisans metni (lisanslar bunu şart koşar).
const licence = (f: string) => readFileSync(here + f, 'utf8').replace(/&/g, '&amp;').replace(/</g, '&lt;').trim();
const PARTS: [string, string][] = [
  ['Anton (yazı tipi)', 'public/fonts/OFL-Anton.txt'], ['Fira Sans (yazı tipi)', 'public/fonts/OFL-FiraSans.txt'],
  ['React, React DOM, Scheduler', 'lisans/react-mit.txt'],
  ['AndroidX, Kotlin, Kotlin Coroutines, JetBrains Annotations, Guava ListenableFuture, JSpecify', 'lisans/apache-2.0.txt'], ['Chromium WebView arayüzü (AndroidX WebKit içinde)', 'lisans/chromium-bsd.txt'],
];
await Bun.write(out + 'yasal/lisanslar.html', readFileSync(here + 'lisans/sayfa.html', 'utf8').replace('{{LISANSLAR}}', () => PARTS.map(([name, f]) => `<details><summary>${name}</summary><pre>${licence(f)}</pre></details>`).join('\n')));
console.log('Arayüz derlendi:', Math.round(r.outputs[0]!.size / 1024), 'KB');
