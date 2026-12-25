import React, { useState } from 'react';
import { textOf } from './errors';
import { prepare } from './image';
import { isAndroid } from './native';
import type { Backend, Me } from './types';
import { Button, Icon } from './ui';
import { Legal } from './me';

export function PhotoPicker({ api, userId, value, onChange, max, sortable }: { api: Backend; userId: string; value: string[]; onChange(p: string[]): void; max: number; sortable?: boolean }) {
  const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const add = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const files = [...(e.target.files ?? [])].slice(0, max - value.length); e.target.value = '';
    if (!files.length) return;
    setBusy(true); setErr('');
    const done = [...value];
    try { for (const f of files) { const big = await prepare(f); done.push(await api.upload(userId, big, await prepare(big, 240, 0.78))); onChange([...done]); } } catch (x) { setErr(textOf(x)); }
    setBusy(false);
  };
  return (
    <div>
      <div className="fotolar">
        {value.map((p, i) => <div className="foto" key={p}><img src={api.photoUrl(p)} alt={`Fotoğraf ${i + 1}`} /><button type="button" className="sil" aria-label={`Fotoğraf ${i + 1}, kaldır`} onClick={() => onChange(value.filter((x) => x !== p))}><Icon n="carpi" size={16} /></button>
          {sortable && (i === 0 ? <span className="ana-foto">Ana fotoğraf</span> : <button type="button" className="one-al" aria-label={`Fotoğraf ${i + 1}, bir öne al`} onClick={() => { const v = [...value]; [v[i - 1], v[i]] = [v[i]!, v[i - 1]!]; onChange(v); }}><Icon n="geri" size={16} />Öne al</button>)}</div>)}
        {value.length < max && isAndroid && !busy && <label className="foto ekle"><input type="file" accept="image/jpeg" capture="environment" onChange={add} aria-label="Fotoğraf çek" /><Icon n="kamera" size={28} /></label>}
        {value.length < max && <label className="foto ekle"><input type="file" accept="image/jpeg,image/png,image/webp" multiple={max - value.length > 1} onChange={add} disabled={busy} aria-label="Fotoğraf ekle" />{busy ? <span className="donen" /> : <Icon n="arti" size={28} />}</label>}
      </div>
      {err && <p className="hata" role="alert">{err}</p>}
    </div>
  );
}

export function ProfileForm({ api, me, onSaved, onCancel }: { api: Backend; me: Me; onSaved(m: Me): void; onCancel?(): void }) {
  const old = me.profile;
  const [photos, setPhotos] = useState(old?.photos ?? []); const [name, setName] = useState(old?.name ?? '');
  const [birth, setBirth] = useState(old?.birth_date ?? ''); const [bio, setBio] = useState(old?.bio ?? '');
  const [ok, setOk] = useState(false); const [busy, setBusy] = useState(false); const [err, setErr] = useState(''); const [legal, setLegal] = useState('');
  const save = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!photos.length) return setErr('En az 1 fotoğraf ekle.');
    if (bio.trim().length < 10) return setErr('Hakkında kısmına en az 10 karakter yaz.');
    if (!old && !ok) return setErr('Devam etmek için koşulları kabul etmelisin.');
    setBusy(true); setErr('');
    try {
      const m = await api.rpc<Me>('save_profile', { p_name: name, p_birth_date: birth, p_bio: bio, p_photos: photos, p_accept_terms: ok });
      const gone = (old?.photos ?? []).filter((p) => !photos.includes(p));
      if (gone.length) api.removeFiles(gone).catch(() => {});
      onSaved(m);
    } catch (x) { setErr(textOf(x)); setBusy(false); }
  };
  if (legal) return <Legal page={legal} onBack={() => setLegal('')} />;
  return (
    <form className={'form' + (old ? '' : ' tam')} onSubmit={save}>
      {!old && <h1>Profilini oluştur</h1>}
      <div className="alan"><span>Fotoğraflar <em>en az 1, en fazla 6</em></span><PhotoPicker api={api} userId={me.id} value={photos} onChange={setPhotos} max={6} sortable />{photos.length > 0 && photos.length < 3 && <small>Yüzünün net göründüğü 3 fotoğraf, tek fotoğrafa göre çok daha fazla eşleşme getiriyor.</small>}</div>
      <label className="alan">Ad<input required minLength={2} maxLength={30} autoComplete="given-name" value={name} onChange={(e) => setName(e.target.value)} /></label>
      {!old && <label className="alan">Doğum tarihi<input type="date" required min="1900-01-01" max={new Date().toLocaleDateString('sv')} value={birth} onChange={(e) => setBirth(e.target.value)} /><small>Yalnızca yaşın görünür. Sonradan değiştirilemez.</small></label>}
      <label className="alan">Hakkında<textarea required rows={4} maxLength={300} placeholder="Nerelerde takılırsın, neyi seversin?" value={bio} onChange={(e) => setBio(e.target.value)} /><small>{bio.trim().length}/300</small></label>
      {!old && <label className="onay"><input type="checkbox" checked={ok} onChange={(e) => setOk(e.target.checked)} /><span>18 yaşından büyüğüm; <button type="button" className="bag" onClick={() => setLegal('kosullar')}>kullanım koşullarını</button> kabul ediyorum ve <button type="button" className="bag" onClick={() => setLegal('gizlilik')}>gizlilik metnini</button> okudum.</span></label>}
      {err && <p className="hata" role="alert">{err}</p>}
      <Button type="submit" busy={busy}>{old ? 'Değişiklikleri kaydet' : 'Profili oluştur'}</Button>
      {onCancel && <Button kind="duz" onClick={onCancel}>Vazgeç</Button>}
    </form>
  );
}
