import React, { useRef, useState } from 'react';
import type { Card } from './types';
import { Button, Confirm, Empty, Icon, Loading, ReportSheet, Sheet, useApp, useLoad } from './ui';

export function PersonMenu({ id, name, onClose, onGone, extra }: { id: string; name: string; onClose(): void; onGone(): void; extra?: React.ReactNode }) {
  const { call, toast } = useApp();
  const [mode, setMode] = useState<'' | 'rapor' | 'engel'>('');
  if (mode === 'rapor') return <ReportSheet kind="user" target={id} onClose={onClose} />;
  if (mode === 'engel') return <Confirm title={`${name} engellensin mi?`} text="Birbirinizi göremez, mesajlaşamazsınız. Varsa sohbetiniz kapanır." action="Engelle" onClose={onClose}
    onYes={async () => { try { await call('block_user', { p_user: id }); toast(`${name} engellendi.`); onClose(); onGone(); } catch (e: any) { toast(e.message); } }} />;
  return <Sheet title={name} onClose={onClose}>{extra}<Button kind="ikincil" onClick={() => setMode('rapor')}>Şikayet et</Button><Button kind="ikincil" onClick={() => setMode('engel')}>Engelle</Button></Sheet>;
}

export function PersonCard({ c, onMenu, style, className = '', ...drag }: { c: Omit<Card, 'proximity' | 'close'> & Partial<Card>; onMenu?(): void } & React.HTMLAttributes<HTMLElement>) {
  const { api } = useApp();
  const [i, setI] = useState(0); const many = c.photos.length > 1;
  return (
    <article className={'kart ' + className} style={style} {...drag}>
      <div className="kart-foto">
        <img src={api.photoUrl(c.photos[i])} alt={`${c.name}, fotoğraf ${i + 1}`} draggable={false} />
        {many && <div className="cizgiler">{c.photos.map((p, k) => <b key={p} className={k === i ? 'on' : ''} />)}</div>}
        {many && <><button type="button" className="yari sol" aria-label="Önceki fotoğraf" onClick={() => setI((i + c.photos.length - 1) % c.photos.length)} /><button type="button" className="yari sag" aria-label="Sonraki fotoğraf" onClick={() => setI((i + 1) % c.photos.length)} /></>}
        {onMenu && <button type="button" className="ikon kart-menu" aria-label={`${c.name}: şikayet et ya da engelle`} onClick={onMenu}><Icon n="nokta" /></button>}
        {c.proximity && <span className={'yakin' + (c.close ? ' cok' : '')}>{c.proximity}</span>}
      </div>
      <div className="kart-yazi"><h2 className="plaka">{c.name}<span className="kapi-no" aria-label={`${c.age} yaşında`}>{c.age}</span></h2><p>{c.bio}</p></div>
    </article>
  );
}

export function Discover() {
  const { call, toast, openChat, me, go, api } = useApp();
  const [cards, reload, setCards] = useLoad<Card[]>(() => call('discover'), [me.checkin?.id]);
  const [dx, setDx] = useState(0); const [leaving, setLeaving] = useState(0); const [menu, setMenu] = useState(false);
  const [match, setMatch] = useState<{ card: Card; id: string } | null>(null);
  const start = useRef<{ x: number; y: number; on: boolean } | null>(null); const busy = useRef(false);
  if (!cards) return <Loading />;
  const top = cards[0], next = cards[1];

  const decide = async (like: boolean) => {
    if (busy.current || !top) return;
    busy.current = true; setLeaving(like ? 1 : -1);
    try {
      const [r] = await Promise.all([call<{ matched: boolean; match_id: string }>('swipe', { p_to: top.id, p_like: like }), new Promise((ok) => setTimeout(ok, 220))]);
      const rest = cards.slice(1);
      setCards(rest); if (!rest.length) reload(true);
      if (r.matched) setMatch({ card: top, id: r.match_id });
    } catch (e: any) { toast(e.message); if (e.code === 'not_found') setCards(cards.slice(1)); }
    setDx(0); setLeaving(0); busy.current = false;
  };
  const down = (e: React.PointerEvent) => { if (!busy.current) start.current = { x: e.clientX, y: e.clientY, on: false }; };
  const move = (e: React.PointerEvent<HTMLElement>) => {
    const s = start.current; if (!s) return;
    const d = e.clientX - s.x;
    if (!s.on && Math.abs(d) > 10 && Math.abs(d) > Math.abs(e.clientY - s.y)) { s.on = true; e.currentTarget.setPointerCapture(e.pointerId); }
    if (s.on) setDx(d);
  };
  const up = () => { const s = start.current; start.current = null; if (!s?.on) return; Math.abs(dx) > 90 ? decide(dx > 0) : setDx(0); };
  const x = leaving ? leaving * 520 : dx;

  return (
    <div className="kesfet">
      {!top ? (
        <Empty title="Şimdilik bu kadar" text={me.checkin ? 'Şehrinde yeni biri göründüğünde burada çıkacak.' : 'Bir yere check-in yap; aynı yerdeki kişiler en önde çıkar.'}>
          {me.checkin ? <Button kind="ikincil" onClick={() => reload()}>Yeniden bak</Button> : <Button onClick={() => go('checkin')}>Check-in yap</Button>}
        </Empty>
      ) : (<>
        <div className="deste">
          {next && <PersonCard key={next.id} c={next} className="arkada" aria-hidden="true" />}
          <PersonCard key={top.id} c={top} onMenu={() => setMenu(true)} onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up}
            className={start.current?.on ? '' : 'yumusak'} style={{ transform: `translateX(${x}px) rotate(${x / 26}deg)` }} />
          {Math.abs(x) > 30 && <span className={'karar ' + (x > 0 ? 'evet' : 'hayir')} style={{ opacity: Math.min(1, Math.abs(x) / 110) }}><Icon n={x > 0 ? 'kalp' : 'carpi'} size={46} fill={x > 0} /></span>}
        </div>
        <div className="kararlar"><Button kind="ikincil" onClick={() => decide(false)}><Icon n="carpi" />Geç</Button><Button kind="kirmizi" onClick={() => decide(true)}><Icon n="kalp" fill />Beğen</Button></div>
      </>)}
      {menu && top && <PersonMenu id={top.id} name={top.name} onClose={() => setMenu(false)} onGone={() => setCards(cards.filter((c) => c.id !== top.id))} />}
      {match && <Sheet title="Eşleştiniz" onClose={() => setMatch(null)}>
        <div className="esles"><img src={api.photoUrl(me.profile!.photos[0])} alt="Sen" /><img src={api.photoUrl(match.card.photos[0])} alt={match.card.name} /></div>
        <p className="metin">{match.card.name} ile birbirinizi beğendiniz. Artık yazabilirsin.</p>
        <Button onClick={() => { setMatch(null); openChat(match.id); }}>Mesaj yaz</Button><Button kind="duz" onClick={() => setMatch(null)}>Keşfetmeye devam et</Button></Sheet>}
    </div>
  );
}
