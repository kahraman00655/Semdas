import './theme';
import React from 'react';
import { createRoot } from 'react-dom/client';
import { App } from './app';
import { Demo, getSpot, SPOTS } from './demo';
import { useDemoLocation } from './native';
import { Supabase } from './supabase';
import { Catch } from './support';

const cfg = (window as any).SEMTDAS_CONFIG ?? {};
let api;
if (cfg.supabaseUrl && cfg.supabaseKey) api = new Supabase(cfg.supabaseUrl, cfg.supabaseKey, () => dispatchEvent(new Event('semtdas:out')));
else {
  // Sunucu ayarlanmadıysa deneme modunda açılır (yayın derlemesinde buna izin verilmez).
  const demo = new Demo(); if (cfg.enter) demo.enter();
  useDemoLocation(() => SPOTS[getSpot()]); api = demo;
}
// Küçük sürümü olmayan (eski) fotoğrafta büyüğüne dön.
addEventListener('error', (e) => { const i = e.target as HTMLImageElement; if (i?.tagName === 'IMG' && i.src.endsWith('_k.jpg')) i.src = i.src.replace(/_k\.jpg$/, '.jpg'); }, true);
createRoot(document.getElementById('root')!).render(<Catch><App api={api} /></Catch>);
