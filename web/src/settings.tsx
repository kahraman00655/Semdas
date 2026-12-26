import React, { useState } from 'react';
import { textOf } from './errors';
import { BADGES, catText } from './lists';
import { saveFile } from './native';
import { look, Mode, PLATES, setLook } from './theme';
import type { CheckinLog, Me, Stats } from './types';
import { Button, Confirm, Empty, Failed, Icon, Loading, Page, Sheet, Star, upper, useApp, useLoad } from './ui';

export function LookPage({ onBack }: { onBack(): void }) {
  const [, again] = useState(0); const set = (x: Partial<typeof look>) => { setLook(x); again((n) => n + 1); };
  return (
    <Page title="Görünüm" onBack={onBack}><div className="ic form">
      <div className="alan ilk-alan"><span>Tema</span><div className="secmeli">{([['sistem', 'Telefonla aynı'], ['acik', 'Açık'], ['koyu', 'Koyu']] as [Mode, string][]).map(([k, t]) => <button type="button" className="cip" key={k} aria-pressed={look.mode === k} onClick={() => set({ mode: k })}>{t}</button>)}</div></div>
      <div className="alan"><span>Tabelanın rengi</span><div className="tabelalar">{Object.entries(PLATES).map(([k, [t, c]]) => <button type="button" key={k} style={{ background: c }} aria-label={t} aria-pressed={look.plate === k} onClick={() => set({ plate: k })}><b className="plaka">{upper(t)}</b></button>)}</div></div>
      <p className="ipucu">Yalnızca bu telefonda değişir. Check-in yaptığında tabela yine sarıya döner.</p></div></Page>
  );
}

const MODES: [NonNullable<Me['visibility']>, string, string][] = [
  ['open', 'Herkese açık', 'Tercihlerine uyan herkes seni keşfette görebilir.'],
  ['liked_only', 'Gizli gezinme', 'Keşfette yalnızca senin beğendiğin kişiler seni görür.'],
  ['paused', 'Mola', 'Keşfette görünmezsin ve kimseyi görmezsin. Eşleşmelerin ve sohbetlerin durur.'],
];
export const modeText = (m?: string) => MODES.find((x) => x[0] === m)?.[1] ?? MODES[0]![1];
export function VisibilityPage({ onBack }: { onBack(): void }) {
  const { me, setMe, call, toast, changed } = useApp();
  const pick = async (m: NonNullable<Me['visibility']>) => { const old = me; setMe({ ...me, visibility: m }); try { await call('set_visibility', { p_mode: m }); changed(); } catch (e) { setMe(old); toast(textOf(e)); } };
  return (
    <Page title="Görünürlük" onBack={onBack}><div className="ic">
      <fieldset className="modlar">{MODES.map(([k, t, d]) => <label key={k}><input type="radio" name="gorunurluk" checked={(me.visibility ?? 'open') === k} onChange={() => pick(k)} /><span><b>{t}</b><small>{d}</small></span></label>)}</fieldset>
      <p className="ipucu">Şehir sohbetine yazarsan ya da açık bir check-in yaparsan orada yine görünürsün.</p></div></Page>
  );
}

export function StatusSheet({ onClose }: { onClose(): void }) {
  const { me, setMe, call, toast } = useApp(); const [text, setText] = useState(me.profile!.status ?? ''); const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const save = async (t: string | null) => { setBusy(true); setErr(''); try { setMe(await call<Me>('set_status', { p_text: t })); toast(t ? 'Planın 24 saat görünecek.' : 'Planın kaldırıldı.'); onClose(); } catch (e) { setErr(textOf(e)); setBusy(false); } };
  return (
    <Sheet title="Bugün ne yapıyorsun?" onClose={onClose}>
      <label className="alan">Planın<textarea rows={2} maxLength={80} placeholder="Örn. Akşam sahilde yürüyüş, eşlik eden?" value={text} onChange={(e) => setText(e.target.value)} /><small>{text.trim().length}/80. Keşfette ve profilinde görünür, 24 saat sonra silinir.</small></label>
      {err && <p className="hata" role="alert">{err}</p>}
      <Button busy={busy} disabled={text.trim().length < 2} onClick={() => save(text)}>Planımı paylaş</Button>{me.profile!.status && <Button kind="duz" onClick={() => save(null)}>Planı kaldır</Button>}
    </Sheet>
  );
}

const month = (iso: string) => new Date(iso).toLocaleDateString('tr-TR', { month: 'long', year: 'numeric' });
export function HistoryPage({ onBack }: { onBack(): void }) {
  const { call, api, toast, me, setMe, openVenue, changed, place } = useApp();
  const [list, reload, setList, failed] = useLoad<CheckinLog[]>(() => call('my_checkins', { p_before: null }), []); const [stats, reloadStats] = useLoad<Stats>(() => call('my_stats'), []);
  const [all, setAll] = useState(false);
  const badges = stats ? BADGES.map((b) => ({ ...b, n: Math.min(b.need, stats[b.stat]) })) : [];
  // Kazanılanlar ve en yakın iki rozet; gerisi istenince.
  const near = badges.filter((b) => b.n < b.need).sort((x, y) => y.n / y.need - x.n / x.need).slice(0, 2);
  const [gone, setGone] = useState<CheckinLog | null>(null); const [end, setEnd] = useState(false);
  const more = async () => { try { const r = await call<CheckinLog[]>('my_checkins', { p_before: list!.at(-1)!.at }); setList([...list!, ...r]); if (r.length < 30) setEnd(true); } catch (e) { toast(textOf(e)); } };
  const remove = async () => {
    try { const files = await call<string[]>('delete_checkin', { p_id: gone!.id }); if (files.length) api.removeFiles(files).catch(() => {}); setList(list!.filter((x) => x.id !== gone!.id)); setGone(null); setMe(await call<Me>('me')); reloadStats(); changed(); toast('Check-in silindi.'); }
    catch (e) { toast(textOf(e)); setGone(null); }
  };
  return (
    <Page title="Check-in geçmişim" onBack={onBack}>{failed ? <Failed text={failed} onRetry={reload} /> : !list || !stats ? <Loading /> : <div className="ic">
      <p className="metin soluk">Bu sayfayı yalnızca sen görürsün.</p>
      <h3 className="baslik">Rozetlerin</h3>
      <ul className="rozetler">{badges.filter((b) => all || b.n >= b.need || near.includes(b)).map((b) => <li key={b.name} className={b.n >= b.need ? 'var' : ''}><b>{b.name}</b><small>{b.n >= b.need ? b.text : `${b.text} (${b.n}/${b.need})`}</small></li>)}</ul>
      <Button kind="duz" onClick={() => setAll(!all)}>{all ? 'Daha az göster' : 'Bütün rozetler'}</Button>
      {!list.length ? <Empty title="Henüz check-in yok" text="Gittiğin yerler burada tarihiyle birikir." /> : list.map((c, i) => <React.Fragment key={c.id}>
        {(i === 0 || month(list[i - 1]!.at) !== month(c.at)) && <h3 className="baslik">{month(c.at)}</h3>}
        <div className="gecmis"><time dateTime={c.at}><b className="plaka">{new Date(c.at).getDate()}</b><small>{new Date(c.at).toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit' })}</small></time>
          <div className="orta">{c.venue_id && place?.in_city ? <button type="button" className="kisi-adi" onClick={() => openVenue(c.venue_id!)}>{c.name}</button> : <b>{c.name}</b>}<small>{c.category ? catText(c.category) : 'Mahalle'}, {c.city}</small>
            {c.rating && <span className="puan" aria-label={`${c.rating} yıldız`}>{[1, 2, 3, 4, 5].map((n) => <Star key={n} on={n <= c.rating!} />)}</span>}{c.comment && <p>{c.comment}</p>}
            {c.photos.length > 0 && <div className="gecmis-foto">{c.photos.map((x) => <img key={x} src={api.photoUrl(x, true)} alt={`${c.name} fotoğrafın`} loading="lazy" />)}</div>}</div>
          <button type="button" className="ikon" aria-label={`${c.name} check-in’ini sil`} onClick={() => setGone(c)}><Icon n="carpi" size={18} /></button></div></React.Fragment>)}
      {list.length >= 30 && !end && <Button kind="ikincil" onClick={more}>Daha eskiler</Button>}</div>}
      {gone && <Confirm title="Check-in silinsin mi?" text={`${gone.name} kaydı; puanı, yorumu ve fotoğraflarıyla birlikte silinir. Geri alınamaz.`} action="Check-in’i sil" onYes={remove} onClose={() => setGone(null)} />}
    </Page>
  );
}

export function useExport() {
  const { call, toast } = useApp();
  return async () => { try { const how = await saveFile('semtdas-verilerim.json', JSON.stringify(await call('export_me'), null, 2)); if (how === 'copied') toast('Verilerin panoya kopyalandı.'); if (how === 'failed') toast('Dosya kaydedilemedi.'); } catch (e) { toast(textOf(e)); } };
}

export function useDelete() {
  const { call, toast, api } = useApp();
  return async () => {
    try {
      // Önce dosyalar, sonra hesap: hesap silinince dosya silme yetkisi kalmaz.
      await api.removeFiles(await call<string[]>('my_photo_paths')); await api.removeSelfies(await call<string[]>('cancel_verification'));
      await call('delete_account'); await api.signOut();
    } catch (e) { toast(textOf(e)); }
  };
}
