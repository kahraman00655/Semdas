import React, { useState } from 'react';
import { textOf } from './errors';
import { prepare } from './image';
import type { Me } from './types';
import { Button, Confirm, Empty, Failed, Icon, Loading, Page, useApp, useLoad } from './ui';

// 16 birleşim: hazır bir fotoğrafta denk gelmesi zor, ama çekmesi kolay pozlar.
export const GESTURES = ['Bir', 'İki', 'Üç', 'Dört'].flatMap((n) => ['çenene', 'yanağına', 'alnına', 'kulağına'].map((y) => `${n} parmağını ${y} değdir`));
export const VERIFY = { approved: 'Onaylı', pending: 'İnceleniyor', rejected: 'Onaylanmadı, yeniden dene', stale: 'Yeni fotoğraf ekledin, yeniden onayla' };
export const Verified = ({ on }: { on?: boolean }) => (on ? <span className="onayli" role="img" aria-label="Fotoğrafları onaylı"><Icon n="onay" size={14} /></span> : null);

export function VerifyPage({ onBack }: { onBack(): void }) {
  const { api, call, me, setMe, toast } = useApp(); const [pose, setPose] = useState<number | null>(null); const [busy, setBusy] = useState(false); const [err, setErr] = useState(''); const [drop, setDrop] = useState(false);
  const status = me.verify?.status;
  const refresh = async () => setMe(await call<Me>('me'));
  const start = async () => { setBusy(true); setErr(''); try { setPose((await call<{ gesture: number }>('start_verification')).gesture); } catch (e) { setErr(textOf(e)); } setBusy(false); };
  const shoot = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const f = e.target.files?.[0]; e.target.value = ''; if (!f) return; setBusy(true); setErr('');
    try { const path = await api.uploadSelfie(me.id, await prepare(f, 1000)); try { await call('submit_verification', { p_path: path }); } catch (x) { api.removeSelfies([path]).catch(() => {}); throw x; } setPose(null); await refresh(); toast('Çekimin gönderildi.'); } catch (x) { setErr(textOf(x)); }
    setBusy(false);
  };
  const cancel = async () => { try { const files = await call<string[]>('cancel_verification'); if (files.length) api.removeSelfies(files).catch(() => {}); await refresh(); } catch (e) { toast(textOf(e)); } setDrop(false); };
  return (
    <Page title="Fotoğraf onayı" onBack={onBack}><div className="ic">
      {status === 'approved' ? <><p className="metin"><b>Fotoğrafların onaylı.</b> Adının yanında onay işareti görünüyor. Profiline yeni fotoğraf eklersen yeniden onay gerekir.</p><Button kind="ikincil" onClick={() => setDrop(true)}>Onayı kaldır</Button></>
        : status === 'pending' ? <><p className="metin"><b>İnceleniyor.</b> Bir moderatör çekimini profil fotoğraflarınla karşılaştıracak. Sonuç burada görünür.</p><Button kind="ikincil" onClick={() => setDrop(true)}>İsteği geri çek</Button></>
        : pose !== null ? <><p className="metin">Bu pozla, yüzün net görünecek şekilde bir özçekim yap:</p><p className="soru-buyuk plaka">{GESTURES[pose]}</p>
            <label className={'dugme ana cekim' + (busy ? ' mesgul' : '')}>{busy ? <span className="donen" /> : <><Icon n="kamera" />Çek ve gönder</>}<input type="file" accept="image/jpeg" capture="user" disabled={busy} onChange={shoot} aria-label="Özçekim yap" /></label><p className="ipucu">15 dakika içinde göndermelisin.</p></>
        : <>{status === 'rejected' && <p className="metin"><b>Onaylanmadı.</b> Yüzün net görünmüyor ya da istenen poz yoktu. Yeniden deneyebilirsin.</p>}{status === 'stale' && <p className="metin"><b>Profiline yeni fotoğraf ekledin,</b> bu yüzden onay işareti kalktı.</p>}
            <p className="metin">Senden bir poz isteyeceğiz. Çekimini bir moderatör profil fotoğraflarınla gözüyle karşılaştırır; uyuyorsa adının yanında onay işareti çıkar.</p>
            <p className="metin soluk">Çekim kimseye gösterilmez, yüz tanıma kullanılmaz ve karar verilince silinir. İsteğe bağlıdır.</p><Button busy={busy} onClick={start}>Başla</Button></>}
      {err && <p className="hata" role="alert">{err}</p>}</div>
      {drop && <Confirm title={status === 'approved' ? 'Onay kaldırılsın mı?' : 'İstek geri çekilsin mi?'} text={status === 'approved' ? 'Adının yanındaki işaret kalkar.' : 'Çekimin silinir.'} action={status === 'approved' ? 'Onayı kaldır' : 'Geri çek'} onYes={cancel} onClose={() => setDrop(false)} />}
    </Page>
  );
}

type Item = { user_id: string; name: string; age: number; gesture: number; path: string; photos: string[] };
function Selfie({ path }: { path: string }) { const { api } = useApp(); const [url] = useLoad<string>(() => api.selfieUrl(path), [path]); return url ? <img src={url} alt="Onay çekimi" /> : <span className="donen" />; }
/** Moderatör: çekim ile profil fotoğrafları yan yana. */
export function VerifyQueue({ onBack }: { onBack(): void }) {
  const { api, call, toast } = useApp(); const [list, reload, setList, failed] = useLoad<Item[]>(() => call('mod_verifications'), []);
  const act = async (v: Item, ok: boolean) => { try { const files = await call<string[]>('mod_verify', { p_user: v.user_id, p_ok: ok }); api.removeSelfies(files).catch(() => {}); setList(list!.filter((x) => x.user_id !== v.user_id)); toast(ok ? 'Onaylandı.' : 'Reddedildi.'); } catch (e) { toast(textOf(e)); } };
  return (
    <Page title="Fotoğraf onayları" onBack={onBack}>{failed ? <Failed text={failed} onRetry={reload} /> : !list ? <Loading /> : !list.length ? <Empty title="Bekleyen onay yok" text="Yeni istekler burada görünür." /> : <div className="ic">{list.map((v) => (
      <div className="sikayet" key={v.user_id}><b>{v.name}, {v.age}</b><small>İstenen poz: {GESTURES[v.gesture]}</small><div className="kanit"><p>Çekim</p><Selfie path={v.path} /><p>Profil fotoğrafları</p>{v.photos.map((x) => <img key={x} src={api.photoUrl(x)} alt="Profil fotoğrafı" />)}</div>
        <div className="ikili"><Button kind="ikincil" onClick={() => act(v, false)}>Uymuyor</Button><Button onClick={() => act(v, true)}>Aynı kişi, onayla</Button></div></div>))}</div>}</Page>
  );
}
