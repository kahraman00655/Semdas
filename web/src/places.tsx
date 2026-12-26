import React, { useEffect, useState } from 'react';
import { codeOf, textOf } from './errors';
import { CATEGORIES, catText } from './lists';
import { buzz, directions, locate } from './native';
import { PhotoPicker } from './profile-form';
import type { Me, Venue, VenueDetail } from './types';
import { Button, dist, Empty, Failed, Icon, Loading, Page, ReportSheet, Sheet, Star, left, useApp, useLoad, useNow } from './ui';

const Rating = ({ v }: { v: Venue }) => (v.rating ? <span className="puan"><Star on />{Number(v.rating).toLocaleString('tr-TR', { minimumFractionDigits: 1 })}<span className="gizli-yazi"> puan</span></span> : null);

export function VenueRow({ v }: { v: Venue }) {
  const { openVenue } = useApp();
  return (
    <li><button type="button" onClick={() => openVenue(v.id)}><span className="tur"><Icon n={'tur-' + v.category} size={22} /></span>
      <span className="orta"><b>{v.name}</b><small>{catText(v.category)}{!v.here && `, ${dist(v.distance_m)}`}{v.active_count > 0 && `, ${v.active_count} kişi check-in’de`}</small></span>
      <Rating v={v} />{v.here && <span className="burada">Buradasın</span>}</button></li>
  );
}
/** 3 saatlik dilimlerle ziyaret; gün 6'da başlar. */
function Hours({ h }: { h: number[] }) {
  const day = [2, 3, 4, 5, 6, 7, 0, 1], max = Math.max(...h), top = h.indexOf(max), t = (s: number) => String(s * 3).padStart(2, '0') + ':00';
  return <><h3 className="baslik">Hareketli saatler</h3><p className="ipucu saat-ozet">En çok {t(top)}-{t((top + 1) % 8)} arası uğranıyor.</p>
    <div className="saatler" aria-hidden="true">{day.map((s) => <span key={s}><i className={s === top ? 'en' : ''} style={{ height: `calc((100% - 26px * var(--yazi, 1)) * ${h[s]! / max})` }} /><small>{String(s * 3).padStart(2, '0')}</small></span>)}</div></>;
}
const SORTS: [string, string][] = [['near', 'Yakınımda'], ['busy', 'Şu an hareketli'], ['rating', 'En iyi puanlı'], ['saved', 'Gitmek istediklerim']];
const NONE: Record<string, [string, string]> = { near: ['Kayıtlı mekân yok', 'Oradaysan listeye sen ekleyebilirsin.'], busy: ['Şu an sakin', 'Açık check-in’i olan mekân yok. İlk sen yapabilirsin.'], rating: ['Henüz puanlanan mekân yok', 'Check-in yaparken puan verince burada çıkar.'], saved: ['Listen boş', 'Mekân sayfasında “Gitmek istiyorum”a dokun, burada birikir.'] };
export function Places() {
  const { call, me, setMe, toast, place, refreshPlace, openVenue, tick } = useApp();
  const [q, setQ] = useState(''); const [asked, setAsked] = useState('');
  useEffect(() => { const t = setTimeout(() => setAsked(q.trim()), 300); return () => clearTimeout(t); }, [q]);
  const [sort, setSort] = useState('near'); const [cat, setCat] = useState<string | null>(null);
  const [list, reload, , failed] = useLoad<Venue[]>(() => call('find_venues', { p_query: asked, p_category: cat, p_sort: sort }), [asked, sort, cat, me.checkin?.id, place, tick]);
  const [busy, setBusy] = useState(false); const [adding, setAdding] = useState(false);
  const hood = me.checkin?.kind === 'neighborhood';

  const checkIn = async () => {
    setBusy(true);
    try { setMe(await call<Me>('check_in_neighborhood', await locate())); buzz('onay'); toast('Mahalleye check-in yaptın.'); refreshPlace(true); }
    catch (e) { toast(textOf(e)); }
    setBusy(false);
  };
  return (
    <div className="kaydir ic">
      {!hood && <div className="mahalle-kutu"><p>Şu an <b>{place?.neighborhood ?? place?.city}</b> içindesin. Aynı mahallede check-in yapanlar birbirini önde görür.</p>
        <Button kind="sari" busy={busy} disabled={!place?.neighborhood} onClick={checkIn}>Mahalleye check-in yap</Button></div>}
      <div className="arama"><Icon n="ara" size={20} /><input type="search" placeholder="Şehrinde mekân ara" aria-label="Mekân ara" value={q} onChange={(e) => setQ(e.target.value)} /></div>
      <div className="kaydirmali" role="group" aria-label="Sıralama">{SORTS.map(([k, t]) => <button type="button" className="cip" key={k} aria-pressed={sort === k} onClick={() => setSort(k)}>{t}</button>)}</div>
      <div className="kaydirmali" role="group" aria-label="Tür">{CATEGORIES.map(([k, t]) => <button type="button" className="cip ince" key={k} aria-pressed={cat === k} onClick={() => setCat(cat === k ? null : k)}>{t}</button>)}</div>
      {failed ? <Failed text={failed} onRetry={reload} /> : !list ? <Loading /> : !list.length ? <Empty title={asked ? 'Mekân bulunamadı' : NONE[sort]![0]} text={asked ? 'Oradaysan listeye sen ekleyebilirsin.' : NONE[sort]![1]} /> : (
        <ul className="liste">{list.map((v) => <VenueRow key={v.id} v={v} />)}</ul>)}
      <Button kind="ikincil" onClick={() => setAdding(true)}><Icon n="arti" />Bulunduğum mekânı ekle</Button>
      <p className="kaynak">Mekân ve sınır verisi: © OpenStreetMap katkıcıları</p>
      {adding && <AddVenue onClose={() => setAdding(false)} onAdded={(id) => { setAdding(false); reload(); openVenue(id); }} />}
    </div>
  );
}

function AddVenue({ onClose, onAdded }: { onClose(): void; onAdded(id: string): void }) {
  const { call } = useApp();
  const [name, setName] = useState(''); const [cat, setCat] = useState('kafe'); const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  return (
    <Sheet title="Mekân ekle" onClose={onClose}>
      <form className="form" onSubmit={async (e) => {
        e.preventDefault(); setBusy(true); setErr('');
        try { onAdded((await call<Venue>('add_venue', { p_name: name, p_category: cat, ...(await locate()) })).id); } catch (x) { setErr(textOf(x)); setBusy(false); }
      }}>
        <p className="metin">Mekân, şu an durduğun noktaya eklenir. Ev, okul, hastane ve ibadethane ekleme.</p>
        <label className="alan">Mekânın adı<input required minLength={2} maxLength={80} value={name} onChange={(e) => setName(e.target.value)} /></label>
        <label className="alan">Tür<select value={cat} onChange={(e) => setCat(e.target.value)}>{CATEGORIES.map(([k, t]) => <option key={k} value={k}>{t}</option>)}</select></label>
        {err && <p className="hata" role="alert">{err}</p>}
        <Button type="submit" busy={busy}>Mekânı ekle</Button>
      </form>
    </Sheet>
  );
}

const when = (d: number) => (d === 0 ? 'bugün' : d === 1 ? 'dün' : d < 7 ? 'bu hafta' : d < 31 ? 'bu ay' : 'daha önce');
export function VenuePage({ id, onBack }: { id: string; onBack(): void }) {
  const { call, api, me, refreshPlace, toast, openPerson, tick, changed } = useApp();
  const [v, reload, , failed] = useLoad<VenueDetail>(() => call('venue', { p_id: id }), [id, me.checkin?.id, tick]);
  const [form, setForm] = useState(false); const [report, setReport] = useState<[string, string] | null>(null); const [busy, setBusy] = useState(false);
  const recheck = async () => { setBusy(true); await refreshPlace(); await reload(); setBusy(false); };
  const [saved, setSaved] = useState<boolean | null>(null); const isSaved = saved ?? v?.saved ?? false;
  const save = async () => { try { const on = await call<boolean>('toggle_saved', { p_venue: id }); setSaved(on); buzz('tik'); changed(); toast(on ? 'Gitmek istediklerine eklendi.' : 'Listenden çıkarıldı.'); } catch (e) { toast(textOf(e)); } };
  const mine = me.checkin?.venue_id === id; const now = useNow(20000);
  return (
    <Page title={v?.name ?? 'Mekân'} onBack={onBack} right={<button type="button" className="ikon" aria-label="Mekânı şikayet et" onClick={() => setReport(['venue', id])}><Icon n="nokta" /></button>}
      foot={v && (mine ? <p className="ipucu orta-yazi">Buradasın. Check-in’in {left(me.checkin!.expires_at, now)} sonra biter.</p> : v.here ? <Button kind="sari" onClick={() => setForm(true)}>Buraya check-in yap</Button>
        : <><p className="ipucu orta-yazi">Mekâna {dist(v.distance_m)} uzaktasın. Check-in için orada olman gerekiyor.</p><Button kind="ikincil" busy={busy} onClick={recheck}>Konumumu yenile</Button></>)}>
      {failed ? <Failed text={failed} onRetry={reload} /> : !v ? <Loading /> : <div className="ic">
        <div className="mekan-ozet">{v.rating && <strong className="plaka">{Number(v.rating).toLocaleString('tr-TR', { minimumFractionDigits: 1 })}</strong>}
          <div><div className="yildizlar" role="img" aria-label={v.rating ? `5 üzerinden ${Number(v.rating).toLocaleString('tr-TR')} puan` : 'Henüz puan yok'}>{[1, 2, 3, 4, 5].map((n) => <Star key={n} size={22} on={(v.rating ?? 0) >= n - 0.25} />)}</div>
            <p>{v.rating_count ? `${v.rating_count} kişi puanladı` : 'Henüz puan yok'}</p><p>{catText(v.category)}{v.neighborhood && `, ${v.neighborhood}`}</p></div></div>
        <div className="mekan-is"><a className="kaydet" href={directions(v, v.name)} target="_blank" rel="noreferrer"><Icon n="yol" size={20} />Yol tarifi</a>
        <button type="button" className="kaydet" aria-pressed={isSaved} onClick={save}><Icon n="yer" size={20} fill={isSaved} />{isSaved ? 'Listende' : 'Gitmek istiyorum'}</button></div>
        {v.photos.length > 0 && <div className="serit">{v.photos.map((p) => <figure key={p.id}><img src={api.photoUrl(p.path)} alt={`${v.name} fotoğrafı`} loading="lazy" />{p.user_id !== me.id && <button type="button" className="ikon" aria-label="Fotoğrafı şikayet et" onClick={() => setReport(['venue_photo', String(p.id)])}><Icon n="nokta" size={18} /></button>}</figure>)}</div>}
        {v.hours && <Hours h={v.hours} />}
        <h3 className="baslik">Son check-in’ler</h3>
        {!v.here_now && v.active_count > 0 && <p className="ipucu">Şu an {v.active_count} kişi burada. Kim olduklarını, sen de check-in yapınca görürsün.</p>}
        {!v.checkins.length ? <p className="metin soluk">Henüz check-in yok.</p> : <ul className="yorumlar">{v.checkins.map((c) => (
          <li key={c.id}><div>{c.user_id === me.id ? <b>Sen</b> : <button type="button" className="kisi-adi" onClick={() => openPerson(c.user_id)}>{c.name}</button>}<small>{c.active ? 'şimdi burada' : when(c.days_ago)}</small>{c.rating && <span className="puan"><Star on />{c.rating}</span>}
            {c.comment && c.user_id !== me.id && <button type="button" className="ikon" aria-label="Yorumu şikayet et" onClick={() => setReport(['comment', c.id])}><Icon n="nokta" size={18} /></button>}</div>{c.comment && <p>{c.comment}</p>}</li>))}</ul>}
      </div>}
      {form && v && <CheckInForm v={v} onClose={() => setForm(false)} onDone={() => { setForm(false); toast(`Check-in yaptın: ${v.name}`); }} />}
      {report && <ReportSheet kind={report[0]} target={report[1]} onClose={() => setReport(null)} />}
    </Page>
  );
}

function CheckInForm({ v, onClose, onDone }: { v: VenueDetail; onClose(): void; onDone(): void }) {
  const { call, api, me, setMe, refreshPlace } = useApp();
  const [rating, setRating] = useState(0); const [comment, setComment] = useState(''); const [photos, setPhotos] = useState<string[]>([]); const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const send = async () => {
    setBusy(true); setErr('');
    try {
      const m = await call<Me>('check_in_venue', { p_venue: v.id, ...(await locate()), p_rating: rating || null, p_comment: comment.trim() || null, p_photos: photos });
      setMe(m); buzz('onay'); onDone(); refreshPlace(true);
    } catch (e) { setErr(textOf(e)); setBusy(false); if (codeOf(e) === 'not_at_venue') refreshPlace(true); }
  };
  return (
    <Sheet title={v.name} onClose={() => { if (busy) return; if (photos.length) api.removeFiles(photos).catch(() => {}); onClose(); }}>
      <div className="yildiz-sec" role="radiogroup" aria-label="Puan">{[1, 2, 3, 4, 5].map((n) => <button type="button" key={n} role="radio" aria-checked={rating === n} aria-label={`${n} yıldız`} onClick={() => setRating(rating === n ? 0 : n)}><Star on={n <= rating} size={38} /></button>)}</div>
      <label className="alan">Yorum (isteğe bağlı)<textarea rows={3} maxLength={280} value={comment} onChange={(e) => setComment(e.target.value)} /></label>
      <div className="alan"><span>Fotoğraf <em>en fazla 3</em></span><PhotoPicker api={api} userId={me.id} value={photos} onChange={setPhotos} max={3} onBusy={setLoading} /></div>
      <p className="ipucu">Check-in 3 saat sürer. Bitince puanın, yorumun ve fotoğrafların mekân sayfasında adınla görünür; o ana kadar yalnızca oradakiler görür.</p>
      {err && <p className="hata" role="alert">{err}</p>}
      <Button kind="sari" busy={busy} disabled={loading} onClick={send}>{loading ? 'Fotoğraf yükleniyor' : 'Check-in yap'}</Button>
    </Sheet>
  );
}
