import React, { useState } from 'react';
import { INTERESTS, PROMPTS } from './lists';
import { useSure } from './safety';
import type { Person } from './types';
import { Button, Sheet, useApp, useLoad } from './ui';

/** Karşı tarafın profilinden konuşma konuları. Hazır cümle değil ipucu verir: kendi sözünle yazılan mesaj daha iyi karşılanıyor. */
export function topics(p: Person): string[] {
  return [
    ...p.prompts.map((x) => `${PROMPTS[x.q]}: “${x.a}”`),
    ...(p.common.length ? [`İkiniz de seviyorsunuz: ${p.common.map((k) => INTERESTS[k]).join(', ')}`] : []),
    ...(p.status ? [`Bugünkü planı: “${p.status}”`] : []),
    ...(p.venues.length ? [`Favori mekânı: ${p.venues[0]!.name}`] : []),
    ...(p.job ? [`İşi: ${p.job}`] : []),
    ...(p.bio ? [`Kendini şöyle anlatmış: “${p.bio}”`] : []),
  ].slice(0, 3);
}
export const Topics = ({ p }: { p: Person | null }) => { const t = p ? topics(p) : []; return t.length ? <div className="konular"><b>Nereden başlasan?</b><ul>{t.map((x) => <li key={x}>{x}</li>)}</ul></div> : null; };

/** Beğeniye not ekler. Not ancak eşleşince ilk mesaj olarak ulaşır. */
export function NoteSheet({ id, name, onClose, onSend }: { id: string; name: string; onClose(): void; onSend(note: string): Promise<void> }) {
  const { call } = useApp(); const [p] = useLoad<Person>(() => call('person', { p_user: id }), [id]);
  const [text, setText] = useState(''); const [busy, setBusy] = useState(false); const [sure, guard] = useSure();
  return (<>
    <Sheet title={`${name} için not`} onClose={onClose}>
      <Topics p={p} />
      <label className="alan">Notun<textarea rows={3} maxLength={140} value={text} onChange={(e) => setText(e.target.value)} /><small>{text.trim().length}/140. O da seni beğenirse ilk mesajın olarak gider, beğenmezse kimse görmez.</small></label>
      <Button kind="kirmizi" disabled={!text.trim()} busy={busy} onClick={() => guard(text, async () => { setBusy(true); await onSend(text.trim()); setBusy(false); })}>Notla beğen</Button>
    </Sheet>{sure}</>
  );
}
