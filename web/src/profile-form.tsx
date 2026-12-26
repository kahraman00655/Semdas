import React, { useEffect, useRef, useState } from 'react';
import { codeOf, textOf } from './errors';
import { prepare } from './image';
import { isAndroid } from './native';
import type { Backend, Me } from './types';
import { Button, Icon } from './ui';
import { Legal } from './legal';

export function PhotoPicker({ api, userId, value, onChange, max, sortable, onBusy }: { onBusy?(on: boolean): void; api: Backend; userId: string; value: string[]; onChange(p: string[]): void; max: number; sortable?: boolean }) {
  const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  // Yüklenemeyenler elde kalır: bağlantı gelince yeniden seçmeden denenir.
  const [left, setLeft] = useState<File[]>([]); const [step, setStep] = useState('');
  const now = useRef(value); now.current = value;   // Yükleme sürerken silinen fotoğraf geri gelmesin.
  const send = async (files: File[]) => {
    setBusy(true); onBusy?.(true); setErr(''); setLeft([]);
    for (let i = 0; i < files.length; i++) {
      if (files.length > 1) setStep(`${files.length} fotoğraftan ${i + 1}. yükleniyor`);
      try { const big = await prepare(files[i]!); const path = await api.upload(userId, big, await prepare(big, 240, 0.78)); onChange(now.current = [...now.current, path]); }
      catch (x) { setErr(textOf(x)); if (codeOf(x) === 'image') continue; setLeft(files.slice(i)); break; }
    }
    setBusy(false); setStep(''); onBusy?.(false);
  };
  const add = (e: React.ChangeEvent<HTMLInputElement>) => { const files = [...(e.target.files ?? [])].slice(0, max - value.length); e.target.value = ''; if (files.length) send(files); };
  return (
    <div>
      <div className="fotolar">
        {value.map((p, i) => <div className="foto" key={p}><img src={api.photoUrl(p)} alt={`Fotoğraf ${i + 1}`} /><button type="button" className="sil" aria-label={`Fotoğraf ${i + 1}, kaldır`} onClick={() => onChange(value.filter((x) => x !== p))}><Icon n="carpi" size={16} /></button>
          {sortable && (i === 0 ? <span className="ana-foto">Ana fotoğraf</span> : <button type="button" className="one-al" aria-label={`Fotoğraf ${i + 1}, bir öne al`} onClick={() => { const v = [...value]; [v[i - 1], v[i]] = [v[i]!, v[i - 1]!]; onChange(v); }}><Icon n="geri" size={16} />Öne al</button>)}</div>)}
        {value.length < max && isAndroid && !busy && <label className="foto ekle"><input type="file" accept="image/jpeg" capture="environment" onChange={add} aria-label="Fotoğraf çek" /><Icon n="kamera" size={28} /></label>}
        {value.length < max && <label className="foto ekle"><input type="file" accept="image/jpeg,image/png,image/webp" multiple={max - value.length > 1} onChange={add} disabled={busy} aria-label="Fotoğraf ekle" />{busy ? <span className="donen" /> : <Icon n="arti" size={28} />}</label>}
      </div>
      {step && <small role="status">{step}</small>}{err && <p className="hata" role="alert">{err}</p>}{left.length > 0 && !busy && <Button kind="ikincil" onClick={() => send(left)}>{left.length > 1 ? `Kalan ${left.length} fotoğrafı yeniden dene` : 'Fotoğrafı yeniden dene'}</Button>}
    </div>
  );
}

// İlk profil doldurulurken telefon uygulamayı kapatırsa (kamera açıkken sık olur) yazılanlar kaybolmasın.
const DRAFT = 'semtdas.taslak';
const readDraft = (id: string) => { try { const d = JSON.parse(localStorage.getItem(DRAFT) || 'null'); return d?.id === id ? d : null; } catch { return null; } };
const dropDraft = () => { try { localStorage.removeItem(DRAFT); } catch { /* özel mod */ } };

export function ProfileForm({ api, me, onSaved, onCancel }: { api: Backend; me: Me; onSaved(m: Me): void; onCancel?(): void }) {
  const old = me.profile; const [d] = useState(() => (old ? null : readDraft(me.id)));
  const [photos, setPhotos] = useState<string[]>(old?.photos ?? d?.photos ?? []); const [name, setName] = useState(old?.name ?? d?.name ?? '');
  const [birth, setBirth] = useState(old?.birth_date ?? d?.birth ?? ''); const [bio, setBio] = useState(old?.bio ?? d?.bio ?? ''); const [loading, setLoading] = useState(false);
  useEffect(() => { if (old || api.demo) return; try { localStorage.setItem(DRAFT, JSON.stringify({ id: me.id, photos, name, birth, bio })); } catch { /* özel mod */ } }, [photos, name, birth, bio]);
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
      if (!old) dropDraft();
      onSaved(m);
    } catch (x) { setErr(textOf(x)); setBusy(false); }
  };
  if (legal) return <Legal page={legal} onBack={() => setLegal('')} />;
  return (
    <form className={'form' + (old ? '' : ' tam')} onSubmit={save}>
      {!old && <h1>Profilini oluştur</h1>}
      <div className="alan"><span>Fotoğraflar <em>en az 1, en fazla 6</em></span><PhotoPicker api={api} userId={me.id} value={photos} onChange={setPhotos} max={6} sortable onBusy={setLoading} />{photos.length > 0 && photos.length < 3 && <small>Yüzünün net göründüğü 3 fotoğraf, tek fotoğrafa göre çok daha fazla eşleşme getiriyor.</small>}</div>
      <label className="alan">Ad<input required minLength={2} maxLength={30} autoComplete="given-name" value={name} onChange={(e) => setName(e.target.value)} /></label>
      {!old && <label className="alan">Doğum tarihi<input type="date" required min="1900-01-01" max={new Date().toLocaleDateString('sv')} value={birth} onChange={(e) => setBirth(e.target.value)} /><small>Yalnızca yaşın görünür. Sonradan değiştirilemez.</small></label>}
      <label className="alan">Hakkında<textarea required rows={4} maxLength={300} placeholder="Nerelerde takılırsın, neyi seversin?" value={bio} onChange={(e) => setBio(e.target.value)} /><small>{bio.trim().length}/300</small></label>
      {!old && <label className="onay"><input type="checkbox" checked={ok} onChange={(e) => setOk(e.target.checked)} /><span>18 yaşından büyüğüm; <button type="button" className="bag" onClick={() => setLegal('kosullar')}>kullanım koşullarını</button> kabul ediyorum ve <button type="button" className="bag" onClick={() => setLegal('gizlilik')}>gizlilik metnini</button> okudum.</span></label>}
      {err && <p className="hata" role="alert">{err}</p>}
      <Button type="submit" busy={busy} disabled={loading}>{loading ? 'Fotoğraf yükleniyor' : old ? 'Değişiklikleri kaydet' : 'Profili oluştur'}</Button>
      {onCancel && <Button kind="duz" onClick={() => { dropDraft(); onCancel(); }}>Vazgeç</Button>}
    </form>
  );
}
