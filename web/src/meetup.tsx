import React, { useState } from 'react';
import { textOf } from './errors';
import { catText } from './lists';
import { addToCalendar, directions } from './native';
import { useShare } from './safety';
import type { Meetup, Message, Venue } from './types';
import { Button, dist, Failed, Icon, Loading, Sheet, useApp, useLoad } from './ui';

const pad = (n: number) => String(n).padStart(2, '0');
const local = (d: Date) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
const at = (days: number, h: number) => { const d = new Date(); d.setDate(d.getDate() + days); d.setHours(h, 0, 0, 0); return d; };
export const whenText = (iso: string) => {
  const d = new Date(iso), t = d.toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit' }), day = (n: number) => at(n, 0).toDateString() === d.toDateString();
  return `${day(0) ? 'Bugün' : day(1) ? 'Yarın' : d.toLocaleDateString('tr-TR', { weekday: 'long', day: 'numeric', month: 'long' })} ${t}`;
};

export function MeetupSheet({ matchId, name, onClose, onSent }: { matchId: string; name: string; onClose(): void; onSent(g: Message): void }) {
  const { call } = useApp();
  const [q, setQ] = useState(''); const [venue, setVenue] = useState<Venue | null>(null); const [time, setTime] = useState(''); const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const [list, reload, , failed] = useLoad<Venue[]>(() => call('find_venues', { p_query: q, p_category: null, p_sort: 'near' }), [q]);
  const sat = (6 - new Date().getDay() + 7) % 7 || 7;
  const quick = ([['Bugün 19:00', at(0, 19)], ['Yarın 19:00', at(1, 19)], [sat === 7 ? 'Haftaya cumartesi 14:00' : 'Cumartesi 14:00', at(sat, 14)]] as [string, Date][]).filter(([, d]) => +d > Date.now());
  const send = async () => {
    setBusy(true); setErr('');
    try { onSent(await call<Message>('propose_meetup', { p_match: matchId, p_venue: venue!.id, p_at: new Date(time).toISOString() })); } catch (e) { setErr(textOf(e)); setBusy(false); }
  };
  if (!venue) return (
    <Sheet title="Nerede buluşalım?" onClose={onClose}>
      <div className="arama"><Icon n="ara" size={20} /><input type="search" placeholder="Mekân ara" aria-label="Mekân ara" value={q} onChange={(e) => setQ(e.target.value)} /></div>
      {failed ? <Failed text={failed} onRetry={reload} /> : !list ? <Loading /> : <ul className="liste">{list.slice(0, 12).map((v) => <li key={v.id}><button type="button" onClick={() => setVenue(v)}><span className="orta"><b>{v.name}</b><small>{catText(v.category)}, {dist(v.distance_m)}</small></span><Icon n="ileri" size={18} /></button></li>)}</ul>}
    </Sheet>);
  return (
    <Sheet title="Ne zaman?" onClose={onClose}>
      <p className="metin"><b>{venue.name}</b> <button type="button" className="bag" onClick={() => setVenue(null)}>Değiştir</button></p>
      <div className="secmeli">{quick.map(([t, d]) => <button type="button" className="cip" key={t} aria-pressed={time === local(d)} onClick={() => setTime(local(d))}>{t}</button>)}</div>
      <label className="alan">Başka bir gün ve saat<input type="datetime-local" min={local(new Date())} max={local(at(30, 0))} value={time} onChange={(e) => setTime(e.target.value)} /></label>
      <p className="ipucu">{name} kabul ederse ikiniz de sohbette görürsünüz. İstediğin an iptal edebilirsin.</p>
      {err && <p className="hata" role="alert">{err}</p>}
      <Button disabled={!time} busy={busy} onClick={send}>Buluşma öner</Button>
    </Sheet>
  );
}

const STATE: Record<Meetup['status'], string> = { open: 'Yanıt bekliyor', accepted: 'Buluşma kesinleşti', declined: 'Uygun değil dedi', cancelled: 'İptal edildi' };
export function MeetupCard({ g, name, onChange }: { g: Message; name: string; onChange(g: Message): void }) {
  const { call, toast, openVenue } = useApp(); const share = useShare(); const [busy, setBusy] = useState(false); const t = g.meetup!;
  const past = +new Date(t.starts_at) < Date.now() - 3 * 36e5;
  const answer = async (a: string) => { setBusy(true); try { onChange(await call<Message>('answer_meetup', { p_message: g.id, p_answer: a })); } catch (e) { toast(textOf(e)); } setBusy(false); };
  return (
    <div className={'bulusma ' + t.status}>
      <button type="button" className="bulusma-yer" onClick={() => openVenue(t.venue_id)}><b className="plaka">{t.venue}</b><span>{catText(t.category)}{t.neighborhood && `, ${t.neighborhood}`}</span></button>
      <p className="bulusma-zaman">{whenText(t.starts_at)}</p>
      <p className="bulusma-durum">{t.status === 'open' && !g.mine ? `${name} buluşmak istiyor` : t.status === 'declined' && !g.mine ? 'Uygun değil dedin' : STATE[t.status]}</p>
      {t.status === 'open' && !g.mine && !past && <div className="ikili"><Button kind="ikincil" busy={busy} onClick={() => answer('declined')}>Uygun değil</Button><Button busy={busy} onClick={() => answer('accepted')}>Kabul et</Button></div>}
      {t.status === 'accepted' && <Button kind="sari" onClick={() => share(`Semtdaş’tan ${name} ile buluşuyorum.\nYer: ${t.venue}${t.neighborhood ? `, ${t.neighborhood}` : ''}\nZaman: ${whenText(t.starts_at)}\nBenden haber almazsan ara.`)}>Yakınımla paylaş</Button>}
      {(t.status === 'accepted' || (t.status === 'open' && g.mine)) && !past && <p className="baglar">{t.status === 'accepted' && <a className="bag" href={directions(t, t.venue)} target="_blank" rel="noreferrer">Yol tarifi</a>}{t.status === 'accepted' && addToCalendar && <button type="button" className="bag" onClick={() => addToCalendar!(`${name} ile buluşma`, [t.venue, t.neighborhood].filter(Boolean).join(', '), t.starts_at)}>Takvime ekle</button>}<button type="button" className="bag" disabled={busy} onClick={() => answer('cancelled')}>İptal et</button></p>}
    </div>
  );
}
