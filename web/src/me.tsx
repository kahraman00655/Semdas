import React, { useState } from 'react';
import { textOf } from './errors';
import { DetailsForm, missing } from './details';
import { FiltersPage, filterText } from './filters';
import { ProfileForm } from './profile-form';
import { REPORT_KIND } from './lists';
import { SafetyPage } from './safety';
import { ReportsPage, useInvite } from './hood';
import { VERIFY, Verified, VerifyPage, VerifyQueue } from './verify';
import { useNotice } from './native';
import { HistoryPage, LookPage, modeText, StatusSheet, useDelete, useExport, VisibilityPage } from './settings';
import { AboutPage, AppealsPage, HelpPage, NoticePage, OwnerPage, SessionPage } from './support';
import type { Report } from './types';
import { Button, Confirm, Empty, Failed, Icon, Loading, Page, reasonText, useApp, useLoad } from './ui';


// Bileşenin içinde tanımlanmaz: her yenilemede baştan kurulur, parmak basılıyken yenilenirse dokunuş kaybolurdu.
const Row = ({ to, open, sub, children }: { to: string; open(view: string): void; sub?: string; children: string }) => <li><button type="button" onClick={() => open(to)}><span className="orta"><b>{children}</b>{sub && <small>{sub}</small>}</span><Icon n="ileri" size={18} /></button></li>;
const Group = ({ title, children }: { title: string; children: React.ReactNode }) => <section><h3 className="baslik">{title}</h3><ul className="liste ayarlar">{children}</ul></section>;
const NOTICE = { yok: '', kapali: 'Kapalı', acik: 'Açık', engelli: 'Telefon ayarlarında kapalı' };
export function MeScreen() {
  const { me, api, call, setMe, toast, openPerson, place } = useApp();
  const [view, setView] = useState(''); const p = me.profile!; const save = useExport(); const invite = useInvite(); const notice = useNotice(); const steps = missing(p), gaps = steps.filter((x) => !x[1]);
  const remove = useDelete();
  return (
    <div className="kaydir ic">
      <div className="ben"><img src={api.photoUrl(p.photos[0], true)} alt="Profil fotoğrafın" /><div><h2 className="plaka">{p.name}<span className="kapi-no">{p.age}</span><Verified on={me.verify?.status === 'approved'} /></h2><p>{p.bio}</p></div></div>
      <button type="button" className="plan-satir" onClick={() => setView('plan')}><Icon n="takvim" /><span className="orta">{p.status ? <><b>{p.status}</b><small>Planın 24 saat görünür. Değiştirmek için dokun.</small></> : <><b>Bugün ne yapıyorsun?</b><small>Planını paylaş, eşlik eden çıksın.</small></>}</span></button>
      {gaps.length > 0 && <button type="button" className="doluluk" onClick={() => setView(gaps[0]![0] === '3 fotoğraf' ? 'duzenle' : 'ayrinti')}><b>Profilinin {steps.length - gaps.length}/{steps.length} bölümü dolu</b><span className="doluluk-cubuk">{steps.map(([k], i) => <i key={k} className={i < steps.length - gaps.length ? 'on' : ''} />)}</span><small>Sırada: {gaps[0]![0]} ekle</small></button>}
      <div className="ikili"><Button kind="ikincil" onClick={() => setView('duzenle')}>Fotoğraf ve yazı</Button><Button kind="ikincil" onClick={() => setView('ayrinti')}>Ayrıntılar</Button></div>
      {place?.in_city && <Button kind="duz" onClick={() => openPerson(me.id)}>Başkaları nasıl görüyor?</Button>}
      <Group title="Keşfette ben">
        <Row open={setView} to="gorunurluk" sub={modeText(me.visibility)}>Görünürlük</Row>
        {me.filters && <Row open={setView} to="tercih" sub={filterText(me.filters)}>Keşfet tercihleri</Row>}
        {me.verify?.open && <Row open={setView} to="onay" sub={me.verify.status ? VERIFY[me.verify.status] : 'Gerçekten sen olduğunu göster'}>Fotoğraf onayı</Row>}
        <li><label><span className="orta"><b>Check-in’lerimi gizle</b><small>Açıkken kimse seni “aynı mekânda” ya da mekân sayfalarında görmez.</small></span>
          <input type="checkbox" role="switch" checked={!!me.hide_checkins} onChange={async (e) => { const on = e.target.checked; setMe({ ...me, hide_checkins: on }); try { await call('set_hide_checkins', { p_hide: on }); } catch (x) { setMe({ ...me, hide_checkins: !on }); toast(textOf(x)); } }} /></label></li>
        <Row open={setView} to="gecmis">Check-in geçmişim ve rozetlerim</Row>
      </Group>
      <Group title="Güvenlik"><Row open={setView} to="guven">Güvenli buluşma</Row><Row open={setView} to="engel">Engellediklerim</Row><Row open={setView} to="sikayetlerim">Şikayetlerim ve sonuçları</Row></Group>
      <Group title="Uygulama">
        {notice !== 'yok' && <Row open={setView} to="bildirim" sub={NOTICE[notice]}>Bildirimler</Row>}
        <Row open={setView} to="gorunum">Görünüm ve tema</Row>
        <li><button type="button" onClick={invite}><span className="orta"><b>Arkadaşını çağır</b><small>Şehrin kalabalıklaşsın</small></span></button></li>
        <Row open={setView} to="yardim" sub="Sorun bildir ya da fikrini yaz">Yardım ve öneri</Row><Row open={setView} to="hakkinda" sub="Gizlilik, koşullar, telif">Hakkında ve yasal</Row>
      </Group>
      {me.moderator && <Group title="Yönetim"><Row open={setView} to="durum">Durum</Row><Row open={setView} to="moderasyon">Şikayetleri incele</Row><Row open={setView} to="itirazlar">İtirazları incele</Row><Row open={setView} to="onaylar">Fotoğraf onaylarını incele</Row></Group>}
      <Group title="Hesap">
        <Row open={setView} to="oturum">Şifre ve oturumlar</Row>
        <li><button type="button" onClick={save}><span className="orta"><b>Verilerimi indir</b><small>Profilin, yazdıkların ve check-in’lerin, tek dosyada</small></span></button></li>
        <li><button type="button" onClick={() => setView('cik')}><span className="orta"><b>Çıkış yap</b></span></button></li>
        <li><button type="button" className="tehlike" onClick={() => setView('sil')}><span className="orta"><b>Hesabımı sil</b></span></button></li>
      </Group>
      {view === 'duzenle' && <Page title="Profili düzenle" onBack={() => setView('')}><div className="ic"><ProfileForm api={api} me={me} onSaved={(m) => { setMe(m); setView(''); toast('Değişiklikler kaydedildi.'); }} /></div></Page>}
      {view === 'onay' && <VerifyPage onBack={() => setView('')} />}{view === 'onaylar' && <VerifyQueue onBack={() => setView('')} />}
      {view === 'plan' && <StatusSheet onClose={() => setView('')} />}{view === 'gecmis' && <HistoryPage onBack={() => setView('')} />}{view === 'gorunurluk' && <VisibilityPage onBack={() => setView('')} />}{view === 'gorunum' && <LookPage onBack={() => setView('')} />}{view === 'sikayetlerim' && <ReportsPage onBack={() => setView('')} />}{view === 'guven' && <SafetyPage onBack={() => setView('')} />}
      {view === 'tercih' && <FiltersPage onBack={() => setView('')} />}
      {view === 'ayrinti' && <Page title="Profil ayrıntıları" onBack={() => setView('')}><div className="ic"><DetailsForm onSaved={(m) => { setMe(m); setView(''); toast('Değişiklikler kaydedildi.'); }} /></div></Page>}
      {view === 'bildirim' && <NoticePage onBack={() => setView('')} />}{view === 'yardim' && <HelpPage onBack={() => setView('')} />}{view === 'hakkinda' && <AboutPage onBack={() => setView('')} />}{view === 'oturum' && <SessionPage onBack={() => setView('')} />}{view === 'durum' && <OwnerPage onBack={() => setView('')} />}{view === 'itirazlar' && <AppealsPage onBack={() => setView('')} />}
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
    {ban && <Confirm title={`${ban.target_name} hesabı kapatılsın mı?`} text="Kişi uygulamaya giremez ve kimseye görünmez. Bir kez itiraz edebilir; fotoğrafları itiraz süresi (30 gün) dolunca silinir." action="Hesabı kapat" onClose={() => setBan(null)} onYes={() => act(ban, 'ban', 'Hesap kapatıldı.')} />}</Page>;
}
