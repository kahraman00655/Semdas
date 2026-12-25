// web/ arayüzünü derleyip Android projesinin içine koyar.  Çalıştır: cd web && bun install && bun run build
import { cpSync, mkdirSync, rmSync } from 'node:fs';
const out = new URL('../app/src/main/assets/www/', import.meta.url).pathname, here = new URL('.', import.meta.url).pathname;
rmSync(out, { recursive: true, force: true }); mkdirSync(out, { recursive: true });
const r = await Bun.build({ entrypoints: [here + 'src/main.tsx'], target: 'browser', format: 'iife', minify: true, define: { 'process.env.NODE_ENV': '"production"' } });
if (!r.success) { console.error(...r.logs); process.exit(1); }
await Bun.write(out + 'app.js', r.outputs[0]!);
cpSync(here + 'public', out, { recursive: true });
for (const f of ['gizlilik', 'kosullar', 'cocuk-guvenligi']) cpSync(`${here}../docs/${f}.html`, `${out}yasal/${f}.html`);
cpSync(here + '../docs/yasal.css', out + 'yasal/yasal.css');
console.log('Arayüz derlendi:', Math.round(r.outputs[0]!.size / 1024), 'KB');
