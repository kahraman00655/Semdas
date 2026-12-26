import React from 'react';
import { Page } from './ui';

export const LEGAL: Record<string, string> = { kosullar: 'Kullanım koşulları', gizlilik: 'Gizlilik', 'cocuk-guvenligi': 'Çocuk güvenliği', lisanslar: 'Telif ve lisanslar' };
export const Legal = ({ page, onBack }: { page: string; onBack(): void }) => <Page title={LEGAL[page]!} onBack={onBack}><iframe className="yasal" title={LEGAL[page]} src={`yasal/${page}.html`} onLoad={(e) => { const d = (e.target as HTMLIFrameElement).contentDocument; if (d) d.documentElement.dataset.tema = document.documentElement.dataset.tema; }} /></Page>;
