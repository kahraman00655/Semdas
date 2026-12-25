import React, { useState } from 'react';
import { textOf } from './errors';
import { GENDERS, WANTS } from './lists';
import type { Filters, Me } from './types';
import { Button, Page, useApp } from './ui';

const TOP = 60; // kaydırıcının sonu "60 ve üstü" demektir (sunucuda 99)
export const isOpen = (f: Filters) => !f.want.length && f.age_min === 18 && f.age_max === 99;
export const filterText = (f: Filters) => `${f.want.length ? f.want.map((k) => WANTS[k]).join(', ') : 'Herkes'}, ${f.age_min === 18 && f.age_max === 99 ? 'her yaş' : f.age_max === 99 ? `${f.age_min} ve üstü` : `${f.age_min}-${f.age_max}`}`;

export function FiltersPage({ onBack }: { onBack(): void }) {
  const { me, call, setMe, toast, changed } = useApp(); const f = me.filters!;
  const [gender, setGender] = useState(f.gender); const [show, setShow] = useState(f.show_gender); const [want, setWant] = useState(f.want);
  const [min, setMin] = useState(Math.min(f.age_min, TOP)); const [max, setMax] = useState(Math.min(f.age_max, TOP));
  const [ok, setOk] = useState(f.consent); const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const sensitive = !!gender || want.length > 0;
  const save = async () => {
    if (sensitive && !ok) return setErr('Bu bilgileri kaydetmek için onay kutusunu işaretle.');
    setBusy(true); setErr('');
    try { setMe(await call<Me>('save_filters', { p_gender: gender, p_show_gender: show, p_want: want, p_age_min: min, p_age_max: max >= TOP ? 99 : max, p_consent: ok })); changed(); toast('Tercihlerin kaydedildi.'); onBack(); }
    catch (x) { setErr(textOf(x)); setBusy(false); }
  };
  return (
    <Page title="Keşfet tercihleri" onBack={onBack} foot={<>{err && <p className="hata" role="alert">{err}</p>}<Button busy={busy} onClick={save}>Kaydet</Button></>}>
      <div className="ic form">
        <div className="alan ilk-alan"><span>Kimleri görmek istiyorsun?</span><div className="secmeli">
          <button type="button" className="cip" aria-pressed={!want.length} onClick={() => setWant([])}>Herkes</button>
          {Object.entries(WANTS).map(([k, t]) => <button type="button" className="cip" key={k} aria-pressed={want.includes(k)} onClick={() => setWant(want.includes(k) ? want.filter((x) => x !== k) : [...want, k])}>{t}</button>)}</div></div>
        <div className="alan"><span>Yaş aralığı <em>{min === 18 && max >= TOP ? 'her yaş' : max >= TOP ? `${min} ve üstü` : `${min} - ${max}`}</em></span>
          <label className="surgu">En küçük<input type="range" min={18} max={TOP} value={min} onChange={(e) => { const v = +e.target.value; setMin(v); if (v > max) setMax(v); }} /></label>
          <label className="surgu">En büyük<input type="range" min={18} max={TOP} value={max} onChange={(e) => { const v = +e.target.value; setMax(v); if (v < min) setMin(v); }} /></label></div>
        <div className="alan"><span>Senin cinsiyetin</span><div className="secmeli">
          {Object.entries(GENDERS).map(([k, t]) => <button type="button" className="cip" key={k} aria-pressed={gender === k} onClick={() => setGender(k)}>{t}</button>)}
          <button type="button" className="cip" aria-pressed={!gender} onClick={() => { setGender(null); setShow(false); }}>Belirtmek istemiyorum</button></div>
          {!gender && <small>Belirtmezsen yalnızca “Herkes” seçenlere çıkarsın.</small>}</div>
        {gender && <label className="onay"><input type="checkbox" checked={show} onChange={(e) => setShow(e.target.checked)} /><span>Cinsiyetim profilimde görünsün</span></label>}
        {sensitive && <label className="onay riza"><input type="checkbox" checked={ok} onChange={(e) => { setOk(e.target.checked); setErr(''); }} /><span>Cinsiyet ve tercih bilgimin keşfette kimlerin birbirini göreceğini belirlemek için işlenmesine açık rıza veriyorum. “Herkes” ve “Belirtmek istemiyorum” seçersem silinir.</span></label>}
        <p className="ipucu">Kimleri görmek istediğin kimseye gösterilmez. Tercih iki taraflı çalışır: birbirinizin seçimine uyuyorsanız karşılaşırsınız. Şehir sohbeti ve mekân sayfaları bundan etkilenmez.</p>
      </div>
    </Page>
  );
}
