import React, { useRef, useState } from 'react';
import { buzz } from './native';
import { NoteSheet } from './note';
import { Verified } from './verify';
import { FiltersPage, filterText, isOpen } from './filters';
import { useInvite } from './hood';
import { INTERESTS } from './lists';
import type { Card } from './types';
import { Button, Confirm, Empty, Failed, Icon, Loading, ReportSheet, Sheet, useApp, useLoad } from './ui';

export function PersonMenu({ id, name, onClose, onGone, extra }: { id: string; name: string; onClose(): void; onGone(): void; extra?: React.ReactNode }) {
  const { call, toast } = useApp();
  const [mode, setMode] = useState<'' | 'rapor' | 'engel'>('');
  if (mode === 'rapor') return <ReportSheet kind="user" target={id} onClose={onClose} />;
  if (mode === 'engel') return <Confirm title={`${name} engellensin mi?`} text="Birbirinizi göremez, mesajlaşamazsınız. Varsa sohbetiniz kapanır." action="Engelle" onClose={onClose}
    onYes={async () => { try { await call('block_user', { p_user: id }); toast(`${name} engellendi.`); onClose(); onGone(); } catch (e: any) { toast(e.message); } }} />;
  return <Sheet title={name} onClose={onClose}>{extra}<Button kind="ikincil" onClick={() => setMode('rapor')}>Şikayet et</Button><Button kind="ikincil" onClick={() => setMode('engel')}>Engelle</Button></Sheet>;
}

export function PersonCard({ c, onMenu, onOpen, style, className = '', ...drag }: { c: Card; onMenu?(): void; onOpen?(): void } & React.HTMLAttributes<HTMLElement>) {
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
      <button type="button" className="kart-yazi" onClick={onOpen} aria-label={`${c.name}, ${c.age} yaşında, profilini gör`}><span className="plaka">{c.name}<span className="kapi-no">{c.age}</span><Verified on={c.verified} /></span>{c.job && <span className="is">{c.job}</span>}{c.status && <span className="kart-plan">{c.status}</span>}<span className="kart-bio">{c.bio}</span>
        {c.interests.length > 0 && <span className="cipler tek">{[...c.common, ...c.interests.filter((x) => !c.common.includes(x))].map((k) => <span key={k} className={c.common.includes(k) ? 'ortak' : ''}>{INTERESTS[k] ?? k}</span>)}</span>}</button>
    </article>
  );
}

export function Discover() {
  const { call, toast, openChat, openPerson, me, setMe, go, api, tick } = useApp();
  const [cards, reload, setCards, failed] = useLoad<Card[]>(() => call('discover'), [me.checkin?.id, tick, me.visibility]);
  const invite = useInvite();
  const [passed, setPassed] = useState<Card | null>(null); const [prefs, setPrefs] = useState(false); const [noting, setNoting] = useState(false); const f = me.filters!; const moved = useRef(false);
  const [dx, setDx] = useState(0); const [leaving, setLeaving] = useState(0); const [menu, setMenu] = useState(false);
  const [match, setMatch] = useState<{ card: Card; id: string } | null>(null);
  const start = useRef<{ x: number; y: number; on: boolean } | null>(null); const busy = useRef(false);
  const undo = async () => {
    const c = passed!; setPassed(null);
    try { if (await call('undo_pass', { p_to: c.id })) setCards([c, ...(cards ?? []).filter((x) => x.id !== c.id)]); else toast('Artık geri alınamıyor.'); } catch (e: any) { toast(e.message); }
  };
  const bar = <div className="kesfet-ust"><button type="button" className="suzgec" onClick={() => setPrefs(true)} aria-label={`Keşfet tercihleri: ${filterText(f)}`}><Icon n="ayar" size={20} /><span>{filterText(f)}</span></button>
    {passed && <button type="button" className="suzgec" onClick={() => undo()} aria-label={`${passed.name} için geçmeyi geri al`}><Icon n="geri-al" size={20} /><span>Geri al</span></button>}</div>;
  const page = prefs && <FiltersPage onBack={() => setPrefs(false)} />;
  if (me.visibility === 'paused') return <Empty title="Moladasın" text="Keşfette görünmüyorsun ve kimseyi görmüyorsun. Sohbetlerin yerinde duruyor."><Button onClick={async () => { try { await call('set_visibility', { p_mode: 'open' }); setMe({ ...me, visibility: 'open' }); } catch (e: any) { toast(e.message); } }}>Moladan dön</Button></Empty>;
  if (failed) return <Failed text={failed} onRetry={reload} />;
  if (!cards) return <><Loading />{page}</>;
  const top = cards[0], next = cards[1];

  const decide = async (like: boolean, note?: string) => {
    if (busy.current || !top) return;
    busy.current = true; setLeaving(like ? 1 : -1); buzz('tik');
    try {
      const [r] = await Promise.all([call<{ matched: boolean; match_id: string }>('swipe', { p_to: top.id, p_like: like, p_note: note ?? null }), new Promise((ok) => setTimeout(ok, 220))]);
      const rest = cards.slice(1);
      setCards(rest); setPassed(like ? null : top); if (!rest.length) reload();
      if (r.matched) { setMatch({ card: top, id: r.match_id }); buzz('kutla'); } else if (note) toast('Notun kaydedildi. O da beğenirse ulaşır.');
    } catch (e: any) { toast(e.message); if (e.code === 'not_found') setCards(cards.slice(1)); }
    setDx(0); setLeaving(0); busy.current = false;
  };
  const down = (e: React.PointerEvent) => { moved.current = false; if (!busy.current) start.current = { x: e.clientX, y: e.clientY, on: false }; };
  const move = (e: React.PointerEvent<HTMLElement>) => {
    const s = start.current; if (!s) return;
    const d = e.clientX - s.x;
    if (!s.on && Math.abs(d) > 10 && Math.abs(d) > Math.abs(e.clientY - s.y)) { s.on = true; moved.current = true; e.currentTarget.setPointerCapture(e.pointerId); }
    if (s.on) setDx(d);
  };
  const up = () => { const s = start.current; start.current = null; if (!s?.on) return; Math.abs(dx) > 90 ? decide(dx > 0) : setDx(0); };
  const x = leaving ? leaving * 520 : dx;

  return (
    <div className="kesfet">
      {bar}
      <p className="gizli-yazi" role="status">{top && `Sıradaki: ${top.name}, ${top.age}`}</p>
      {next?.photos[0] && <link rel="preload" as="image" href={api.photoUrl(next.photos[0])} />}{cards[2]?.photos[0] && <link rel="preload" as="image" href={api.photoUrl(cards[2].photos[0])} />}
      {!top ? (
        <Empty title="Şimdilik bu kadar" text={!isOpen(f) ? 'Tercihlerine uyan herkesi gördün. Tercihlerini genişletirsen daha çok kişi çıkar.' : me.checkin ? 'Şehrinde yeni biri göründüğünde burada çıkacak.' : 'Bir yere check-in yap; aynı yerdeki kişiler en önde çıkar.'}>
          {!isOpen(f) && <Button onClick={() => setPrefs(true)}>Tercihleri değiştir</Button>}
          {me.checkin ? <><Button kind="ikincil" onClick={() => reload()}>Yeniden bak</Button><Button kind="duz" onClick={invite}>Arkadaşını çağır</Button></> : <Button kind={isOpen(f) ? 'ana' : 'ikincil'} onClick={() => go('checkin')}>Check-in yap</Button>}
        </Empty>
      ) : (<>
        <div className="deste">
          {next && <PersonCard key={next.id} c={next} className="arkada" aria-hidden="true" />}
          <PersonCard key={top.id} c={top} onMenu={() => setMenu(true)} onOpen={() => !moved.current && openPerson(top.id)} onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up}
            className={start.current?.on ? '' : 'yumusak'} style={{ transform: `translateX(${x}px) rotate(${x / 26}deg)` }} />
          {Math.abs(x) > 30 && <span className={'karar ' + (x > 0 ? 'evet' : 'hayir')} style={{ opacity: Math.min(1, Math.abs(x) / 110) }}><Icon n={x > 0 ? 'kalp' : 'carpi'} size={46} fill={x > 0} /></span>}
        </div>
        <div className="kararlar"><Button kind="ikincil" onClick={() => decide(false)}><Icon n="carpi" />Geç</Button><button type="button" className="not-dugme" aria-label={`${top.name} için not ekleyip beğen`} onClick={() => setNoting(true)}><Icon n="not" /></button><Button kind="kirmizi" onClick={() => decide(true)}><Icon n="kalp" fill />Beğen</Button></div>
      </>)}
      {page}
      {noting && top && <NoteSheet id={top.id} name={top.name} onClose={() => setNoting(false)} onSend={async (t) => { setNoting(false); await decide(true, t); }} />}
      {menu && top && <PersonMenu id={top.id} name={top.name} onClose={() => setMenu(false)} onGone={() => setCards(cards.filter((c) => c.id !== top.id))} />}
      {match && <Sheet title="Eşleştiniz" onClose={() => setMatch(null)}>
        <div className="kutlama" aria-hidden="true">{Array.from({ length: 18 }, (_, i) => <i key={i} style={{ '--i': i } as any} />)}</div>
        <div className="esles"><img src={api.photoUrl(me.profile!.photos[0])} alt="Sen" /><img src={api.photoUrl(match.card.photos[0])} alt={match.card.name} /></div>
        <p className="metin">{match.card.name} ile birbirinizi beğendiniz. Artık yazabilirsin.</p>
        <Button onClick={() => { setMatch(null); openChat(match.id); }}>Mesaj yaz</Button><Button kind="duz" onClick={() => setMatch(null)}>Keşfetmeye devam et</Button></Sheet>}
    </div>
  );
}
