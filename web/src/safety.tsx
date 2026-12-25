import React, { useState } from 'react';
import { share } from './native';
import { Button, Page, Sheet, useApp } from './ui';

// Kelime sınırı Türkçe harflerle doğru çalışsın diye \b yerine harf olmayan karakter aranır.
const word = (list: string) => new RegExp(`(?<!\\p{L})(?:${list})(?!\\p{L})`, 'iu');
const RUDE = word(['aptal\\p{L}*', 'salak\\p{L}*', 'geri ?zekalı\\p{L}*', 'gerizekali\\p{L}*', 'şerefsiz\\p{L}*', 'serefsiz\\p{L}*', 'orospu\\p{L}*', 'piç\\p{L}*', 'amk', 'aq', 'amına', 'amcık\\p{L}*',
  'sik(?:tir|er|ey|ik|iş)\\p{L}*', 'yarrak\\p{L}*', 'göt(?:ün|veren|lek)?', 'ibne\\p{L}*', 'kahpe\\p{L}*', 'kaltak\\p{L}*', 'sürtük\\p{L}*', 'yavşak\\p{L}*', 'pezevenk\\p{L}*', 'gavat\\p{L}*', 'geber\\p{L}*',
  'öldür(?:ürüm|eceğim|ücem)', 'çıplak foto\\p{L}*', 'nude\\p{L}*', 'sevişelim', 'sevişir misin'].join('|'));
const MONEY = word(['iban\\p{L}*', 'para (?:gönder|yolla|at|lazım|ver)\\p{L}*', 'borç (?:ver|gönder|lazım)\\p{L}*', 'havale\\p{L}*', 'eft', 'papara\\p{L}*', 'kripto\\p{L}*', 'bitcoin\\p{L}*', 'yatırım (?:yap|fırsat|tavsiye)\\p{L}*',
  'hediye kart\\p{L}*', 'kontör\\p{L}*'].join('|'));
const lower = (t: string) => t.toLocaleLowerCase('tr');
export const isRude = (t: string) => RUDE.test(lower(t));
export const asksMoney = (t: string) => MONEY.test(lower(t)) || /TR\s?\d{2}(?:\s?\d{4}){3}/i.test(t);

/** Kırıcı olabilecek sözde bir kez sorar; göndermek yine kişinin kararı. Karar kimseye bildirilmez. */
export function useSure(onEdit?: () => void) {
  const [go, setGo] = useState<null | (() => void)>(null);
  const guard = (text: string, then: () => void) => (isRude(text) ? setGo(() => then) : then());
  const sheet = go && <Sheet title="Emin misin?" onClose={() => setGo(null)}><p className="metin">Bu mesaj karşı tarafı kırabilir ya da rahatsız edebilir. Şikayet edilen mesajlar hesabının kapanmasına yol açabilir.</p>
    <Button onClick={() => { setGo(null); onEdit?.(); }}>Mesajı değiştir</Button><Button kind="duz" onClick={() => { setGo(null); go(); }}>Yine de gönder</Button></Sheet>;
  return [sheet, guard] as const;
}

const TIPS: [string, string][] = [
  ['İlk buluşma kalabalık bir yerde olsun', 'Kafe, park, sinema gibi. Evine ya da arabasına çağıran biriyle ilk günden gitme.'],
  ['Birine haber ver', 'Kiminle, nerede ve saat kaçta buluşacağını bir yakınınla paylaş. Kabul edilen buluşma kartındaki “Yakınımla paylaş” bunu tek dokunuşla yapar.'],
  ['Kendi ulaşımınla git', 'İstediğin an kalkıp gidebilmelisin. İçeceğini gözünün önünden ayırma.'],
  ['Para gönderme', 'Hikâyesi ne kadar inandırıcı olursa olsun, yüz yüze tanımadığın birine para, IBAN, kod ya da hediye kartı verme.'],
  ['Uygulamadan çıkmak için acele etme', 'Hemen başka uygulamaya geçmek isteyen ama hiç buluşamayan biri sahte olabilir. Buradaki sohbeti şikayet edebilirsin, dışarıdakini edemeyiz.'],
  ['İçin rahat değilse bitir', 'Açıklama borcun yok. Eşleşmeyi kaldırabilir, engelleyebilir, şikayet edebilirsin; karşı taraf şikayeti kimin yaptığını görmez.'],
];
export function SafetyPage({ onBack }: { onBack(): void }) {
  return (
    <Page title="Güvenli buluşma" onBack={onBack}><div className="ic">
      <ul className="ogutler">{TIPS.map(([t, d]) => <li key={t}><b>{t}</b><p>{d}</p></li>)}</ul>
      <h3 className="baslik">Yardım</h3>
      <ul className="liste"><li><a href="tel:112"><span className="orta"><b>112 Acil</b><small>Tehlikedeysen hemen ara</small></span></a></li><li><a href="tel:183"><span className="orta"><b>ALO 183 Sosyal Destek</b><small>Şiddet, istismar ve destek için 7/24</small></span></a></li></ul>
      <p className="ipucu">Kadınlar için Emniyet’in KADES uygulaması tek tuşla polis çağırır.</p></div></Page>
  );
}

export function useShare() {
  const { toast } = useApp();
  return async (text: string) => { const how = await share(text); if (how === 'copied') toast('Metin kopyalandı. İstediğin kişiye yapıştırabilirsin.'); if (how === 'failed') toast('Paylaşılamadı.'); };
}
