import React, { useState } from 'react';
import { textOf } from './errors';
import { catText, GENDERS, INTENTS, INTERESTS, monthText, PROMPTS } from './lists';
import type { Details, Me, MiniVenue } from './types';
import { Button, useApp, useLoad } from './ui';

export const Chips = ({ list, common = [] }: { list: string[]; common?: string[] }) => (
  <ul className="cipler">{list.map((k) => <li key={k} className={common.includes(k) ? 'ortak' : ''}>{INTERESTS[k] ?? k}</li>)}</ul>);

/** Profil sayfasının alt bölümü. Boş bölümler hiç görünmez. */
export function DetailsView({ d, name, onVenue }: { d: Details; name?: string; onVenue?(id: string): void }) {
  const n = d.common.length;
  return (<>
    {d.status && <p className="plan"><span>Bugün</span>{d.status}</p>}
    {(d.intent || d.gender) && <p className="niyet">{d.gender && <b className="acik">{GENDERS[d.gender]}</b>}{d.intent && <><span>Aradığı</span><b>{INTENTS[d.intent]}</b></>}</p>}
    {d.prompts.map((p) => <figure className="soru" key={p.q}><figcaption>{PROMPTS[p.q]}</figcaption><blockquote>{p.a}</blockquote></figure>)}
    {d.interests.length > 0 && <section><h3 className="baslik">İlgi alanları</h3><Chips list={d.interests} common={d.common} />{n > 0 && <p className="ipucu">{name} ile {n} ortak ilginiz var.</p>}</section>}
    {d.venues.length > 0 && <section><h3 className="baslik">Favori mekânları</h3><ul className="liste">{d.venues.map((v) => <li key={v.id}>{onVenue ? <button type="button" onClick={() => onVenue(v.id)}><span className="orta"><b>{v.name}</b><small>{catText(v.category)}</small></span></button> : <div className="satir"><span className="orta"><b>{v.name}</b><small>{catText(v.category)}</small></span></div>}</li>)}</ul></section>}
    <p className="kunye">{d.stats && d.stats.checkins > 0 && `${d.stats.checkins} check-in yaptı${d.stats.rated ? `, ${d.stats.rated} mekâna puan verdi` : ''}. `}{monthText(d.since)} tarihinden beri burada.</p>
  </>);
}

/** Profilin ne kadarı dolu: her madde tek dokunuşla tamamlanabilir. */
export function missing(p: NonNullable<Me['profile']>) {
  return ([['3 fotoğraf', p.photos.length > 2], ['iş', !!p.job], ['ne aradığın', !!p.intent], ['3 ilgi alanı', p.interests.length > 2], ['bir soru-cevap', p.prompts.length > 0], ['favori mekân', p.venues.length > 0]] as [string, boolean][]);
}

export function DetailsForm({ onSaved }: { onSaved(m: Me): void }) {
  const { me, call } = useApp(); const p = me.profile!;
  const [job, setJob] = useState(p.job ?? ''); const [intent, setIntent] = useState(p.intent ?? ''); const [interests, setInterests] = useState(p.interests);
  const [answers, setAnswers] = useState(p.prompts); const [venues, setVenues] = useState(p.venues.map((v) => v.id));
  const [mine] = useLoad<MiniVenue[]>(() => call('my_venues'), []);
  const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const flip = (list: string[], set: (l: string[]) => void, k: string, max: number) => set(list.includes(k) ? list.filter((x) => x !== k) : list.length < max ? [...list, k] : list);
  const save = async (e: React.FormEvent) => {
    e.preventDefault(); setBusy(true); setErr('');
    try { onSaved(await call<Me>('save_details', { p_job: job, p_intent: intent || null, p_interests: interests, p_prompts: answers.filter((a) => a.a.trim()), p_venues: venues })); } catch (x) { setErr(textOf(x)); setBusy(false); }
  };
  const pick = (k: string, label: string, list: string[], set: (l: string[]) => void, max: number) => (
    <button type="button" className="cip" key={k} aria-pressed={list.includes(k)} disabled={!list.includes(k) && list.length >= max} onClick={() => flip(list, set, k, max)}>{label}</button>);
  return (
    <form className="form" onSubmit={save}>
      <p className="metin soluk">Hepsi isteğe bağlı. Boş bıraktıkların profilinde görünmez.</p>
      <label className="alan">İş ya da okul<input maxLength={40} placeholder="Örn. Öğretmen" value={job} onChange={(e) => setJob(e.target.value)} /></label>
      <div className="alan"><span>Ne arıyorsun?</span><div className="secmeli">{Object.entries(INTENTS).map(([k, t]) => <button type="button" className="cip" key={k} aria-pressed={intent === k} onClick={() => setIntent(intent === k ? '' : k)}>{t}</button>)}</div></div>
      <div className="alan"><span>İlgi alanların <em>{interests.length}/6</em></span><div className="secmeli">{Object.entries(INTERESTS).map(([k, t]) => pick(k, t, interests, setInterests, 6))}</div></div>
      <div className="alan"><span>Kendini anlat <em>en fazla 2 soru</em></span>
        {answers.map((a, i) => <div className="cevap" key={i}>
          <select aria-label={`${i + 1}. soru`} value={a.q} onChange={(e) => setAnswers(answers.map((x, k) => (k === i ? { ...x, q: e.target.value } : x)))}>{Object.entries(PROMPTS).filter(([k]) => k === a.q || !answers.some((x) => x.q === k)).map(([k, t]) => <option key={k} value={k}>{t}</option>)}</select>
          <textarea rows={2} maxLength={120} aria-label={`${i + 1}. sorunun cevabı`} value={a.a} onChange={(e) => setAnswers(answers.map((x, k) => (k === i ? { ...x, a: e.target.value } : x)))} />
          <button type="button" className="bag" onClick={() => setAnswers(answers.filter((_, k) => k !== i))}>Bu soruyu kaldır</button></div>)}
        {answers.length < 2 && <Button kind="ikincil" onClick={() => setAnswers([...answers, { q: Object.keys(PROMPTS).find((k) => !answers.some((x) => x.q === k))!, a: '' }])}>Soru ekle</Button>}</div>
      <div className="alan"><span>Favori mekânların <em>{venues.length}/3</em></span>
        {mine && !mine.length ? <small>Check-in yaptığın mekânlar burada çıkar, istediğini favori yaparsın.</small> : <div className="secmeli">{(mine ?? []).map((v) => pick(v.id, v.name, venues, setVenues, 3))}</div>}</div>
      {err && <p className="hata" role="alert">{err}</p>}
      <Button type="submit" busy={busy}>Kaydet</Button>
    </form>
  );
}
