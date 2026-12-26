import React, { useState } from 'react';
import { textOf } from './errors';
import { REPORT_KIND } from './lists';
import { useShare } from './safety';
import { AppealForm } from './support';
import type { Hood, MyReport, Notice } from './types';
import { Button, Empty, Failed, Icon, Loading, Page, reasonText, Sheet, useApp, useLoad } from './ui';
import { VenueRow } from './places';

/** Üstteki tabelaya dokununca açılan mahalle sayfası. */
export function HoodPage({ onBack }: { onBack(): void }) {
  const { call, me, tick, openCity, place } = useApp(); const invite = useInvite();
  const [h, reload, , failed] = useLoad<Hood | null>(() => call('hood').then((x) => x ?? { name: place?.neighborhood ?? place?.city ?? '', district: null, now: 0, week: 0, venues: [] }), [me.checkin?.id, tick]);
  return (
    <Page title={h?.name ?? 'Mahalle'} onBack={onBack}>{failed ? <Failed text={failed} onRetry={reload} /> : !h ? <Loading /> : <div className="ic">
      <div className="sayilar"><p><b className="plaka">{h.now}</b>kişi şu an check-in’de</p><p><b className="plaka">{h.week}</b>kişi son 7 günde uğradı</p></div>
      <h3 className="baslik">Mahallelinin uğradığı yerler</h3>
      {h.venues.length ? <ul className="liste">{h.venues.map((v) => <VenueRow key={v.id} v={v} />)}</ul> : <p className="metin soluk">Son 60 günde burada check-in yapılmamış. İlk tabelayı sen as.</p>}
      <Button kind="ikincil" onClick={openCity}><Icon n="sehir" />Şehir sohbetine git</Button><Button kind="duz" onClick={invite}>Mahalleden birini çağır</Button></div>}</Page>
  );
}

export function useInvite() {
  const share = useShare(); const { place } = useApp();
  return () => share(`Semtdaş’tayım${place?.city ? ` (${place.city})` : ''}. O an aynı mahallede ya da mekânda olanları gösteriyor. Sen de gel:\nhttps://play.google.com/store/apps/details?id=com.semtdas.app`);
}

const RESULT = { open: 'İnceleniyor', none: 'İncelendi, kural ihlali bulunmadı', acted: 'İncelendi, işlem yapıldı' };
export function ReportsPage({ onBack }: { onBack(): void }) {
  const { call } = useApp(); const [list, reload, , failed] = useLoad<MyReport[]>(() => call('my_reports'), []);
  return (
    <Page title="Şikayetlerim" onBack={onBack}>{failed ? <Failed text={failed} onRetry={reload} /> : !list ? <Loading /> : !list.length ? <Empty title="Şikayetin yok" text="Bir profili, mesajı, yorumu ya da fotoğrafı şikayet edersen sonucu burada görürsün." /> : <div className="ic"><ul className="yorumlar">{list.map((r) => (
      <li key={r.id}><b>{REPORT_KIND[r.kind] ?? 'İçerik'}: {reasonText(r.reason)}</b><p>{RESULT[r.result]}</p><small>{new Date(r.at).toLocaleDateString('tr-TR', { day: 'numeric', month: 'long' })}</small></li>))}</ul><p className="ipucu">Karşı taraf şikayeti senin yaptığını görmez.</p></div>}</Page>
  );
}

const REMOVED: Record<string, string> = { user: 'Profilindeki fotoğraf ve yazılar', venue: 'Eklediğin mekân', venue_photo: 'Mekâna eklediğin fotoğraf', comment: 'Mekân yorumun', message: 'Bir mesajın', city_message: 'Şehir sohbetindeki mesajın' };
export function NoticeSheet({ list, onSeen }: { list: Notice[]; onSeen(): void }) {
  const { call, toast } = useApp(); const [about, setAbout] = useState<Notice | null>(null); const [sent, setSent] = useState<number[]>([]);
  const done = () => { onSeen(); call('seen_notices').catch((e) => toast(textOf(e))); };
  const removed = list.some((n) => n.kind !== 'itiraz');
  if (about) return <Sheet title="Karara itiraz et" onClose={() => setAbout(null)}><p className="metin">{REMOVED[about.kind] ?? 'Bir içeriğin'} kaldırıldı. Neden: {reasonText(about.reason)}</p><AppealForm notice={about.id} onSent={() => { setSent([...sent, about.id]); setAbout(null); toast('İtirazın alındı. Sonucu burada göreceksin.'); }} /></Sheet>;
  return (
    <Sheet title={removed ? 'İçeriğin kaldırıldı' : 'İtirazının sonucu'} onClose={done}>
      <ul className="yorumlar">{list.map((n) => n.kind === 'itiraz' ? <li key={n.id}><b>{n.reason === 'kabul' ? 'İtirazın kabul edildi' : 'İtirazın kabul edilmedi'}</b><p>{n.note ?? (n.reason === 'kabul' ? 'Kararı geri aldık. Fotoğrafın silindiyse yeniden ekleyebilirsin.' : 'Karar yeniden incelendi ve değişmedi.')}</p></li>
        : <li key={n.id}><b>{REMOVED[n.kind] ?? 'Bir içeriğin'}</b><p>Neden: {reasonText(n.reason)}</p>{sent.includes(n.id) ? <small>İtirazın alındı.</small> : <button type="button" className="bag" onClick={() => setAbout(n)}>İtiraz et</button>}</li>)}</ul>
      {removed && <p className="ipucu">Bir moderatör inceledi. Tekrarı hesabının kapanmasına yol açabilir.</p>}<Button onClick={done}>Anladım</Button>
    </Sheet>
  );
}
