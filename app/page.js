'use client';
import { useEffect, useState, useCallback } from 'react';
import { db } from '../lib/supabase';
import Auth from './Auth'; import Shop from './Shop'; import Orders from './Orders'; import Seller from './Seller';
import Chat from './Chat';
import Home from './Home'; import Notes from './Notes';
import { message } from '../lib/supabase';

export default function Page() {
  const [user, setUser] = useState(undefined);
  const [tab, setTab] = useState('shop'), [picked, setPicked] = useState('');
  const [note, setNote] = useState('');
  useEffect(() => {
    const { data } = db.auth.onAuthStateChange((_, s) => setUser(s?.user ?? null));
    return () => data.subscription.unsubscribe();
  }, []);
  // run an action, then show success or the error
  const run = useCallback(async (fn, ok) => {
    try { await fn(); setNote(ok || ''); return true; } catch (e) { setNote(message(e)); return false; }
  }, []);
  if (user === undefined) return <main>กำลังโหลด…</main>;
  const View = { shop: Shop, orders: Orders, chat: Chat, home: Home, seller: Seller }[tab];
  return <>
    {note && <div className="note" role="status" onClick={() => setNote('')}>{note} (แตะเพื่อปิด)</div>}
    <main>
      <h1>คิวรับของ</h1>
      {!user ? <Auth run={run}/> : <>
        <nav className="row">
          {[['shop','หน้าแรก'],['home','สำหรับคุณ'],['orders','คิวของฉัน'],['chat','แชท'],['seller','ร้านของฉัน']].map(([k,l]) =>
            <button key={k} className={tab===k?'':'plain'} onClick={() => setTab(k)}>{l}</button>)}
          <button className="plain" onClick={() => db.auth.signOut()}>ออกจากระบบ</button>
        </nav>
        <Notes run={run}/>
        <View user={user} run={run} picked={picked} go={(t, s) => { setPicked(s || ''); setTab(t); }}/>
      </>}
    </main></>;
}
