import { useEffect, useState } from 'react';
import { db, q, statusText, message } from '../lib/supabase';
export default function Scanner({ run, done }) {
  const [on, setOn] = useState(false), [found, setFound] = useState(null);
  useEffect(() => {
    if (!on) return;
    let scanner, stopped = false, started;
    started = import('html5-qrcode').then(async ({ Html5Qrcode }) => {
      if (stopped) return;
      scanner = new Html5Qrcode('reader');
      let seen = false;
      await scanner.start({ facingMode: 'environment' }, { fps: 8, qrbox: 220 }, async token => {
        if (seen) return; seen = true;
        await run(async () => setFound({ token, ...(await q(db.rpc('preview_pickup', { p_token: token }))) }));
        setOn(false);
      });
    }).catch(e => { run(() => { throw new Error('เปิดกล้องไม่ได้: ' + message(e instanceof Error ? e : { message: String(e) })); }); setOn(false); });
    return () => { stopped = true; started.then(() => scanner?.isScanning && scanner.stop()); };
  }, [on, run]);
  return <>
    <button onClick={() => { setFound(null); setOn(!on); }}>{on ? 'ปิดกล้อง' : 'เปิดกล้องสแกน'}</button>
    {on && <div id="reader"/>}
    {found && <div className="item">
      <strong>คิว {found.queue_no}, {found.buyer}</strong><br/>
      {found.items.map(i => `${i.name} × ${i.quantity}`).join(', ')}<br/>
      {statusText[found.status]}, {found.payment_status==='paid'?'จ่ายแล้ว':'ยังไม่จ่าย'} {found.used && '(ใช้ QR แล้ว)'}<br/>
      <button disabled={found.used||found.revoked||found.expired||found.status!=='ready'||found.payment_status!=='paid'}
        onClick={async () => { if (await run(() => q(db.rpc('confirm_pickup',{p_token:found.token})),'ส่งมอบแล้ว')) { setFound(null); done(); } }}>ยืนยันการส่งมอบ</button>
    </div>}
  </>;
}
