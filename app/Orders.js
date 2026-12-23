import { useEffect, useState, useCallback } from 'react';
import QRCode from 'qrcode';
import { ReviewForm } from './Reviews';
import { db, q, time, statusText } from '../lib/supabase';
export default function Orders({ user, run }) {
  const [orders, setOrders] = useState(null), [qr, setQr] = useState({});
  const load = useCallback(() => run(async () => setOrders(await q(db.from('orders')
    .select('*, stores(name, pay_qr_url), pickup_reservations(queue_no, pickup_slots(starts_at))')
    .eq('buyer_id', user.id).order('created_at', { ascending:false })))), [user.id, run]);
  useEffect(() => { load(); }, [load]);
  const show = id => run(async () => {
    const token = await q(db.rpc('issue_pickup_token', { p_order: id }));
    setQr({ [id]: await QRCode.toDataURL(token, { width: 440 }) });
  });
  if (!orders) return <p>กำลังโหลดคิว…</p>;
  return <>
    <p><button className="plain" onClick={load}>อัปเดตสถานะ</button></p>
    {!orders.length && <p>ยังไม่มีคิว เลือกสินค้าจากแท็บ “ร้านค้า”</p>}
    {orders.map(o => { const r = o.pickup_reservations; const open = !['completed','cancelled'].includes(o.status);
      return <article className="ticket" key={o.id}><b>{r?.queue_no}</b><div>
        <strong>{o.stores.name}</strong><br/>
        {r && new Date(r.pickup_slots.starts_at).toLocaleDateString('th-TH',{timeZone:'Asia/Bangkok'})} {r && time(r.pickup_slots.starts_at)} น.<br/>
        {statusText[o.status]}, {o.total} บาท
        {open && <div className="row"><button onClick={() => show(o.id)}>แสดง QR</button>
          {o.status==='pending' && o.payment_status==='unpaid' && <button className="plain" onClick={async () => { await run(() => q(db.rpc('cancel_order',{p_order:o.id})),'ยกเลิกคิวแล้ว'); load(); }}>ยกเลิกคิว</button>}</div>}
        {open && qr[o.id] && <img src={qr[o.id]} alt="QR รับสินค้า"/>}
        {open && o.payment_status==='unpaid' && o.stores.pay_qr_url && <details><summary>QR จ่ายเงินของร้าน</summary><img src={o.stores.pay_qr_url} alt="QR จ่ายเงิน"/></details>}
        {o.status==='completed' && <ReviewForm order={o} run={run}/>}
      </div></article>; })}
  </>;
}
