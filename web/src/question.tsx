import React, { useState } from 'react';
import { textOf } from './errors';
import { buzz } from './native';
import { useSure } from './safety';
import type { Message } from './types';
import { Button, Sheet, useApp } from './ui';

const POOL: [string, string[]?][] = [
  ['Çay mı, kahve mi?', ['Çay', 'Kahve']], ['Bu şehirde en sevdiğin köşe neresi?'], ['Deniz mi, dağ mı?', ['Deniz', 'Dağ']], ['Boş bir pazar günün nasıl geçer?'],
  ['Erkenci misin, gece kuşu mu?', ['Erkenci', 'Gece kuşu']], ['Mahallenin en iyi kahvaltısı nerede?'], ['Plan mı, sürpriz mi?', ['Plan', 'Sürpriz']], ['Çocukken ne olmak isterdin?'],
  ['Kedi mi, köpek mi?', ['Kedi', 'Köpek', 'İkisi de']], ['Seni hemen neşelendiren küçük şey ne?'], ['Simit mi, poğaça mı?', ['Simit', 'Poğaça']], ['Sıkılmadan tekrar izlediğin film hangisi?'],
  ['Mesaj mı, telefon mu?', ['Mesaj', 'Telefon']], ['Gidip de dönmek istemediğin yer neresi?'], ['Tatlı mı, tuzlu mu?', ['Tatlı', 'Tuzlu']], ['Bir gün öğrenmek istediğin şey ne?'],
  ['Yaz mı, kış mı?', ['Yaz', 'Kış']], ['Son güldüğün şey neydi?'], ['Kitap mı, dizi mi?', ['Kitap', 'Dizi']], ['Ömür boyu tek yemek yesen hangisi olurdu?'],
];
const choices = (q: string) => POOL.find((x) => x[0] === q)?.[1] ?? [];

function Answer({ q, value, onChange, label }: { q: string; value: string; onChange(t: string): void; label: string }) {
  const c = choices(q);
  return <>{c.length > 0 && <div className="secmeli" role="group" aria-label="Hazır cevaplar">{c.map((t) => <button type="button" className="cip" key={t} aria-pressed={value === t} onClick={() => onChange(t)}>{t}</button>)}</div>}
    <label className="alan">{label}<textarea rows={2} maxLength={200} value={value} onChange={(e) => onChange(e.target.value)} /></label></>;
}

export function QuestionSheet({ matchId, name, onClose, onSent }: { matchId: string; name: string; onClose(): void; onSent(g: Message): void }) {
  const { call } = useApp(); const [i, setI] = useState(() => Math.floor(Math.random() * POOL.length)); const [own, setOwn] = useState<string | null>(null);
  const [text, setText] = useState(''); const [busy, setBusy] = useState(false); const [err, setErr] = useState(''); const [sure, guard] = useSure();
  const q = own ?? POOL[i]![0];
  const send = async () => { setBusy(true); setErr(''); try { onSent(await call<Message>('ask_question', { p_match: matchId, p_question: q, p_answer: text })); } catch (e) { setErr(textOf(e)); setBusy(false); } };
  return (<>
    <Sheet title="Soru oyunu" onClose={onClose}>
      <p className="metin">Önce sen cevapla. {name} de cevaplayınca ikinizin cevabı aynı anda açılır.</p>
      {own === null ? <><p className="soru-buyuk plaka" aria-live="polite">{q}</p><div className="ikili"><Button kind="ikincil" onClick={() => { setI((i + 1) % POOL.length); setText(''); }}>Başka soru</Button><Button kind="ikincil" onClick={() => { setOwn(''); setText(''); }}>Ben yazayım</Button></div></>
        : <label className="alan ilk-alan">Sorun<input maxLength={140} value={own} onChange={(e) => setOwn(e.target.value)} /></label>}
      <Answer q={q} value={text} onChange={setText} label="Senin cevabın" />
      {err && <p className="hata" role="alert">{err}</p>}
      <Button busy={busy} disabled={!text.trim() || q.trim().length < 5} onClick={() => guard(`${q} ${text}`, send)}>Soruyu gönder</Button>
      {own !== null && <Button kind="duz" onClick={() => setOwn(null)}>Hazır sorulara dön</Button>}
    </Sheet>{sure}</>
  );
}

export function QuestionCard({ g, name, onChange }: { g: Message; name: string; onChange(g: Message): void }) {
  const { call, toast } = useApp(); const [text, setText] = useState(''); const [busy, setBusy] = useState(false); const [sure, guard] = useSure(); const a = g.question!;
  const send = async () => { setBusy(true); try { onChange(await call<Message>('answer_question', { p_message: g.id, p_answer: text })); buzz('onay'); } catch (e) { toast(textOf(e)); } setBusy(false); };
  const same = !!a.mine && !!a.theirs && a.mine.toLocaleLowerCase('tr') === a.theirs.toLocaleLowerCase('tr');
  return (
    <div className="bulusma soru-kart">
      <p className="bulusma-yer"><b className="plaka">{g.body}</b></p>
      {a.theirs ? <><dl><div><dt>Sen</dt><dd>{a.mine}</dd></div><div><dt>{name}</dt><dd>{a.theirs}</dd></div></dl>{same && <p className="ayni">Aynı cevap!</p>}</>
        : a.mine ? <><dl><div><dt>Sen</dt><dd>{a.mine}</dd></div></dl><p className="bulusma-durum">{name} cevaplayınca açılacak.</p></>
        : <><p className="bulusma-durum">{name} cevapladı. Seninkini yaz, ikisi birden açılsın.</p><Answer q={g.body} value={text} onChange={setText} label="Cevabın" /><Button busy={busy} disabled={!text.trim()} onClick={() => guard(text, send)}>Cevapla</Button></>}
      {sure}
    </div>
  );
}
