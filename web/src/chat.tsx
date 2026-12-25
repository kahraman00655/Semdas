import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { textOf, codeOf } from './errors';
import { PersonMenu } from './discover';
import type { CityStatus, Match, Message } from './types';
import { Button, Confirm, Empty, Icon, Loading, Page, ReportSheet, useApp } from './ui';

export const time = (iso: string) => { const d = new Date(iso); return d.toDateString() === new Date().toDateString() ? d.toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit' }) : d.toLocaleDateString('tr-TR', { day: 'numeric', month: 'short' }); };

export type Taggable = { id: string; name: string; age: number; photo: string | null };
const low = (x: string) => x.toLocaleLowerCase('tr');
/** Mesaj kutusu. people verilirse @ yazınca kişi seçici açılır; tag değişince o kişi etiketlenir. */
export function Composer({ max, onSend, people, tag }: { max: number; onSend(body: string, mentions: string[]): Promise<void>; people?: Taggable[]; tag?: { who: Taggable; n: number } | null }) {
  const { toast, api } = useApp(); const [text, setText] = useState(''); const [busy, setBusy] = useState(false);
  const [caret, setCaret] = useState(0); const picked = useRef(new Map<string, string>()); const box = useRef<HTMLTextAreaElement>(null);
  // İmleçten geriye doğru, boşlukla ayrılmış son @ işareti ve ardından yazılan ad.
  const typing = people && /(?:^|\s)@([^@\n]{0,30})$/.exec(text.slice(0, caret));
  const done = typing && [...picked.current.values()].some((n) => low(typing[1]!).startsWith(low(n)));
  const hits = typing && !done ? people.filter((p) => low(p.name).startsWith(low(typing[1]!))).slice(0, 5) : [];
  // Odak hemen verilir ki klavye kapanıp açılmasın ve yazılan harf kaybolmasın; imleç metin çizilince yerine konur.
  const want = useRef(-1);
  const put = (value: string, at: number) => { setText(value.slice(0, max)); setCaret(at); want.current = at; box.current?.focus(); };
  useLayoutEffect(() => { if (want.current >= 0) { box.current?.setSelectionRange(want.current, want.current); want.current = -1; } });
  const choose = (p: Taggable) => { const start = caret - typing![1]!.length, add = p.name + ' '; picked.current.set(p.id, p.name); put(text.slice(0, start) + add + text.slice(caret), start + add.length); };
  useEffect(() => {
    if (!tag) return; picked.current.set(tag.who.id, tag.who.name);
    const t = `@${tag.who.name}`, value = text.includes(t) ? text : `${t} ${text}`; put(value, value.length);
  }, [tag?.n]);
  const send = async (e: React.FormEvent) => {
    e.preventDefault(); const body = text.trim(); if (!body || busy) return;
    setBusy(true);
    try { await onSend(body, [...picked.current].filter(([, n]) => body.includes('@' + n)).map(([id]) => id)); setText(''); setCaret(0); picked.current.clear(); } catch (x) { toast(textOf(x)); }
    setBusy(false);
  };
  return <form className="yaz" onSubmit={send}>
    {hits.length > 0 && <ul className="etiket-sec" aria-label="Etiketlenecek kişi">{hits.map((p) => <li key={p.id}><button type="button" onMouseDown={(e) => e.preventDefault()} onClick={() => choose(p)}>{p.photo ? <img src={api.photoUrl(p.photo)} alt="" /> : <span />}{p.name}, {p.age}</button></li>)}</ul>}
    <textarea ref={box} rows={1} maxLength={max} placeholder={people ? 'Mesaj yaz, @ ile etiketle' : 'Mesaj yaz'} aria-label="Mesaj" value={text}
      onChange={(e) => { setText(e.target.value); setCaret(e.target.selectionStart); }} onSelect={(e: any) => setCaret(e.target.selectionStart)}
      onKeyDown={(e) => { if (e.key === 'Enter' && !e.shiftKey && matchMedia('(pointer:fine)').matches) send(e); }} /><button type="submit" className="gonder" disabled={!text.trim() || busy} aria-label="Gönder"><Icon n="gonder" /></button></form>;
}

export function Matches({ list, status }: { list: Match[] | null; status: CityStatus | null }) {
  const { api, openChat, openCity, openPerson, go, place } = useApp();
  const last = status?.last;
  const city = <button type="button" className="sehir-kapi" onClick={openCity}><span className="sehir-simge"><Icon n="sehir" size={28} /></span><span className="orta"><b>{place?.city} sohbeti</b><small>{last ? `${last.mine ? 'Sen' : last.name}: ${last.body}` : 'Şu an şehirde olan herkes yazabilir'}</small></span>
    {status && status.mentions > 0 ? <span className="rozet sari">@ {status.mentions}</span> : status && status.unread > 0 ? <span className="rozet">{status.unread > 99 ? '99+' : status.unread}</span> : <Icon n="ileri" size={20} />}</button>;
  if (!list) return <Loading />;
  if (!list.length) return <div className="kaydir ic sohbet-bos">{city}<Empty title="Henüz eşleşmen yok" text="Beğendiğin kişi de seni beğenirse sohbet burada açılır."><Button onClick={() => go('kesfet')}>Keşfet</Button></Empty></div>;
  return <div className="kaydir ic">{city}<h2 className="baslik">Eşleşmelerin</h2><ul className="liste sohbetler">{list.map((m) => (
    <li key={m.id} className="sohbet-satir"><button type="button" className="sohbet-foto" onClick={() => openPerson(m.user_id)} aria-label={`${m.name}, profilini gör`}><img src={api.photoUrl(m.photos[0])} alt="" /></button><button type="button" onClick={() => openChat(m.id)}>
      <span className="orta"><b>{m.name}</b><small className={m.unread ? 'yeni' : ''}>{m.last ? (m.last.mine ? 'Sen: ' : '') + m.last.body : 'Eşleştiniz. İlk mesajı yaz.'}</small></span>
      <span className="sag-uc"><small>{time(m.last?.at ?? m.created_at)}</small>{m.unread > 0 && <span className="rozet">{m.unread}</span>}</span></button></li>))}</ul></div>;
}

export function Chat({ match: m, onBack, onChange }: { match: Match; onBack(): void; onChange(): void }) {
  const { api, call, toast, openPerson } = useApp();
  const [log, setLog] = useState<Message[] | null>(null);
  const [menu, setMenu] = useState<'' | 'menu' | 'bitir'>(''); const [report, setReport] = useState<number | null>(null);
  const last = useRef(0); const end = useRef<HTMLDivElement>(null);
  const merge = (add: Message[]) => {
    if (add.length) last.current = Math.max(last.current, ...add.map((g) => g.id));
    setLog((l) => { const have = new Set((l ?? []).map((g) => g.id)); return [...(l ?? []), ...add.filter((g) => !have.has(g.id))].sort((a, b) => a.id - b.id); });
  };
  useEffect(() => {
    let on = true, t: any;
    const poll = async () => {
      if (document.visibilityState === 'visible') {
        try { const r = await call<Message[]>('messages', { p_match: m.id, p_after: last.current }); if (!on) return; merge(r); if (r.length) onChange(); }
        catch (e) { if (on && codeOf(e) === 'no_match') { toast(textOf(e)); onChange(); onBack(); return; } }
      }
      if (on) t = setTimeout(poll, 3000);
    };
    poll();
    return () => { on = false; clearTimeout(t); onChange(); };
  }, [m.id]);
  useEffect(() => { end.current?.scrollIntoView({ block: 'end' }); }, [log?.length]);
  // last'ı ilerletme: araya giren karşı mesajı bir sonraki yoklama getirsin.
  const send = async (body: string) => { const g = await call<Message>('send_message', { p_match: m.id, p_body: body }); setLog((l) => [...(l ?? []), g].sort((a, b) => a.id - b.id)); };
  return (
    <Page title={m.name} photo={api.photoUrl(m.photos[0])} onTitle={() => openPerson(m.user_id)} onBack={onBack} right={<button type="button" className="ikon" aria-label="Sohbet seçenekleri" onClick={() => setMenu('menu')}><Icon n="nokta" /></button>}
      foot={<Composer max={1000} onSend={send} />}>
      {!log ? <Loading /> : <div className="mesajlar" role="log" aria-label="Mesajlar">
        {!log.length && <div className="ilk"><button type="button" onClick={() => openPerson(m.user_id)} aria-label={`${m.name}, profilini gör`}><img src={api.photoUrl(m.photos[0])} alt="" /></button><p>{m.name} ile eşleştiniz. Para isteyen ya da seni başka bir siteye yönlendiren olursa şikayet et.</p></div>}
        {log.map((g) => <div key={g.id} className={'balon' + (g.mine ? ' ben' : '')}><p>{g.body}</p><small>{time(g.at)}{!g.mine && <button type="button" className="bag" onClick={() => setReport(g.id)}>Şikayet et</button>}</small></div>)}
        <div ref={end} /></div>}
      {menu === 'menu' && <PersonMenu id={m.user_id} name={m.name} onClose={() => setMenu('')} onGone={() => { onChange(); onBack(); }}
        extra={<><Button kind="ikincil" onClick={() => { setMenu(''); openPerson(m.user_id); }}>Profili gör</Button><Button kind="ikincil" onClick={() => setMenu('bitir')}>Eşleşmeyi kaldır</Button></>} />}
      {menu === 'bitir' && <Confirm title="Eşleşme kaldırılsın mı?" text={`${m.name} ile sohbetiniz ikiniz için de kapanır. Geri alınamaz.`} action="Eşleşmeyi kaldır" onClose={() => setMenu('')}
        onYes={async () => { try { await call('unmatch', { p_match: m.id }); onChange(); onBack(); } catch (e) { toast(textOf(e)); } }} />}
      {report && <ReportSheet kind="message" target={String(report)} onClose={() => setReport(null)} />}
    </Page>
  );
}
