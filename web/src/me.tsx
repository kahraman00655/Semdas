import React, { useState } from 'react';
import { textOf } from './errors';
import { DetailsForm, missing } from './details';
import { FiltersPage, filterText } from './filters';
import { ProfileForm } from './profile-form';
import { REPORT_KIND } from './lists';
import { SafetyPage } from './safety';
import { ReportsPage, useInvite } from './hood';
import { VERIFY, Verified, VerifyPage, VerifyQueue } from './verify';
import { HistoryPage, LookPage, modeText, StatusSheet, useExport, VisibilityPage } from './settings';
import type { Report } from './types';
import { Button, Confirm, Empty, Failed, Icon, Loading, Page, reasonText, useApp, useLoad } from './ui';

const LEGAL: Record<string, string> = { kosullar: 'Kullanım koşulları', gizlilik: 'Gizlilik', 'cocuk-guvenligi': 'Çocuk güvenliği' };
export const Legal = ({ page, onBack }: { page: string; onBack(): void }) => <Page title={LEGAL[page]} onBack={onBack}><iframe className="yasal" title={LEGAL[page]} src={`yasal/${page}.html`} onLoad={(e) => { const d = (e.target as HTMLIFrameElement).contentDocument; if (d) d.documentElement.dataset.tema = document.documentElement.dataset.tema; }} /></Page>;

// Bileşenin içinde tanımlanmaz: her yenilemede baştan kurulur, parmak basılıyken yenilenirse dokunuş kaybolurdu.
const Row = ({ to, open, children }: { to: string; open(view: string): void; children: React.ReactNode }) => <li><button type="button" onClick={() => open(to)}><span className="orta">{children}</span><Icon n="ileri" size={18} /></button></li>;
export function MeScreen() {
  const { me, api, call, setMe, toast, openPerson, place } = useApp();
  const [view, setView] = useState(''); const p = me.profile!; const save = useExport(); const invite = useInvite(); const steps = missing(p), gaps = steps.filter((x) => !x[1]);
  const remove = async () => {
    try {
      // Önce dosyalar, sonra hesap: hesap silinince dosya silme yetkisi kalmaz.
      await api.removeFiles(await call<string[]>('my_photo_paths')); await api.removeSelfies(await call<string[]>('cancel_verification'));
      await call('delete_account'); await api.signOut();
    } catch (e) { toast(textOf(e)); }
  };
  return (
    <div className="kaydir ic">
      <div className="ben"><img src={api.photoUrl(p.photos[0], true)} alt="Profil fotoğrafın" /><div><h2 className="plaka">{p.name}<span className="kapi-no">{p.age}</span><Verified on={me.verify?.status === 'approved'} /></h2><p>{p.bio}</p></div></div>
      <button type="button" className="plan-satir" onClick={() => setView('plan')}><Icon n="takvim" /><span className="orta">{p.status ? <><b>{p.status}</b><small>Planın 24 saat görünür. Değiştirmek için dokun.</small></> : <><b>Bugün ne yapıyorsun?</b><small>Planını paylaş, eşlik eden çıksın.</small></>}</span></button>
      {gaps.length > 0 && <button type="button" className="doluluk" onClick={() => setView(gaps[0]![0] === '3 fotoğraf' ? 'duzenle' : 'ayrinti')}><b>Profilinin {steps.length - gaps.length}/{steps.length} bölümü dolu</b><span className="doluluk-cubuk">{steps.map(([k], i) => <i key={k} className={i < steps.length - gaps.length ? 'on' : ''} />)}</span><small>Sırada: {gaps[0]![0]} ekle</small></button>}
      <div className="ikili"><Button kind="ikincil" onClick={() => setView('duzenle')}>Fotoğraf ve yazı</Button><Button kind="ikincil" onClick={() => setView('ayrinti')}>Ayrıntılar</Button></div>
      {place?.in_city && <Button kind="duz" onClick={() => openPerson(me.id)}>Başkaları nasıl görüyor?</Button>}
      <ul className="liste ayarlar">
        <Row open={setView} to="gecmis"><b>Check-in geçmişim ve rozetlerim</b></Row>
        <li><button type="button" onClick={() => setView('gorunurluk')}><span className="orta"><b>Görünürlük</b><small>{modeText(me.visibility)}</small></span><Icon n="ileri" size={18} /></button></li>
        {me.verify?.open && <li><button type="button" onClick={() => setView('onay')}><span className="orta"><b>Fotoğraf onayı</b><small>{me.verify.status ? VERIFY[me.verify.status] : 'Gerçekten sen olduğunu göster'}</small></span><Icon n="ileri" size={18} /></button></li>}
        <Row open={setView} to="gorunum"><b>Görünüm ve tema</b></Row>
        <li><label><span className="orta"><b>Check-in’lerimi gizle</b><small>Açıkken kimse seni “aynı mekânda” ya da mekân sayfalarında görmez.</small></span>
          <input type="checkbox" role="switch" checked={!!me.hide_checkins} onChange={async (e) => { const on = e.target.checked; setMe({ ...me, hide_checkins: on }); try { await call('set_hide_checkins', { p_hide: on }); } catch (x) { setMe({ ...me, hide_checkins: !on }); toast(textOf(x)); } }} /></label></li>
        {me.filters && <li><button type="button" onClick={() => setView('tercih')}><span className="orta"><b>Keşfet tercihleri</b><small>{filterText(me.filters)}</small></span><Icon n="ileri" size={18} /></button></li>}
        {me.moderator && <><Row open={setView} to="moderasyon"><b>Şikayetleri incele</b></Row><Row open={setView} to="onaylar"><b>Fotoğraf onaylarını incele</b></Row></>}
        <Row open={setView} to="guven"><b>Güvenli buluşma</b></Row><Row open={setView} to="engel"><b>Engellediklerim</b></Row><Row open={setView} to="sikayetlerim"><b>Şikayetlerim ve sonuçları</b></Row><Row open={setView} to="gizlilik"><b>Gizlilik</b></Row><Row open={setView} to="kosullar"><b>Kullanım koşulları</b></Row><Row open={setView} to="cocuk-guvenligi"><b>Çocuk güvenliği ve bildirim</b></Row>
        <li><button type="button" onClick={invite}><span className="orta"><b>Arkadaşını çağır</b><small>Şehrin kalabalıklaşsın</small></span></button></li>
        <li><button type="button" onClick={save}><span className="orta"><b>Verilerimi indir</b><small>Profilin, yazdıkların ve check-in’lerin, tek dosyada</small></span></button></li>
        <li><button type="button" onClick={() => setView('cik')}><span className="orta"><b>Çıkış yap</b></span></button></li>
        <li><button type="button" className="tehlike" onClick={() => setView('sil')}><span className="orta"><b>Hesabımı sil</b></span></button></li>
      </ul>
      {view === 'duzenle' && <Page title="Profili düzenle" onBack={() => setView('')}><div className="ic"><ProfileForm api={api} me={me} onSaved={(m) => { setMe(m); setView(''); toast('Değişiklikler kaydedildi.'); }} /></div></Page>}
      {view === 'onay' && <VerifyPage onBack={() => setView('')} />}{view === 'onaylar' && <VerifyQueue onBack={() => setView('')} />}
      {view === 'plan' && <StatusSheet onClose={() => setView('')} />}{view === 'gecmis' && <HistoryPage onBack={() => setView('')} />}{view === 'gorunurluk' && <VisibilityPage onBack={() => setView('')} />}{view === 'gorunum' && <LookPage onBack={() => setView('')} />}{view === 'sikayetlerim' && <ReportsPage onBack={() => setView('')} />}{view === 'guven' && <SafetyPage onBack={() => setView('')} />}
      {view === 'tercih' && <FiltersPage onBack={() => setView('')} />}
      {view === 'ayrinti' && <Page title="Profil ayrıntıları" onBack={() => setView('')}><div className="ic"><DetailsForm onSaved={(m) => { setMe(m); setView(''); toast('Değişiklikler kaydedildi.'); }} /></div></Page>}
      {view in LEGAL && <Legal page={view} onBack={() => setView('')} />}
      {view === 'engel' && <Blocked onBack={() => setView('')} />}
      {view === 'moderasyon' && <Moderation onBack={() => setView('')} />}
      {view === 'cik' && <Confirm title="Çıkış yapılsın mı?" text="Yeniden girmek için e-postan ve şifren gerekecek." action="Çıkış yap" onYes={() => api.signOut()} onClose={() => setView('')} />}
      {view === 'sil' && <Confirm title="Hesabın silinsin mi?" text="Profilin, fotoğrafların, check-in’lerin, puanların, eşleşmelerin ve mesajların kalıcı olarak silinir. Geri alınamaz." action="Hesabımı sil" onYes={remove} onClose={() => setView('')} />}
    </div>
  );
}

function Blocked({ onBack }: { onBack(): void }) {
  const { call, toast } = useApp();
  const [list, reload, , failed] = useLoad<{ id: string; name: string }[]>(() => call('blocked_users'), []);
  return <Page title="Engellediklerim" onBack={onBack}>{failed ? <Failed text={failed} onRetry={reload} /> : !list ? <Loading /> : !list.length ? <Empty title="Kimseyi engellemedin" text="Engellediğin kişiler burada listelenir." /> :
    <ul className="liste ic">{list.map((b) => <li key={b.id}><div className="satir"><span className="orta"><b>{b.name}</b></span><Button kind="ikincil" onClick={async () => { try { await call('unblock_user', { p_user: b.id }); reload(); } catch (e) { toast(textOf(e)); } }}>Engeli kaldır</Button></div></li>)}</ul>}</Page>;
}

function Moderation({ onBack }: { onBack(): void }) {
  const { call, toast, api } = useApp();
  const [list, reload, , failed] = useLoad<Report[]>(() => call('mod_queue'), []);
  const [ban, setBan] = useState<Report | null>(null);
  const act = async (r: Report, action: string, done: string) => {
    try { const files = await call<string[]>('mod_resolve', { p_report: r.id, p_action: action }); if (files.length) await api.removeFiles(files); toast(done); }
    catch (e) { toast(textOf(e)); }
    setBan(null); reload();
  };
  return <Page title="Şikayetler" onBack={onBack}>{failed ? <Failed text={failed} onRetry={reload} /> : !list ? <Loading /> : !list.length ? <Empty title="Bekleyen şikayet yok" text="Yeni şikayetler burada görünür." /> : <div className="ic">{list.map((r) => (
    <div className="sikayet" key={r.id}><b>{REPORT_KIND[r.kind]}: {reasonText(r.reason)}</b><small>{r.target_name ?? 'Bilinmiyor'}, {r.same_target} şikayet, {new Date(r.at).toLocaleString('tr-TR')}</small>
      {r.details && <p>“{r.details}”</p>}
      <div className="kanit">{r.evidence?.name && <p>Ad: {r.evidence.name}</p>}{r.evidence?.job && <p>İş: {r.evidence.job}</p>}{r.evidence?.status && <p>Günün planı: {r.evidence.status}</p>}{r.evidence?.answers && <p>Cevaplar: {r.evidence.answers}</p>}{(r.evidence?.bio || r.evidence?.comment || r.evidence?.body) && <p>{r.evidence.bio ?? r.evidence.comment ?? r.evidence.body}</p>}
        {[...(r.evidence?.photos ?? []), ...(r.evidence?.path ? [r.evidence.path] : [])].map((x: string) => <React.Fragment key={x}><img src={api.photoUrl(x)} alt="Şikayet edilen fotoğraf" /><img src={api.photoUrl(x, true)} alt="Aynı fotoğrafın listelerdeki küçük hâli" /></React.Fragment>)}</div>
      <div className="uclu"><Button kind="ikincil" onClick={() => act(r, 'dismiss', 'Şikayet kapatıldı.')}>Sorun yok</Button><Button kind="ikincil" onClick={() => act(r, 'remove', 'İçerik kaldırıldı.')}>Kaldır</Button><Button kind="kirmizi" disabled={!r.target_user} onClick={() => setBan(r)}>Hesabı kapat</Button></div></div>))}</div>}
    {ban && <Confirm title={`${ban.target_name} hesabı kapatılsın mı?`} text="Kişi uygulamaya giremez, kimseye görünmez ve fotoğrafları silinir." action="Hesabı kapat" onClose={() => setBan(null)} onYes={() => act(ban, 'ban', 'Hesap kapatıldı.')} />}</Page>;
}
