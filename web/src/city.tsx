import React, { useEffect, useMemo, useRef, useState } from 'react';
import { Composer, Taggable, time } from './chat';
import { textOf } from './errors';
import { question, today } from './gundem';
import type { CityMessage, Match } from './types';
import { Empty, Icon, Loading, Page, ReportSheet, useApp } from './ui';
const ASKED = 'semtdas.gunun';

/** Mesajdaki @adları dokunulabilir yapar. */
function Body({ g, onPerson }: { g: CityMessage; onPerson(id: string): void }) {
  const names = [...g.mentions].sort((a, b) => b.name.length - a.name.length); const out: React.ReactNode[] = [];
  let rest = g.body;
  while (rest) {
    const next = names.map((m) => ({ m, i: rest.indexOf('@' + m.name) })).filter((x) => x.i >= 0).sort((a, b) => a.i - b.i)[0];
    if (!next) { out.push(rest); break; }
    if (next.i) out.push(rest.slice(0, next.i));
    out.push(<button type="button" className="etiket" key={out.length} onClick={() => onPerson(next.m.id)}>@{next.m.name}</button>);
    rest = rest.slice(next.i + next.m.name.length + 1);
  }
  return <p>{out}</p>;
}

export function CityChat({ matches, onBack, onSeen }: { matches: Match[]; onBack(): void; onSeen(): void }) {
  const { api, call, toast, place, openPerson, tick } = useApp();
  const [log, setLog] = useState<CityMessage[] | null>(null); const [tag, setTag] = useState<{ who: Taggable; n: number } | null>(null); const seen = useRef(0);
  const [report, setReport] = useState<number | null>(null); const last = useRef(0); const box = useRef<HTMLDivElement>(null); const stick = useRef(true);
  const merge = (add: CityMessage[]) => setLog((l) => { const have = new Set((l ?? []).map((g) => g.id)); return [...(l ?? []), ...add.filter((g) => !have.has(g.id))].sort((a, b) => a.id - b.id).slice(-200); });

  useEffect(() => {
    let on = true, t: any, n = 0;
    const poll = async () => {
      if (document.visibilityState === 'visible') {
        // Dakikada bir tüm liste yenilenir: silinen ve gizlenen mesajlar böylece ekrandan da kalkar.
        const full = n++ % 15 === 0;
        try { const r = await call<CityMessage[]>('city_messages', { p_after: full ? 0 : last.current }); if (!on) return; last.current = Math.max(last.current, ...r.map((g) => g.id)); if (last.current > seen.current) { seen.current = last.current; call('city_seen', { p_id: last.current }).then(onSeen, () => {}); } full ? setLog(r) : r.length && merge(r); }
        catch (e) { if (on && n === 1) toast(textOf(e)); }
      }
      if (on) t = setTimeout(poll, 4000);
    };
    poll(); return () => { on = false; clearTimeout(t); };
  }, [tick]);
  // Kullanıcı eski mesajları okuyorsa yeni mesaj gelince aşağı atlatma.
  const [fresh, setFresh] = useState(0); const count = useRef(0);
  const down = () => { const s = box.current?.parentElement; if (s) s.scrollTop = s.scrollHeight; setFresh(0); };
  useEffect(() => { const n = log?.length ?? 0; if (stick.current) down(); else if (count.current && n > count.current) setFresh((f) => f + n - count.current); count.current = n; }, [log]);
  useEffect(() => { const s = box.current?.parentElement; if (!s) return; const f = () => { stick.current = s.scrollHeight - s.scrollTop - s.clientHeight < 80; if (stick.current) setFresh(0); }; s.addEventListener('scroll', f); return () => s.removeEventListener('scroll', f); }, [!log]);

  // Etiketlenebilecekler: odada yazanlar (en yeni önce) ve eşleştiklerin.
  const people = useMemo(() => {
    const all = new Map<string, Taggable>();
    for (const g of [...(log ?? [])].reverse()) if (!g.mine && !all.has(g.user_id)) all.set(g.user_id, { id: g.user_id, name: g.name, age: g.age, photo: g.photo });
    for (const m of matches) if (!all.has(m.user_id)) all.set(m.user_id, { id: m.user_id, name: m.name, age: m.age, photo: m.photos[0] ?? null });
    return [...all.values()];
  }, [log, matches]);
  const reply = (g: CityMessage) => setTag((t) => ({ who: { id: g.user_id, name: g.name, age: g.age, photo: g.photo }, n: (t?.n ?? 0) + 1 }));
  const send = async (body: string, p_mentions: string[]) => { const g = await call<CityMessage>('send_city_message', { p_body: body, p_mentions }); stick.current = true; merge([g]); };
  const remove = async (id: number) => { try { await call('delete_city_message', { p_id: id }); setLog((l) => (l ?? []).filter((x) => x.id !== id)); toast('Mesajın silindi.'); } catch (e) { toast(textOf(e)); } };

  // Günün sorusu: kapatılırsa ertesi güne kadar görünmez.
  const [asked, setAsked] = useState(() => { try { return localStorage.getItem(ASKED) !== String(today()); } catch { return true; } });
  const close = () => { try { localStorage.setItem(ASKED, String(today())); } catch { /* özel mod */ } setAsked(false); };

  return (
    <Page title={`${place?.city ?? 'Şehir'} sohbeti`} onBack={onBack} foot={<>{fresh > 0 && <button type="button" className="yeni-mesaj" onClick={down}>{fresh} yeni mesaj</button>}<Composer max={300} onSend={send} people={people} tag={tag} /></>}>
      {!log ? <Loading /> : <div className="mesajlar sehir" role="log" aria-label="Şehir sohbeti" ref={box}>
        {asked && <div className="gunun"><p><small>Günün sorusu</small><b>{question()}</b></p><button type="button" className="ikon" aria-label="Günün sorusunu gizle" onClick={close}><Icon n="carpi" size={18} /></button></div>}
        <p className="oda-notu">Bu oda herkese açık. Adres ve telefon paylaşma. Mesajlar 24 saat sonra silinir.</p>
        {!log.length && <Empty title="Oda şu an sessiz" text="Günün sorusuna ilk cevabı sen ver." />}
        {log.map((g, i) => { const same = log[i - 1]?.user_id === g.user_id; return (
          <div key={g.id} className={'oda-satir' + (g.mine ? ' ben-yazdim' : '') + (same ? ' devam' : '') + (g.to_me ? ' bana' : '')}>
            {!g.mine && (same ? <span className="oda-foto" /> : <button type="button" className="oda-foto" aria-label={`${g.name}, profilini gör`} onClick={() => openPerson(g.user_id)}>{g.photo ? <img src={api.photoUrl(g.photo, true)} alt="" loading="lazy" /> : <span />}</button>)}
            <div className={'balon' + (g.mine ? ' ben' : '')}>{!g.mine && !same && <button type="button" className="kisi-adi" onClick={() => openPerson(g.user_id)}>{g.name}, {g.age}</button>}{(g.mine || same) && <span className="gizli-yazi">{g.mine ? 'Sen' : g.name}:</span>}<Body g={g} onPerson={openPerson} />
              <small>{time(g.at)}{!g.mine && <button type="button" className="bag" onClick={() => reply(g)}>Yanıtla</button>}<button type="button" className="bag" onClick={() => (g.mine ? remove(g.id) : setReport(g.id))}>{g.mine ? 'Sil' : 'Şikayet et'}</button></small></div>
          </div>); })}
      </div>}
      {report && <ReportSheet kind="city_message" target={String(report)} onClose={() => setReport(null)} />}
    </Page>
  );
}
