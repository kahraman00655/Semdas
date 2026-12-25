import React from 'react';
import { createRoot } from 'react-dom/client';
import { App } from './app';
import { Demo, getSpot, SPOTS } from './demo';
import { useDemoLocation } from './native';
import { Supabase } from './supabase';

const cfg = (window as any).SEMTDAS_CONFIG ?? {};
let api;
if (cfg.supabaseUrl && cfg.supabaseKey) api = new Supabase(cfg.supabaseUrl, cfg.supabaseKey, () => dispatchEvent(new Event('semtdas:out')));
else {
  // Sunucu ayarlanmadıysa deneme modunda açılır (yayın derlemesinde buna izin verilmez).
  const demo = new Demo(); if (cfg.enter) demo.enter();
  useDemoLocation(() => SPOTS[getSpot()]); api = demo;
}
createRoot(document.getElementById('root')!).render(<App api={api} />);
