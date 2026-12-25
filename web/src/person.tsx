import React, { useEffect, useRef, useState } from 'react';
import { DetailsView } from './details';
import { PersonMenu } from './discover';
import { textOf } from './errors';
import { buzz } from './native';
import { NoteSheet } from './note';
import type { Person } from './types';
import { Verified } from './verify';
import { Button, Confirm, Failed, Icon, Loading, Page, useApp, useLoad } from './ui';

/** Tam profil. Sohbetten, şehir sohbetinden, mekân sayfasından ve keşfetten açılır. */
export function PersonPage({ id, onBack }: { id: string; onBack(): void }) {
  const { api, call, toast, openChat, openVenue, changed } = useApp();
  const [p, reload, setP, failed] = useLoad<Person>(() => call('person', { p_user: id }), [id]);
  const [menu, setMenu] = useState<'' | 'menu' | 'bitir' | 'not'>(''); const [busy, setBusy] = useState(false); const [at, setAt] = useState(0);
  const strip = useRef<HTMLDivElement>(null);
  useEffect(() => { setAt(0); }, [id]);
  const show = (i: number) => strip.current?.children[i]?.scrollIntoView({ behavior: 'smooth', inline: 'start', block: 'nearest' });
  const like = async (note?: string) => {
    setBusy(true); setMenu('');
    try {
      const r = await call<{ matched: boolean; match_id: string }>('swipe', { p_to: id, p_like: true, p_note: note ?? null }); changed(); buzz(r.matched ? 'kutla' : 'tik');
      if (r.matched) { openChat(r.match_id); return; }   // Sohbetin başında "eşleştiniz" yazar, ayrıca bildirim gerekmez.
      setP({ ...p!, liked: true }); toast(note ? 'Notun kaydedildi. O da beğenirse ulaşır.' : 'Beğendin. O da beğenirse sohbet açılır.');
    } catch (e) { toast(textOf(e)); }
    setBusy(false);
  };
  const foot = !p ? null : p.me ? <p className="ipucu orta-yazi">Profilin başkalarına böyle görünüyor.</p>
    : p.match_id ? <Button onClick={() => openChat(p.match_id!)}><Icon n="sohbet" />Mesaj yaz</Button>
    : p.liked ? <p className="ipucu orta-yazi">Beğendin. O da seni beğenirse sohbet açılır.</p>
    : p.can_like ? <div className="begen-not"><button type="button" className="not-dugme" aria-label="Not ekleyip beğen" onClick={() => setMenu('not')}><Icon n="not" /></button><Button kind="kirmizi" busy={busy} onClick={() => like()}><Icon n="kalp" fill />Beğen</Button></div> : null;
  return (
    <Page title={p?.name ?? 'Profil'} onBack={onBack} foot={foot} right={p && !p.me ? <button type="button" className="ikon" aria-label="Profil seçenekleri" onClick={() => setMenu('menu')}><Icon n="nokta" /></button> : undefined}>
      {failed ? <Failed text={failed} onRetry={reload} /> : !p ? <Loading /> : <>
        <div className="galeri">
          <div className="galeri-serit" ref={strip} tabIndex={0} role="group" aria-label={`${p.name}, ${p.photos.length} fotoğraf`} onScroll={(e) => { const s = e.currentTarget; setAt(Math.round(s.scrollLeft / s.clientWidth)); }}>
            {p.photos.map((x, i) => <img key={x} src={api.photoUrl(x)} alt={`${p.name}, fotoğraf ${i + 1}`} />)}</div>
          {p.photos.length > 1 && <div className="cizgiler">{p.photos.map((x, i) => <button type="button" key={x} aria-label={`Fotoğraf ${i + 1}`} aria-current={i === at} onClick={() => show(i)}><b className={i === at ? 'on' : ''} /></button>)}</div>}
          {p.proximity && <span className={'yakin' + (p.close ? ' cok' : '')}>{p.proximity}</span>}
        </div>
        <div className="kisi-yazi"><h2 className="plaka">{p.name}<span className="kapi-no" aria-label={`${p.age} yaşında`}>{p.age}</span><Verified on={p.verified} /></h2>{p.job && <p className="is">{p.job}</p>}<p className="hakkinda">{p.bio}</p><DetailsView d={p} name={p.name} onVenue={p.proximity || p.me ? openVenue : undefined} /></div>
      </>}
      {menu === 'not' && p && <NoteSheet id={p.id} name={p.name} onClose={() => setMenu('')} onSend={like} />}
      {menu === 'menu' && p && <PersonMenu id={p.id} name={p.name} onClose={() => setMenu('')} onGone={() => { changed(); onBack(); }} extra={p.match_id ? <Button kind="ikincil" onClick={() => setMenu('bitir')}>Eşleşmeyi kaldır</Button> : undefined} />}
      {menu === 'bitir' && p && <Confirm title="Eşleşme kaldırılsın mı?" text={`${p.name} ile sohbetiniz ikiniz için de kapanır. Geri alınamaz.`} action="Eşleşmeyi kaldır" onClose={() => setMenu('')}
        onYes={async () => { try { await call('unmatch', { p_match: p.match_id }); changed(); onBack(); } catch (e) { toast(textOf(e)); } }} />}
    </Page>
  );
}
