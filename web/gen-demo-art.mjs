// Demo kişileri ve mekânları için özgün düz çizimler üretir (gerçek kişi fotoğrafı kullanılmaz).
import { writeFileSync } from 'node:fs';
const svg = (w, h, body) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}">${body}</svg>`;
const windows = (c, f) => [0, 1, 2].flatMap((y) => [0, 1, 2].map((x) => `<g transform="translate(${50 + x * 185} ${40 + y * 210})"><rect width="130" height="165" fill="${f}"/><path d="M65 0v165M0 80h130" stroke="${c}" stroke-width="8"/><rect x="-10" y="165" width="150" height="14" fill="${c}"/></g>`)).join('');
const scenes = {
  apartman: (a, b, c) => `<rect width="600" height="800" fill="${a}"/>${windows(b, c)}`,
  tente: (a, b, c) => `<rect width="600" height="800" fill="${a}"/><rect y="230" width="600" height="570" fill="${c}"/>${[...Array(8)].map((_, i) => `<path d="M${i * 75} 110h75v120a37.5 37.5 0 0 1-75 0z" fill="${i % 2 ? '#fff' : b}"/>`).join('')}`,
  agac: (a, b, c) => `<rect width="600" height="800" fill="${a}"/><circle cx="470" cy="150" r="70" fill="${c}"/><circle cx="110" cy="260" r="190" fill="${b}"/><circle cx="300" cy="130" r="150" fill="${b}"/><rect x="85" y="300" width="50" height="500" fill="#6b4a32"/><rect y="640" width="600" height="160" fill="${b}"/>`,
  deniz: (a, b, c) => `<rect width="600" height="800" fill="${a}"/><circle cx="130" cy="190" r="80" fill="${c}"/><rect y="380" width="600" height="420" fill="${b}"/>${[430, 490, 560].map((y, i) => `<path d="M${i * 40 - 60} ${y}q40-24 80 0t80 0 80 0 80 0 80 0 80 0 80 0 80 0 80 0" fill="none" stroke="#fff" stroke-width="7" opacity=".55"/>`).join('')}`,
  raf: (a, b, c) => `<rect width="600" height="800" fill="${a}"/>${[170, 380, 590].map((y, r) => `<rect y="${y}" width="600" height="16" fill="${b}"/>${[...Array(11)].map((_, i) => { const h = 90 + ((i * 37 + r * 53) % 50); return `<rect x="${10 + i * 54}" y="${y - h}" width="${34 + ((i * 7 + r) % 14)}" height="${h}" fill="${[c, '#fff', b, '#e8a33d'][(i + r) % 4]}"/>`; }).join('')}`).join('')}`,
};
const hairBack = {
  uzun: (h) => `<path d="M170 330c-10-150 60-215 130-215s140 65 130 215c-4 80 24 190 10 270H160c-14-80 14-190 10-270z" fill="${h}"/>`,
  kut: (h) => `<path d="M178 330c-14-150 50-215 122-215s136 65 122 215c0 60 12 90 4 120H174c-8-30 4-60 4-120z" fill="${h}"/>`,
  topuz: (h) => `<circle cx="300" cy="105" r="62" fill="${h}"/>`,
  kivircik: (h) => [[190, 230], [180, 310], [205, 380], [410, 230], [420, 310], [395, 380], [240, 160], [300, 135], [360, 160]].map(([x, y]) => `<circle cx="${x}" cy="${y}" r="62" fill="${h}"/>`).join(''),
  kisa: () => '',
};
const hairFront = {
  uzun: (h) => `<path d="M196 300c0-110 50-150 112-150 66 0 96 46 96 150-30-50-60-74-96-92-22 44-62 72-112 92z" fill="${h}"/>`,
  kut: (h) => `<path d="M192 300c-4-100 40-152 108-152s112 52 108 152c-10-30-20-44-30-54H222c-10 10-20 24-30 54z" fill="${h}"/>`,
  topuz: (h) => `<path d="M194 292c-2-96 44-146 106-146s108 50 106 146c-22-56-60-82-106-82s-84 26-106 82z" fill="${h}"/>`,
  kivircik: (h) => `<path d="M196 270c0-80 46-122 104-122s104 42 104 122c-16-30-34-20-50-40-18 18-36 6-54 0-18 20-36 4-56 6-16 12-34 10-48 34z" fill="${h}"/>`,
  kisa: (h) => `<path d="M190 300c-16-110 34-168 114-168 84 0 124 60 106 168l-16-6c-2-40-14-62-34-76-50 18-94 16-132-4-14 22-20 44-22 80z" fill="${h}"/>`,
};
function person({ scene, colors, skin, shade, hair, style, top, beard, glasses, dress }) {
  return svg(600, 800, `${scenes[scene](...colors)}${hairBack[style](hair)}
<path d="M70 800c6-150 90-206 170-226h120c80 20 164 76 170 226z" fill="${top}"/>${dress ? `<path d="M240 574c10 60 110 60 120 0l26 8c-20 96-152 96-172 0z" fill="${dress}"/>` : ''}
<path d="M252 440h96v132c-10 46-86 46-96 0z" fill="${shade}"/>
<circle cx="194" cy="330" r="24" fill="${shade}"/><circle cx="406" cy="330" r="24" fill="${shade}"/>
<path d="M196 290c0-80 44-124 104-124s104 44 104 124v66c0 76-50 130-104 130s-104-54-104-130z" fill="${skin}"/>
${beard ? `<path d="M196 340c8 30 30 44 52 40 34-14 70-14 104 0 22 4 44-10 52-40v26c0 82-50 136-104 136s-104-54-104-136z" fill="${beard}"/>` : ''}
<circle cx="256" cy="322" r="9" fill="#23180f"/><circle cx="344" cy="322" r="9" fill="#23180f"/>
<path d="M234 292q22-14 44-2M322 290q22-12 44 2" stroke="${hair}" stroke-width="9" fill="none" stroke-linecap="round"/>
<path d="M300 326v34q0 10-14 10" stroke="${shade}" stroke-width="8" fill="none" stroke-linecap="round"/>
<path d="M262 402q38 34 76 0" stroke="${beard ? '#fff' : '#8c2f39'}" stroke-width="9" fill="none" stroke-linecap="round"/>
${glasses ? `<g fill="none" stroke="#1c1c22" stroke-width="7"><circle cx="256" cy="322" r="34"/><circle cx="344" cy="322" r="34"/><path d="M290 320q10-8 20 0"/></g>` : ''}
${hairFront[style](hair)}`);
}
const people = [
  { scene: 'tente', colors: ['#f2b84b', '#c8372d', '#7a4a2c'], skin: '#f0c5a0', shade: '#dba57c', hair: '#5a2f1c', style: 'uzun', top: '#14327f', dress: '#f7f3ea' },
  { scene: 'raf', colors: ['#2f6f73', '#1f4d50', '#d9583b'], skin: '#e0a97f', shade: '#c48a60', hair: '#1f1a18', style: 'kisa', top: '#f0ead8', beard: '#2b2320', glasses: true },
  { scene: 'apartman', colors: ['#d97b66', '#fff4e6', '#7fb2c9'], skin: '#f3cdae', shade: '#dcae8a', hair: '#1d1b22', style: 'kut', top: '#ffc400' },
  { scene: 'agac', colors: ['#9fd3e6', '#3d8a57', '#ffd24a'], skin: '#c98d62', shade: '#ad7349', hair: '#241a15', style: 'kisa', top: '#c8372d' },
  { scene: 'deniz', colors: ['#f7d9b8', '#2b7fa6', '#f08a4b'], skin: '#eab98f', shade: '#d09a6e', hair: '#8a4b22', style: 'topuz', top: '#3b5d4f', dress: '#dfe9dc' },
  { scene: 'apartman', colors: ['#5b7fb5', '#f3f0e6', '#ffd98a'], skin: '#d9a176', shade: '#bd8358', hair: '#2a1d17', style: 'kivircik', top: '#efe6d2' },
  { scene: 'tente', colors: ['#6fb3a8', '#14327f', '#35524d'], skin: '#e8b78f', shade: '#cc986d', hair: '#4a3b33', style: 'kisa', top: '#ffffff' },
];
people.forEach((p, i) => writeFileSync(new URL(`public/demo/${i + 1}.svg`, import.meta.url), person(p)));
const place = {
  kahve: `<rect width="600" height="600" fill="#8a5a3a"/><path d="M0 120h600M0 300h600M0 480h600" stroke="#7a4d30" stroke-width="6"/><circle cx="300" cy="310" r="190" fill="#f4efe4"/><circle cx="300" cy="310" r="128" fill="#fff"/><circle cx="300" cy="310" r="108" fill="#5a3018"/><path d="M300 372c-60-40-62-92-26-98 16-2 24 10 26 20 2-10 10-22 26-20 36 6 34 58-26 98z" fill="#e9c79b"/><rect x="430" y="285" width="96" height="50" rx="25" fill="#fff"/>`,
  park: `<rect width="600" height="600" fill="#a9dbe8"/><circle cx="470" cy="120" r="56" fill="#ffd24a"/><rect y="400" width="600" height="200" fill="#5ea163"/><circle cx="230" cy="220" r="150" fill="#2f7d4a"/><circle cx="330" cy="280" r="110" fill="#3d9158"/><rect x="238" y="330" width="44" height="150" fill="#6b4a32"/><path d="M350 470h180M350 440h180M370 470v50M510 470v50" stroke="#7b3b22" stroke-width="16"/>`,
  sinema: `<rect width="600" height="600" fill="#2a1220"/><rect x="80" y="70" width="440" height="230" fill="#f7efd9"/>${[0, 1, 2].map((r) => [...Array(6)].map((_, i) => `<path d="M${20 + i * 98 - r * 6} ${470 + r * 60}v-50a40 40 0 0 1 80 0v50z" fill="${['#8e1f2f', '#b0283a', '#cf3246'][r]}"/>`).join('')).join('')}`,
};
for (const [k, v] of Object.entries(place)) writeFileSync(new URL(`public/demo/${k}.svg`, import.meta.url), svg(600, 600, v));
