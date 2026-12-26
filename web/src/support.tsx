import React, { useEffect, useState } from 'react';
import { textOf } from './errors';
import { useInvite } from './hood';
import { PROVINCES, REPORT_KIND } from './lists';
import { Legal } from './legal';
import { about, bridgeNotice, useNotice } from './native';
import { logError } from './report';
import { useDelete, useExport } from './settings';
import type { Appeal, OwnerStats } from './types';
import { Button, Confirm, Empty, Failed, Icon, Loading, Page, reasonText, Sheet, useApp, useLoad } from './ui';

const day = (iso: string) => new Date(iso).toLocaleDateString('tr-TR', { day: 'numeric', month: 'long' });

/** İtiraz metni. Hesap kapatmada notice boş kalır. */
export function AppealForm({ notice, onSent }: { notice?: number; onSent(): void }) {
  const { call } = useApp(); const [text, setText] = useState(''); const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const send = async () => { setBusy(true); setErr(''); try { await call('appeal', { p_text: text, p_notice: notice ?? null }); onSent(); } catch (e) { setErr(textOf(e)); setBusy(false); } };
  return <><label className="alan">İtirazın<textarea rows={4} maxLength={1000} value={text} onChange={(e) => setText(e.target.value)} /><small>Kararın neden yanlış olduğunu anlat. Karar başına bir kez itiraz edebilirsin; bir insan okur.</small></label>
    {err && <p className="hata" role="alert">{err}</p>}<Button busy={busy} disabled={text.trim().length < 10} onClick={send}>İtirazı gönder</Button></>;
}

export function Banned() {
  const { me, api, setMe, call } = useApp(); const save = useExport(); const remove = useDelete(); const [sure, setSure] = useState(false); const ban = me.ban;
  return (
    <div className="kaydir"><div className="ic kapali"><h1>Hesabın kapatıldı</h1>
      <p className="metin">{ban?.reason ? <>Bir moderatör şikayeti inceledi. Neden: <b>{reasonText(ban.reason)}</b>.</> : 'Topluluk kurallarını ihlal ettiği için bu hesap kullanılamıyor.'} Profilin kimseye görünmüyor.</p>
      {!ban?.appeal ? <AppealForm onSent={async () => setMe(await call('me'))} /> : ban.appeal.open ? <div className="kutu"><b>İtirazın inceleniyor</b><p>{day(ban.appeal.at)} tarihinde aldık. Sonuç bu ekranda görünür. O zamana kadar fotoğrafların ve mesajların silinmez.</p></div>
        : <div className="kutu"><b>İtirazın kabul edilmedi</b><p>{ban.appeal.answer ?? 'Karar yeniden incelendi ve değişmedi.'}</p></div>}
      <div className="ikili"><Button kind="ikincil" onClick={save}>Verilerimi indir</Button><Button kind="ikincil" onClick={() => api.signOut()}>Çıkış yap</Button></div><Button kind="duz" onClick={() => setSure(true)}>Hesabımı sil</Button></div>
      {sure && <Confirm title="Hesabın silinsin mi?" text="Bütün verilerin kalıcı olarak silinir. Aynı e-postayla yeniden kayıt olamazsın." action="Hesabımı sil" onYes={remove} onClose={() => setSure(false)} />}</div>
  );
}

/** Şehri henüz açılmamış kişi hangi ili beklediğini söyler. */
export function CityWish() {
  const { call, toast } = useApp(); const invite = useInvite(); const [wish, , setWish] = useLoad<{ plate: number; count: number } | 'yok'>(() => call('wish_city', { p_plate: null }).then((x) => x ?? 'yok'), []); const [edit, setEdit] = useState(false);
  const pick = async (plate: number) => { try { setWish(await call('wish_city', { p_plate: plate })); setEdit(false); } catch (e) { toast(textOf(e)); } };
  if (!wish) return null; const have = wish !== 'yok' && !edit ? wish : null;
  return (
    <div className="kutu sehir-istek">{have ? <><b>{PROVINCES[have.plate - 1]} listesindesin</b><p>{have.count > 1 ? `Seninle birlikte ${have.count.toLocaleString('tr-TR')} kişi bekliyor.` : 'Bu ili isteyen ilk kişisin.'}</p><div className="ikili"><Button kind="ikincil" onClick={() => setEdit(true)}>Değiştir</Button><Button onClick={invite}>Birini çağır</Button></div></>
      : <><b>Şehrin henüz açık değil mi?</b><p>Hangi şehri açacağımıza isteklere bakarak karar veriyoruz.</p><label className="alan">İlin<select value="" onChange={(e) => pick(Number(e.target.value))}><option value="" disabled>Seç</option>{PROVINCES.map((name, i) => [name, i + 1] as const).sort((a, b) => a[0].localeCompare(b[0], 'tr')).map(([name, plate]) => <option key={plate} value={plate}>{name}</option>)}</select></label></>}</div>
  );
}

export function NoticePage({ onBack }: { onBack(): void }) {
  const { api, toast } = useApp(); const state = useNotice(); const [busy, setBusy] = useState(false); const on = state === 'acik' || state === 'engelli';
  const flip = async () => { setBusy(true); try { if (on) { bridgeNotice.off(); await api.noticeOff(); } else await bridgeNotice.on(api); } catch (e) { toast(textOf(e)); } setBusy(false); };
  return (
    <Page title="Bildirimler" onBack={onBack}><div className="ic">
      <ul className="liste ayarlar basta"><li><label><span className="orta"><b>Uygulama kapalıyken haber ver</b><small>Yeni mesaj, yeni eşleşme, şehir sohbetinde adının geçmesi ve yaklaşan buluşma.</small></span><input type="checkbox" role="switch" checked={on} disabled={busy} onChange={flip} /></label></li></ul>
      {state === 'engelli' && <div className="kutu"><b>Telefonun bildirimleri engelliyor</b><p>Semtdaş’ın bildirim izni kapalı. Ayarlardan açınca çalışır.</p><Button onClick={() => bridgeNotice.settings()}>Bildirim ayarını aç</Button></div>}
      {state === 'acik' && <Button kind="ikincil" onClick={() => bridgeNotice.test()}>Deneme bildirimi gönder</Button>}
      <p className="ipucu">Bildirimde ad ya da mesaj metni yazmaz; telefonuna bakan biri kimle konuştuğunu göremez.</p>
      <p className="ipucu">Telefon yaklaşık 15 dakikada bir sorar, haber o kadar gecikebilir. Pil tasarrufu açıksa daha uzun sürebilir.</p></div></Page>
  );
}
const LATER = 'semtdas.bildirim-sonra';
/** Eşleşmesi olan ama bildirimi kapalı olana sohbet listesinde bir kez önerilir. */
export function NoticeOffer() {
  const { api, toast } = useApp(); const state = useNotice(); const [hidden, hide] = useState(() => { try { return !!localStorage.getItem(LATER); } catch { return false; } });
  const later = () => { try { localStorage.setItem(LATER, '1'); } catch { /* özel mod */ } hide(true); };
  if (state !== 'kapali' || hidden) return null;
  return <div className="kutu"><b>Mesaj gelince haber verelim mi?</b><p>Uygulama kapalıyken de haberin olur. Bildirimde ad ve mesaj yazmaz.</p><div className="ikili"><Button kind="ikincil" onClick={later}>Şimdi değil</Button><Button onClick={() => bridgeNotice.on(api).then(later, (e) => toast(textOf(e)))}>Haber ver</Button></div></div>;
}

export function HelpPage({ onBack }: { onBack(): void }) {
  const { call, toast } = useApp(); const [kind, setKind] = useState<'sorun' | 'oneri'>('sorun'); const [text, setText] = useState(''); const [busy, setBusy] = useState(false); const [err, setErr] = useState(''); const info = about();
  const send = async () => { setBusy(true); setErr(''); try { await call('send_feedback', { p_kind: kind, p_text: text, p_device: info.line }); toast('Aldık, teşekkürler.'); onBack(); } catch (e) { setErr(textOf(e)); setBusy(false); } };
  return (
    <Page title="Yardım ve öneri" onBack={onBack}><div className="ic">
      <div className="secmeli basta">{([['sorun', 'Bir şey çalışmıyor'], ['oneri', 'Önerim var']] as const).map(([k, t]) => <button type="button" className="cip" key={k} aria-pressed={kind === k} onClick={() => setKind(k)}>{t}</button>)}</div>
      <label className="alan">{kind === 'sorun' ? 'Ne oldu?' : 'Önerin'}<textarea rows={5} maxLength={1000} placeholder={kind === 'sorun' ? 'Hangi ekrandaydın, neye dokundun, ne oldu?' : ''} value={text} onChange={(e) => setText(e.target.value)} /><small>Yanında gider: {info.line}</small></label>
      {err && <p className="hata" role="alert">{err}</p>}<Button busy={busy} disabled={text.trim().length < 5} onClick={send}>Gönder</Button>
      <p className="ipucu">Bir kişiyi ya da içeriği bildirmek için o profilin, mesajın ya da fotoğrafın yanındaki “Şikayet et”i kullan. Tehlikedeysen 112’yi ara.</p></div></Page>
  );
}

export function AboutPage({ onBack }: { onBack(): void }) {
  const [page, setPage] = useState('');
  return (
    <Page title="Hakkında ve yasal" onBack={onBack}><div className="ic"><p className="metin">Semtdaş {about().version}</p>
      <ul className="liste">{([['gizlilik', 'Gizlilik'], ['kosullar', 'Kullanım koşulları'], ['cocuk-guvenligi', 'Çocuk güvenliği ve bildirim'], ['lisanslar', 'Telif ve lisanslar']] as const).map(([k, t]) => <li key={k}><button type="button" onClick={() => setPage(k)}><span className="orta"><b>{t}</b></span><Icon n="ileri" size={18} /></button></li>)}</ul></div>
      {page && <Legal page={page} onBack={() => setPage('')} />}</Page>
  );
}

export function SessionPage({ onBack }: { onBack(): void }) {
  const { api, toast } = useApp(); const [pw, setPw] = useState(''); const [busy, setBusy] = useState(''); const [err, setErr] = useState('');
  const run = async (what: string, f: () => Promise<void>, done: string) => { setBusy(what); setErr(''); try { await f(); setPw(''); toast(done); } catch (e) { setErr(textOf(e)); } setBusy(''); };
  return (
    <Page title="Şifre ve oturumlar" onBack={onBack}><form className="ic" onSubmit={(e) => { e.preventDefault(); if (busy) return; if (pw.length < 8) return setErr('Şifre en az 8 karakter olmalı.'); run('pw', () => api.setPassword(pw), 'Şifren değişti.'); }}>
      <label className="alan ilk-alan">Yeni şifre<input type="password" autoComplete="new-password" value={pw} onChange={(e) => setPw(e.target.value)} /><small>En az 8 karakter.</small></label>{err && <p className="hata" role="alert">{err}</p>}<Button type="submit" busy={busy === 'pw'} disabled={!pw}>Şifreyi değiştir</Button>
      <h3 className="baslik">Diğer telefonlar</h3><p className="metin">Telefonunu kaybettiysen ya da başka yerde açık bıraktıysan oradaki oturumu kapat. Bu telefonda açık kalırsın.</p><Button kind="ikincil" busy={busy === 'out'} onClick={() => run('out', () => api.signOutOthers(), 'Diğer telefonlardaki oturumlar kapandı.')}>Diğerlerinden çıkış yap</Button></form></Page>
  );
}

/** Çok eski sürüm: sunucuyla artık anlaşamıyor. */
export const UpdateScreen = () => <div className="bos tam"><h2>Güncelleme gerekli</h2><p>Bu sürüm artık çalışmıyor. Play Store’dan güncelleyince kaldığın yerden devam edersin.</p><Button onClick={() => { location.href = 'market://details?id=com.semtdas.app'; }}>Güncelle</Button></div>;

/** Beklenmedik hatada boş ekran yerine çıkış yolu. */
export class Catch extends React.Component<{ children: React.ReactNode }, { broken: boolean }> {
  state = { broken: false };
  static getDerivedStateFromError() { return { broken: true }; }
  componentDidCatch(e: unknown) { logError(e); }
  render() { return this.state.broken ? <div className="app"><div className="bos tam"><h2>Bir sorun oluştu</h2><p>Hatayı kaydettik. Uygulamayı yeniden açınca kaldığın yerden devam edebilirsin.</p><Button onClick={() => location.reload()}>Yeniden aç</Button></div></div> : this.props.children; }
}

/* ───────── Yönetim ───────── */

export function OwnerPage({ onBack }: { onBack(): void }) {
  const { call, api, toast } = useApp(); const [s, reload, , failed] = useLoad<OwnerStats>(() => call('mod_stats'), []);
  // Kapatılalı 30 gün olmuş hesapların fotoğraf dosyaları burada temizlenir.
  useEffect(() => { call<string[]>('mod_expired_files').then((f) => (f.length ? api.removeFiles(f) : undefined)).catch(() => {}); }, []);
  const n = (x: number) => x.toLocaleString('tr-TR');
  return (
    <Page title="Durum" onBack={onBack}>{failed ? <Failed text={failed} onRetry={reload} /> : !s ? <Loading /> : <div className="ic">
      <div className="sayilar">{([[s.people, 'üye'], [s.new7, 'yeni üye, 7 gün'], [s.day, 'kişi açtı, 24 saat'], [s.week, 'kişi açtı, 7 gün'], [s.checkins7, 'check-in, 7 gün'], [s.matches7, 'eşleşme, 7 gün'], [s.messages7, 'özel mesaj, 7 gün'], [s.reports + s.verifications + s.appeals, 'bekleyen inceleme']] as [number, string][]).map(([v, t]) => <p key={t}><b className="plaka">{n(v)}</b>{t}</p>)}</div>
      {s.oldest && <p className="ipucu">En eski şikayet {day(s.oldest)} tarihinden beri bekliyor.</p>}
      <h3 className="baslik">En çok istenen şehirler</h3>{s.wishes.length ? <ol className="sirali">{s.wishes.map((w) => <li key={w.plate}>{PROVINCES[w.plate - 1]}<b>{n(w.count)}</b></li>)}</ol> : <p className="metin soluk">Henüz istek yok.</p>}
      <h3 className="baslik">Yardım ve öneri</h3>{s.feedback.length ? s.feedback.map((f) => <div className="sikayet" key={f.id}><b>{f.kind === 'sorun' ? 'Sorun' : 'Öneri'}: {f.name}</b><p>{f.body}</p><small>{f.device}, {day(f.at)}</small><Button kind="ikincil" onClick={async () => { try { await call('mod_feedback_done', { p_id: f.id }); reload(); } catch (e) { toast(textOf(e)); } }}>Tamamlandı</Button></div>) : <p className="metin soluk">Bekleyen yok.</p>}
      <h3 className="baslik">Uygulama hataları</h3>{s.errors.length ? s.errors.map((e) => <div className="sikayet" key={e.text}><p className="hata-metni">{e.text}</p><small>{n(e.n)} kez, {e.device}</small></div>) : <p className="metin soluk">Son 30 günde hata yok.</p>}</div>}</Page>
  );
}

export function AppealsPage({ onBack }: { onBack(): void }) {
  const { call, api, toast } = useApp(); const [list, reload, , failed] = useLoad<Appeal[]>(() => call('mod_appeals'), []); const [open, setOpen] = useState<{ a: Appeal; yes: boolean } | null>(null); const [text, setText] = useState(''); const [busy, setBusy] = useState(false);
  const decide = async () => { setBusy(true); try { const f = await call<string[]>('mod_decide_appeal', { p_id: open!.a.id, p_accept: open!.yes, p_answer: text }); if (f.length) await api.removeFiles(f); toast('Karar gönderildi.'); setOpen(null); setText(''); reload(); } catch (e) { toast(textOf(e)); } setBusy(false); };
  return (
    <Page title="İtirazlar" onBack={onBack}>{failed ? <Failed text={failed} onRetry={reload} /> : !list ? <Loading /> : !list.length ? <Empty title="Bekleyen itiraz yok" text="Yeni itirazlar burada görünür." /> : <div className="ic">{list.map((a) => (
      <div className="sikayet" key={a.id}><b>{a.name}: {a.ban ? 'hesap kapatma' : (REPORT_KIND[a.kind ?? ''] ?? 'içerik') + ' kaldırma'}</b><small>{a.reason && `Neden: ${reasonText(a.reason)}, `}{day(a.at)}</small><p>“{a.body}”</p>
        <div className="kanit">{a.details && <p>Şikayet notu: {a.details}</p>}{(a.evidence?.bio || a.evidence?.comment || a.evidence?.body || a.evidence?.name) && <p>{a.evidence.bio ?? a.evidence.comment ?? a.evidence.body ?? a.evidence.name}</p>}{(a.evidence?.photos ?? []).map((x: string) => <img key={x} src={api.photoUrl(x)} alt="Şikayet edilen fotoğraf" />)}</div>
        <div className="ikili"><Button kind="ikincil" onClick={() => setOpen({ a, yes: false })}>Karar doğru</Button><Button onClick={() => setOpen({ a, yes: true })}>{a.ban ? 'Hesabı aç' : 'Haklı'}</Button></div></div>))}</div>}
      {open && <Sheet title={open.yes ? 'İtiraz kabul ediliyor' : 'İtiraz reddediliyor'} onClose={() => setOpen(null)}><label className="alan">Kişiye açıklama (isteğe bağlı)<textarea rows={3} maxLength={500} value={text} onChange={(e) => setText(e.target.value)} /></label>{!open.yes && open.a.ban && <p className="ipucu">Hesabın fotoğrafları kalıcı olarak silinir.</p>}<Button busy={busy} onClick={decide}>Kararı gönder</Button></Sheet>}</Page>
  );
}
