import { useEffect, useState, useCallback } from 'react';
import { db, q, time, statusText } from '../lib/supabase';
import { Reviews } from './Reviews';
import Scanner from './Scanner';
export default function Seller({ user, run }) {
  const [store, setStore] = useState(undefined), [orders, setOrders] = useState([]), [f, setF] = useState({}), [slots, setSlots] = useState([]), [products, setProducts] = useState([]);
  const load = useCallback(() => run(async () => {
    const [s] = await q(db.from('stores').select().eq('owner_id', user.id).limit(1));
    setStore(s || null);
    if (s) setSlots(await q(db.from('pickup_slots').select().eq('store_id', s.id).gt('starts_at', new Date().toISOString()).order('starts_at')));
    if (s) setProducts(await q(db.from('products').select().eq('store_id', s.id)));
    if (s) setOrders(await q(db.from('orders').select('*, pickup_reservations(queue_no, pickup_slots(starts_at)), order_items(quantity, products(name))')
      .eq('store_id', s.id).order('created_at', { ascending:false })));
  }), [user.id, run]);
  useEffect(() => { load(); }, [load]);
  const input = (k, label, type='text') => <input type={type} aria-label={label} placeholder={label} value={f[k]||''} onChange={e => setF({...f,[k]:e.target.value})}/>;
  const save = async (fn, ok) => { if (await run(fn, ok)) { setF({}); load(); } };
  if (store === undefined) return <p>กำลังโหลดร้าน…</p>;
  if (!store) return <div className="row">{input('shop','ชื่อร้าน')}<button onClick={() => save(() => q(db.from('stores').insert({owner_id:user.id,name:f.shop})),'เปิดร้านแล้ว')}>เปิดร้าน</button></div>;
  const bkk = v => new Date(v + '+07:00').toISOString();
  return <>
    <h2>{store.name}</h2>
    <p><button className="plain" onClick={() => save(() => q(db.from('stores').update({ is_open: !store.is_open }).eq('id', store.id)), 'เปลี่ยนสถานะร้านแล้ว')}>{store.is_open ? 'ร้านเปิดอยู่ (แตะเพื่อปิด)' : 'ร้านปิดอยู่ (แตะเพื่อเปิด)'}</button></p>
    <h2>สแกนรับสินค้า</h2><Scanner run={run} done={load}/>
    <h2>เพิ่มสินค้า</h2><div className="row">{input('name','ชื่อสินค้า')}{input('price','ราคา','number')}{input('stock','จำนวน','number')}{input('category','หมวดหมู่')}
      <button onClick={() => save(() => q(db.from('products').insert({store_id:store.id,name:f.name,price:f.price,stock:f.stock,category:f.category||'ทั่วไป'})),'เพิ่มสินค้าแล้ว')}>เพิ่มสินค้า</button></div>
    {products.map(p => <div className="row item" key={p.id}><span>{p.name}, เหลือ {p.stock}</span>
      <label>ราคา <input type="number" min="0" defaultValue={p.price} onBlur={e => +e.target.value !== +p.price && save(() => q(db.from('products').update({ price: e.target.value }).eq('id', p.id)), 'แก้ราคาแล้ว')}/></label></div>)}
    <h2>เปิดช่วงเวลารับ</h2><div className="row"><label>เริ่ม {input('from','เริ่ม','datetime-local')}</label><label>ถึง {input('to','ถึง','datetime-local')}</label>{input('cap','รับได้กี่คิว','number')}
      <button disabled={!f.from||!f.to||!f.cap} onClick={() => save(() => q(db.from('pickup_slots').insert({store_id:store.id,starts_at:bkk(f.from),ends_at:bkk(f.to),capacity:f.cap})),'เปิดช่วงเวลาแล้ว')}>เปิดช่วงเวลา</button></div>
    <Reviews store={store.id} run={run} owner/>
    <h2>คิวของร้าน</h2><button className="plain" onClick={load}>อัปเดตคิว</button>
    {!orders.length && <p>ยังไม่มีออเดอร์</p>}
    {orders.map(o => { const r = o.pickup_reservations;
      const act = (a, label) => <button onClick={() => save(() => q(db.rpc('advance_order',{p_order:o.id,p_action:a})),'บันทึกแล้ว')}>{label}</button>;
      return <article className="ticket" key={o.id}><b>{r?.queue_no}</b><div>
        {r && new Date(r.pickup_slots.starts_at).toLocaleDateString('th-TH',{timeZone:'Asia/Bangkok'})} {r && time(r.pickup_slots.starts_at)} น., {statusText[o.status]}, {o.payment_status==='paid'?'จ่ายแล้ว':'ยังไม่จ่าย'}<br/>
        {o.order_items.map(i => `${i.products.name} × ${i.quantity}`).join(', ')}
        <div className="row">{o.status==='pending' && act('prepare','เริ่มเตรียม')}{o.status==='preparing' && act('ready','พร้อมรับ')}
          {o.payment_status==='unpaid' && !['cancelled','completed'].includes(o.status) && act('paid','รับเงินแล้ว')}
          {!['cancelled','completed'].includes(o.status) && <select aria-label="เลื่อนคิว" value="" onChange={e => save(() => q(db.rpc('reschedule', { p_order: o.id, p_slot: e.target.value })), 'เลื่อนคิวแล้ว')}>
            <option value="">เลื่อนเวลา…</option>{slots.filter(x => !x.is_closed).map(x => <option key={x.id} value={x.id}>{new Date(x.starts_at).toLocaleString('th-TH', { timeZone:'Asia/Bangkok' })}</option>)}</select>}</div>
      </div></article>; })}
  </>;
}
