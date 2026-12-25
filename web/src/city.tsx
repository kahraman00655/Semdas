import React, { useEffect, useRef, useState } from 'react';
import { Composer, time } from './chat';
import { PersonMenu } from './discover';
import { textOf } from './errors';
import type { CityMessage } from './types';
import { Button, Empty, Loading, Page, ReportSheet, useApp } from './ui';

export function CityChat({ onBack }: { onBack(): void }) {
  const { api, call, toast, place, openChat } = useApp();
  const [log, setLog] = useState<CityMessage[] | null>(null); const [who, setWho] = useState<CityMessage | null>(null);
  const [report, setReport] = useState<number | null>(null); const last = useRef(0); const box = useRef<HTMLDivElement>(null); const stick = useRef(true);
  const merge = (add: CityMessage[]) => setLog((l) => { const have = new Set((l ?? []).map((g) => g.id)); return [...(l ?? []), ...add.filter((g) => !have.has(g.id))].sort((a, b) => a.id - b.id).slice(-200); });

  useEffect(() => {
    let on = true, t: any, n = 0;
    const poll = async () => {
      if (document.visibilityState === 'visible') {
        // Dakikada bir tüm liste yenilenir: silinen ve gizlenen mesajlar böylece ekrandan da kalkar.
        const full = n++ % 15 === 0;
        try { const r = await call<CityMessage[]>('city_messages', { p_after: full ? 0 : last.current }); if (!on) return; last.current = Math.max(last.current, ...r.map((g) => g.id)); full ? setLog(r) : r.length && merge(r); }
        catch (e) { if (on && n === 1) toast(textOf(e)); }
      }
      if (on) t = setTimeout(poll, 4000);
    };
    poll(); return () => { on = false; clearTimeout(t); };
  }, []);
  // Kullanıcı eski mesajları okuyorsa yeni mesaj gelince aşağı atlatma.
  useEffect(() => { const s = box.current?.parentElement; if (s && stick.current) s.scrollTop = s.scrollHeight; }, [log]);
  useEffect(() => { const s = box.current?.parentElement; if (!s) return; const f = () => { stick.current = s.scrollHeight - s.scrollTop - s.clientHeight < 80; }; s.addEventListener('scroll', f); return () => s.removeEventListener('scroll', f); }, [!log]);

  const send = async (body: string) => { const g = await call<CityMessage>('send_city_message', { p_body: body }); stick.current = true; merge([g]); };
  const like = async (g: CityMessage) => {
    try { const r = await call<{ matched: boolean; match_id: string }>('swipe', { p_to: g.user_id, p_like: true }); setWho(null); if (r.matched) { toast(`${g.name} ile eşleştiniz.`); openChat(r.match_id); } else toast('Beğendin. O da beğenirse sohbet açılır.'); }
    catch (e) { toast(textOf(e)); }
  };
  const remove = async (id: number) => { try { await call('delete_city_message', { p_id: id }); setLog((l) => (l ?? []).filter((x) => x.id !== id)); setWho(null); toast('Mesajın silindi.'); } catch (e) { toast(textOf(e)); } };

  return (
    <Page title={`${place?.city ?? 'Şehir'} sohbeti`} onBack={onBack} foot={<Composer max={300} onSend={send} />}>
      {!log ? <Loading /> : <div className="mesajlar sehir" role="log" aria-label="Şehir sohbeti" ref={box}>
        <p className="oda-notu">Bu oda herkese açık. Adres ve telefon paylaşma. Mesajlar 24 saat sonra silinir.</p>
        {!log.length && <Empty title="Oda şu an sessiz" text="İlk mesajı sen yaz." />}
        {log.map((g, i) => { const same = log[i - 1]?.user_id === g.user_id; return (
          <div key={g.id} className={'oda-satir' + (g.mine ? ' ben-yazdim' : '') + (same ? ' devam' : '')}>
            {!g.mine && <button type="button" className="oda-foto" tabIndex={same ? -1 : 0} aria-hidden={same} aria-label={`${g.name} seçenekleri`} onClick={() => setWho(g)}>{!same && (g.photo ? <img src={api.photoUrl(g.photo)} alt="" /> : <span />)}</button>}
            <div className={'balon' + (g.mine ? ' ben' : '')}>{!g.mine && !same && <b>{g.name}, {g.age}</b>}<p>{g.body}</p>
              <small>{time(g.at)}<button type="button" className="bag" onClick={() => (g.mine ? remove(g.id) : setReport(g.id))}>{g.mine ? 'Sil' : 'Şikayet et'}</button></small></div>
          </div>); })}
      </div>}
      {who && <PersonMenu id={who.user_id} name={`${who.name}, ${who.age}`} onClose={() => setWho(null)} onGone={() => setLog((l) => (l ?? []).filter((x) => x.user_id !== who.user_id))}
        extra={<>{who.photo && <img className="oda-buyuk" src={api.photoUrl(who.photo)} alt={who.name} />}<Button kind="kirmizi" onClick={() => like(who)}>Beğen</Button></>} />}
      {report && <ReportSheet kind="city_message" target={String(report)} onClose={() => setReport(null)} />}
    </Page>
  );
}
