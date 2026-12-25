import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { textOf, codeOf } from './errors';
import { PersonMenu } from './discover';
import { MeetupCard, MeetupSheet } from './meetup';
import { buzz } from './native';
import { Topics } from './note';
import { QuestionCard, QuestionSheet } from './question';
import { asksMoney, isRude, SafetyPage, useSure } from './safety';
import type { CityStatus, Match, Message, Person } from './types';
import { Button, Confirm, Empty, Icon, Loading, Page, ReportSheet, Sheet, useApp } from './ui';

export const time = (iso: string) => { const d = new Date(iso); return d.toDateString() === new Date().toDateString() ? d.toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit' }) : d.toLocaleDateString('tr-TR', { day: 'numeric', month: 'short' }); };

export type Taggable = { id: string; name: string; age: number; photo: string | null };
const low = (x: string) => x.toLocaleLowerCase('tr');
/** Mesaj kutusu. people verilirse @ yazınca kişi seçici açılır; tag değişince o kişi etiketlenir. */
// Yarım kalan mesajlar: sohbetten çıkıp dönünce yerinde dursun (uygulama açıkken).
const drafts = new Map<string, string>();
export function Composer({ max, onSend, people, tag, extra, draft }: { draft?: string; max: number; onSend(body: string, mentions: string[]): Promise<void>; people?: Taggable[]; tag?: { who: Taggable; n: number } | null; extra?: React.ReactNode }) {
  const { toast, api } = useApp(); const [text, setText] = useState((draft && drafts.get(draft)) || ''); const [busy, setBusy] = useState(false);
  const [caret, setCaret] = useState(0); const picked = useRef(new Map<string, string>()); const box = useRef<HTMLTextAreaElement>(null);
  // İmleçten geriye doğru, boşlukla ayrılmış son @ işareti ve ardından yazılan ad.
  const typing = people && /(?:^|\s)@([^@\n]{0,30})$/.exec(text.slice(0, caret));
  const done = typing && [...picked.current.values()].some((n) => low(typing[1]!).startsWith(low(n)));
  const hits = typing && !done ? people.filter((p) => low(p.name).startsWith(low(typing[1]!))).slice(0, 5) : [];
  // Odak hemen verilir ki klavye kapanıp açılmasın ve yazılan harf kaybolmasın; imleç metin çizilince yerine konur.
  const want = useRef(-1);
  const put = (value: string, at: number) => { setText(value.slice(0, max)); setCaret(at); want.current = at; box.current?.focus(); };
  useLayoutEffect(() => { if (want.current >= 0) { box.current?.setSelectionRange(want.current, want.current); want.current = -1; } });
  const choose = (p: Taggable) => { const start = caret - typing![1]!.length, add = p.name + ' '; picked.current.set(p.id, p.name); put(text.slice(0, start) + add + text.slice(caret), start + add.length); };
  useEffect(() => {
    if (!tag) return; picked.current.set(tag.who.id, tag.who.name);
    const t = `@${tag.who.name}`, value = text.includes(t) ? text : `${t} ${text}`; put(value, value.length);
  }, [tag?.n]);
  const [sure, guard] = useSure(() => setTimeout(() => box.current?.focus(), 0));
  const send = async (body: string) => {
    setBusy(true);
    try { await onSend(body, [...picked.current].filter(([, n]) => body.includes('@' + n)).map(([id]) => id)); setText(''); setCaret(0); picked.current.clear(); if (draft) drafts.delete(draft); } catch (x) { toast(textOf(x)); }
    setBusy(false);
  };
  const submit = (e?: React.FormEvent) => { e?.preventDefault(); const body = text.trim(); if (body && !busy) guard(body, () => send(body)); };
  return <><form className="yaz" onSubmit={submit}>
    {extra}{hits.length > 0 && <ul className="etiket-sec" aria-label="Etiketlenecek kişi">{hits.map((p) => <li key={p.id}><button type="button" onMouseDown={(e) => e.preventDefault()} onClick={() => choose(p)}>{p.photo ? <img src={api.photoUrl(p.photo, true)} alt="" /> : <span />}{p.name}, {p.age}</button></li>)}</ul>}
    <textarea ref={box} rows={1} maxLength={max} placeholder={people ? 'Mesaj yaz, @ ile etiketle' : 'Mesaj yaz'} aria-label="Mesaj" value={text}
      onChange={(e) => { setText(e.target.value); setCaret(e.target.selectionStart); if (draft) drafts.set(draft, e.target.value); }} onSelect={(e: any) => setCaret(e.target.selectionStart)}
      onKeyDown={(e) => { if (e.key === 'Enter' && !e.shiftKey && matchMedia('(pointer:fine)').matches) submit(e); }} /><button type="submit" className="gonder" disabled={!text.trim() || busy} aria-label="Gönder"><Icon n="gonder" /></button></form>
    {sure}</>;
}

export function Matches({ list, status }: { list: Match[] | null; status: CityStatus | null }) {
  const { api, openChat, openCity, openPerson, go, place } = useApp();
  const last = status?.last;
  const city = <button type="button" className="sehir-kapi" onClick={openCity}><span className="sehir-simge"><Icon n="sehir" size={28} /></span><span className="orta"><b>{place?.city} sohbeti</b><small>{last ? `${last.mine ? 'Sen' : last.name}: ${last.body}` : 'Şu an şehirde olan herkes yazabilir'}</small></span>
    {status && status.mentions > 0 ? <span className="rozet sari">@ {status.mentions}</span> : status && status.unread > 0 ? <span className="rozet">{status.unread > 99 ? '99+' : status.unread}</span> : <Icon n="ileri" size={20} />}</button>;
  if (!list) return <Loading />;
  if (!list.length) return <div className="kaydir ic sohbet-bos">{city}<Empty title="Henüz eşleşmen yok" text="Beğendiğin kişi de seni beğenirse sohbet burada açılır."><Button onClick={() => go('kesfet')}>Keşfet</Button></Empty></div>;
  // Unutulan sohbet en üste çıkar: önce sıra sende olanlar, sonra hiç başlamayanlar.
  const turn = list.filter((m) => m.my_turn), fresh = list.filter((m) => !m.last), rest = list.filter((m) => m.last && !m.my_turn);
  const group = (title: string, ms: Match[]) => ms.length > 0 && <section key={title}><h2 className="baslik">{title}</h2><ul className="liste sohbetler">{ms.map((m) => (
    <li key={m.id} className="sohbet-satir"><button type="button" className="sohbet-foto" onClick={() => openPerson(m.user_id)} aria-label={`${m.name}, profilini gör`}><img src={api.photoUrl(m.photos[0], true)} alt="" /></button><button type="button" onClick={() => openChat(m.id)}>
      <span className="orta"><b>{m.name}</b><small className={m.unread || m.news ? 'yeni' : ''}>{m.last ? (m.last.mine ? 'Sen: ' : '') + m.last.body : 'Eşleştiniz. İlk mesajı yaz.'}</small></span>
      <span className="sag-uc"><small>{time(m.last?.at ?? m.created_at)}</small>{m.unread > 0 ? <span className="rozet">{m.unread}</span> : m.news && <span className="rozet sari">Yeni</span>}</span></button></li>))}</ul></section>;
  return <div className="kaydir ic">{city}{group('Sıra sende', turn)}{group('Yeni eşleşmeler', fresh)}{group(turn.length || fresh.length ? 'Yanıt beklediklerin' : 'Eşleşmelerin', rest)}</div>;
}

// Gönderilmekte olan ya da gönderilemeyen mesajlar. Sohbetten çıkınca da kaybolmaz (uygulama açıkken).
type Pending = { nonce: string; body: string; error?: string };
const outbox = new Map<string, Pending[]>();
const EMOJI = ['❤️', '😂', '👍', '😮', '😢', '🔥'];
const dayText = (iso: string) => { const d = new Date(iso), t = new Date(), y = new Date(); y.setDate(t.getDate() - 1); return d.toDateString() === t.toDateString() ? 'Bugün' : d.toDateString() === y.toDateString() ? 'Dün' : d.toLocaleDateString('tr-TR', { day: 'numeric', month: 'long', ...(d.getFullYear() === t.getFullYear() ? {} : { year: 'numeric' }) }); };
const clock = (iso: string) => new Date(iso).toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit' });
const onlyEmoji = (t: string) => /^(?:\p{Extended_Pictographic}|\p{Emoji_Component}|\s){1,12}$/u.test(t) && !/\d/.test(t);

export function Chat({ match: m, onBack, onChange }: { match: Match; onBack(): void; onChange(): void }) {
  const { api, call, toast, openPerson } = useApp();
  const [log, setLog] = useState<Message[] | null>(null); const [older, setOlder] = useState(false); const [person, setPerson] = useState<Person | null>(null);
  const [menu, setMenu] = useState<'' | 'menu' | 'bitir' | 'bulusma' | 'guven' | 'arti' | 'soru'>(''); const [report, setReport] = useState<number | null>(null);
  const [picked, setPicked] = useState<number | null>(null); const [fine, setFine] = useState<Set<number>>(new Set());
  const [, redraw] = useState(0); const pending = outbox.get(m.id) ?? [];
  const rev = useRef(0); const box = useRef<HTMLDivElement>(null); const stick = useRef(true); const keep = useRef(0);
  const merge = (add: Message[]) => setLog((l) => { const all = new Map((l ?? []).map((g) => [g.id, g])); for (const g of add) { const old = all.get(g.id); if (!old || old.rev <= g.rev) all.set(g.id, g); } return [...all.values()].sort((a, b) => a.id - b.id); });

  useEffect(() => {
    let on = true, t: any, n = 0;
    const poll = async () => {
      if (document.visibilityState === 'visible') {
        try {
          // Yalnızca değişenler istenir; dakikada bir son 50 mesaj baştan alınır ki arada kaçan kalmasın.
          const first = n === 0, r = await call<Message[]>('messages', { p_match: m.id, p_rev: n++ % 20 === 0 ? 0 : rev.current }); if (!on) return;
          if (first) setOlder(r.length === 50);
          const news = r.some((g) => g.rev > rev.current); rev.current = Math.max(rev.current, ...r.map((g) => g.rev)); merge(r); if (news) onChange();
        } catch (e) { if (on && codeOf(e) === 'no_match') { toast(textOf(e)); onChange(); onBack(); return; } }
      }
      if (on) t = setTimeout(poll, 3000);
    };
    poll();
    return () => { on = false; clearTimeout(t); onChange(); };
  }, [m.id]);
  // Karşı taraf hiç yazmadıysa konuşma konusu göster.
  const quiet = !!log && !log.some((g) => g.mine);
  useEffect(() => { if (quiet && !person) call<Person>('person', { p_user: m.user_id }).then(setPerson, () => {}); }, [quiet]);
  useLayoutEffect(() => {
    const s = box.current?.parentElement; if (!s) return;
    if (keep.current) { s.scrollTop = s.scrollHeight - keep.current; keep.current = 0; } else if (stick.current) s.scrollTop = s.scrollHeight;
  }, [log, person, pending.map((x) => (x.error ? 1 : 0)).join()]);
  useEffect(() => { const s = box.current?.parentElement; if (!s) return; const f = () => { stick.current = s.scrollHeight - s.scrollTop - s.clientHeight < 80; }; s.addEventListener('scroll', f); return () => s.removeEventListener('scroll', f); }, [!log]);

  const more = async () => {
    try { const r = await call<Message[]>('messages', { p_match: m.id, p_rev: 0, p_before: log![0]!.id }); const s = box.current!.parentElement!; keep.current = s.scrollHeight - s.scrollTop; setOlder(r.length === 50); merge(r); } catch (e) { toast(textOf(e)); }
  };
  // rev'i ilerletme: araya giren karşı mesajı bir sonraki yoklama getirsin.
  const queue = (f: (l: Pending[]) => Pending[]) => { outbox.set(m.id, f(outbox.get(m.id) ?? [])); redraw((n) => n + 1); };
  const deliver = async (x: Pending) => {
    queue((l) => l.map((y) => (y.nonce === x.nonce ? { ...y, error: undefined } : y)));
    try { const g = await call<Message>('send_message', { p_match: m.id, p_body: x.body, p_nonce: x.nonce }); merge([g]); queue((l) => l.filter((y) => y.nonce !== x.nonce)); }
    catch (e) { queue((l) => l.map((y) => (y.nonce === x.nonce ? { ...y, error: textOf(e) } : y))); }
  };
  // Mesaj hemen görünür, gönderim arkada sürer.
  const send = async (body: string) => { const x = { nonce: crypto.randomUUID(), body }; stick.current = true; queue((l) => [...l, x]); deliver(x); };
  const act = async (fn: string, args: Record<string, unknown>) => { setPicked(null); try { merge([await call<Message>(fn, args)]); buzz('tik'); } catch (e) { toast(textOf(e)); } };
  const canUndo = (g: Message) => g.mine && g.kind === 'text' && Date.now() - +new Date(g.at) < 10 * 60000;
  const reaction = (g: Message) => [g.my_reaction, g.their_reaction].filter(Boolean) as string[];

  return (
    <Page title={m.name} photo={api.photoUrl(m.photos[0], true)} onTitle={() => openPerson(m.user_id)} onBack={onBack} right={<button type="button" className="ikon" aria-label="Sohbet seçenekleri" onClick={() => setMenu('menu')}><Icon n="nokta" /></button>}
      foot={<Composer max={1000} onSend={send} draft={m.id} extra={<button type="button" className="oner" aria-label="Soru sor ya da buluşma öner" onClick={() => setMenu('arti')}><Icon n="arti" /></button>} />}>
      {!log ? <Loading /> : <div className="mesajlar" role="log" aria-label="Mesajlar" ref={box}>
        {older && <Button kind="duz" onClick={more}>Önceki mesajlar</Button>}
        {!log.length && <div className="ilk"><button type="button" onClick={() => openPerson(m.user_id)} aria-label={`${m.name}, profilini gör`}><img src={api.photoUrl(m.photos[0], true)} alt="" /></button><p>{m.name} ile eşleştiniz.</p></div>}
        {log.map((g, i) => { const r = reaction(g), bad = !g.mine && !g.gone && g.kind === 'text' && !fine.has(g.id) && isRude(g.body), money = !g.mine && !g.gone && g.kind === 'text' && asksMoney(g.body); return (
          <React.Fragment key={g.id}>
            {(i === 0 || dayText(log[i - 1]!.at) !== dayText(g.at)) && <p className="gun"><span>{dayText(g.at)}</span></p>}
            <div className={'balon' + (g.mine ? ' ben' : '') + (g.gone ? ' gitti' : '')}>
              {g.kind === 'meetup' && g.meetup && !g.gone ? <MeetupCard g={g} name={m.name} onChange={(x) => merge([x])} />
                : g.kind === 'question' && g.question && !g.gone ? <QuestionCard g={g} name={m.name} onChange={(x) => merge([x])} />
                : g.gone ? <p>{g.body}</p> : <button type="button" className={'balon-yazi' + (onlyEmoji(g.body) ? ' emoji' : '')} aria-expanded={picked === g.id} onClick={() => setPicked(picked === g.id ? null : g.id)}>{g.body}</button>}
              {r.length > 0 && <span className="tepki" role="img" aria-label={`Tepki: ${r.join(' ')}`}>{[...new Set(r)].join('')}</span>}
              {picked === g.id && <div className="tepki-sec" role="group" aria-label="Tepki ver">{EMOJI.map((e) => <button type="button" key={e} aria-label={`${e} tepkisi`} aria-pressed={g.my_reaction === e} onClick={() => act('react', { p_message: g.id, p_emoji: g.my_reaction === e ? null : e })}>{e}</button>)}</div>}
              <small>{clock(g.at)}{(!g.mine || g.question?.theirs) && !g.gone && <button type="button" className="bag" onClick={() => setReport(g.id)}>Şikayet et</button>}{picked === g.id && canUndo(g) && <button type="button" className="bag" onClick={() => act('unsend_message', { p_message: g.id })}>Geri al</button>}</small>
              {money && <div className="uyari"><p>Para konusu geçiyor. Yüz yüze tanımadığın kimseye para, IBAN ya da kod gönderme.</p><button type="button" className="bag" onClick={() => setMenu('guven')}>Güvenlik önerileri</button></div>}
              {bad && <div className="uyari"><p>Bu mesaj seni rahatsız etti mi?</p><button type="button" className="bag" onClick={() => setReport(g.id)}>Evet, şikayet et</button><button type="button" className="bag" onClick={() => setFine(new Set(fine).add(g.id))}>Hayır</button></div>}
            </div>
          </React.Fragment>); })}
        {pending.map((x) => <div className={'balon ben bekleyen' + (x.error ? ' olmadi' : '')} key={x.nonce}><p>{x.body}</p>
          <small>{x.error ? <><span role="alert">{x.error}</span><button type="button" className="bag" onClick={() => deliver(x)}>Yeniden dene</button><button type="button" className="bag" onClick={() => queue((l) => l.filter((y) => y.nonce !== x.nonce))}>Sil</button></> : 'Gönderiliyor'}</small></div>)}
        {quiet && !pending.length && <><Topics p={person} />{!log.length && <Button kind="ikincil" onClick={() => setMenu('soru')}><Icon n="soru" />Soru oyunuyla başla</Button>}</>}
      </div>}
      {menu === 'menu' && <PersonMenu id={m.user_id} name={m.name} onClose={() => setMenu('')} onGone={() => { onChange(); onBack(); }}
        extra={<><Button kind="ikincil" onClick={() => { setMenu(''); openPerson(m.user_id); }}>Profili gör</Button><Button kind="ikincil" onClick={() => setMenu('guven')}>Güvenli buluşma önerileri</Button><Button kind="ikincil" onClick={() => setMenu('bitir')}>Eşleşmeyi kaldır</Button></>} />}
      {menu === 'arti' && <Sheet title="Sohbete ekle" onClose={() => setMenu('')}><ul className="liste"><li><button type="button" onClick={() => setMenu('soru')}><Icon n="soru" /><span className="orta"><b>Soru oyunu</b><small>İkiniz de yazınca cevaplar açılır</small></span></button></li><li><button type="button" onClick={() => setMenu('bulusma')}><Icon n="takvim" /><span className="orta"><b>Buluşma öner</b><small>Mekânı ve saati sen seç</small></span></button></li></ul></Sheet>}
      {menu === 'soru' && <QuestionSheet matchId={m.id} name={m.name} onClose={() => setMenu('')} onSent={(g) => { setMenu(''); stick.current = true; merge([g]); buzz('onay'); }} />}
      {menu === 'bulusma' && <MeetupSheet matchId={m.id} name={m.name} onClose={() => setMenu('')} onSent={(g) => { setMenu(''); stick.current = true; merge([g]); buzz('onay'); }} />}
      {menu === 'guven' && <SafetyPage onBack={() => setMenu('')} />}
      {menu === 'bitir' && <Confirm title="Eşleşme kaldırılsın mı?" text={`${m.name} ile sohbetiniz ikiniz için de kapanır. Geri alınamaz.`} action="Eşleşmeyi kaldır" onClose={() => setMenu('')}
        onYes={async () => { try { await call('unmatch', { p_match: m.id }); onChange(); onBack(); } catch (e) { toast(textOf(e)); } }} />}
      {report && <ReportSheet kind="message" target={String(report)} onClose={() => setReport(null)} />}
    </Page>
  );
}
