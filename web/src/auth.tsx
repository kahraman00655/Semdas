import React, { useState } from 'react';
import { textOf, codeOf } from './errors';
import type { Backend } from './types';
import { Button } from './ui';
import { Legal } from './legal';

type Step = 'ilk' | 'kayit' | 'giris' | 'kod' | 'unuttum' | 'sifirla';
export function Auth({ api, onIn }: { api: Backend; onIn(): void }) {
  const [step, setStep] = useState<Step>('ilk');
  const [email, setEmail] = useState(''); const [pw, setPw] = useState(''); const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false); const [err, setErr] = useState(''); const [note, setNote] = useState('');
  const [legal, setLegal] = useState('');
  const go = (s: Step) => { setStep(s); setErr(''); setNote(''); setCode(''); };
  const run = async (f: () => Promise<void>) => {
    setBusy(true); setErr('');
    try { await f(); } catch (e) { codeOf(e) === 'email_not_confirmed' ? (go('kod'), setNote('E-postana gelen kodu gir.'), api.resend(email).catch(() => {})) : setErr(textOf(e)); }
    setBusy(false);
  };
  const submit = (e: React.FormEvent) => {
    e.preventDefault(); const mail = email.trim();
    if (step === 'kayit') {
      if (pw.length < 8) return setErr('Şifre en az 8 karakter olmalı.');
      run(async () => { if ((await api.signUp(mail, pw)) === 'in') onIn(); else go('kod'); });
    }
    if (step === 'giris') run(async () => { await api.signIn(mail, pw); onIn(); });
    if (step === 'kod') run(async () => { await api.verify('signup', mail, code.trim()); onIn(); });
    if (step === 'unuttum') run(async () => { await api.recover(mail); setPw(''); go('sifirla'); });
    if (step === 'sifirla') {
      if (pw.length < 8) return setErr('Yeni şifre en az 8 karakter olmalı.');
      run(async () => { await api.verify('recovery', mail, code.trim()); await api.setPassword(pw); onIn(); });
    }
  };
  if (legal) return <Legal page={legal} onBack={() => setLegal('')} />;
  if (step === 'ilk') return (
    <div className="karsilama">
      <div className="karsilama-tabela"><i /><i /><i /><i /><h1 className="plaka">SEMTDAŞ</h1><p>Şu an buradaysan, tanışabilirsin.</p></div>
      <div className="karsilama-alt">
        <p>Mahallene ya da oturduğun mekâna check-in yap, aynı şehirdeki insanları keşfet. İkiniz de beğenirse sohbet açılır.</p>
        <Button kind="sari" onClick={() => go('kayit')}>Hesap aç</Button>
        <Button kind="ikincil" onClick={() => go('giris')}>Giriş yap</Button>
        <small>18 yaş ve üzeri içindir. <button type="button" className="bag" onClick={() => setLegal('kosullar')}>Koşullar</button> ve <button type="button" className="bag" onClick={() => setLegal('gizlilik')}>gizlilik</button></small>
      </div>
    </div>
  );
  const title = { kayit: 'Hesap aç', giris: 'Giriş yap', kod: 'E-postanı doğrula', unuttum: 'Şifreni yenile', sifirla: 'Yeni şifre belirle' }[step];
  return (
    <form className="form tam" onSubmit={submit}>
      <button type="button" className="bag geri" onClick={() => go(step === 'unuttum' || step === 'sifirla' ? 'giris' : 'ilk')}>Geri</button>
      <h1>{title}</h1>
      {(step === 'kod' || step === 'sifirla') && <p className="metin"><b>{email.trim()}</b> adresine bir kod gönderdik.</p>}
      {step === 'unuttum' && <p className="metin">E-postana bir kod göndereceğiz.</p>}
      {step !== 'kod' && step !== 'sifirla' && <label className="alan">E-posta<input type="email" autoComplete="email" inputMode="email" required value={email} onChange={(e) => setEmail(e.target.value)} /></label>}
      {(step === 'kod' || step === 'sifirla') && <label className="alan">Kod<input inputMode="numeric" autoComplete="one-time-code" pattern="[0-9 ]{6,10}" required value={code} onChange={(e) => setCode(e.target.value)} /></label>}
      {(step === 'kayit' || step === 'giris' || step === 'sifirla') && <label className="alan">{step === 'sifirla' ? 'Yeni şifre' : 'Şifre'}<input type="password" autoComplete={step === 'giris' ? 'current-password' : 'new-password'} required value={pw} onChange={(e) => setPw(e.target.value)} /></label>}
      {err && <p className="hata" role="alert">{err}</p>}{note && <p className="ipucu" role="status">{note}</p>}
      <Button type="submit" busy={busy}>{{ kayit: 'Hesap aç', giris: 'Giriş yap', kod: 'Doğrula', unuttum: 'Kod gönder', sifirla: 'Şifreyi kaydet' }[step]}</Button>
      {step === 'giris' && <Button kind="duz" onClick={() => go('unuttum')}>Şifremi unuttum</Button>}
      {step === 'kod' && <Button kind="duz" onClick={() => run(async () => { await api.resend(email.trim()); setNote('Yeni kod gönderildi.'); })}>Yeni kod gönder</Button>}
    </form>
  );
}
