import { useEffect, useState } from 'react';
import { Reviews } from './Reviews';
import { db, q, time, today } from '../lib/supabase';
export default function Shop({ run, go, picked }) {
  const [stores, setStores] = useState(null), [store, setStore] = useState(picked || '');
  const [products, setProducts] = useState([]), [cart, setCart] = useState({});
  const [date, setDate] = useState(today()), [slots, setSlots] = useState([]), [slot, setSlot] = useState('');
  const [busy, setBusy] = useState(false), [tick, setTick] = useState(0);
  useEffect(() => { run(async () => setStores(await q(db.from('stores').select().eq('is_open', true)))); }, [run]);
  useEffect(() => {
    setSlot(''); if (!store) return;
    run(async () => {
      setProducts(await q(db.from('products').select().eq('store_id', store).eq('is_active', true)));
      setSlots(await q(db.rpc('get_slots', { p_store: store, p_date: date })));
    });
  }, [store, date, tick, run]);
  const [stats, setStats] = useState({}), [favS, setFavS] = useState([]), [favP, setFavP] = useState([]);
  const loadFav = () => run(async () => {
    setFavS((await q(db.from('favorite_stores').select())).map(x => x.store_id));
    setFavP((await q(db.from('favorite_products').select())).map(x => x.product_id));
    setStats(Object.fromEntries((await q(db.rpc('store_stats'))).map(x => [x.store_id, x])));
  });
  useEffect(() => { loadFav(); }, []);
  const toggle = async (table, column, id, on) => {
    await run(() => q(on ? db.from(table).delete().eq(column, id) : db.from(table).insert({ [column]: id })), on ? 'นำออกจากรายการโปรดแล้ว' : 'เพิ่มในรายการโปรดแล้ว');
    loadFav();
  };
  const sorted = [...(stores || [])].sort((a, b) => favS.includes(b.id) - favS.includes(a.id) || (stats[b.id]?.sold || 0) - (stats[a.id]?.sold || 0));
  const items = Object.entries(cart).filter(([,n]) => n > 0).map(([product_id, quantity]) => ({ product_id, quantity }));
  async function order() {
    setBusy(true);
    const ok = await run(() => q(db.rpc('place_order', { p_slot: slot, p_items: items })), 'สั่งซื้อแล้ว ดูหมายเลขคิวได้ด้านล่าง');
    setBusy(false); if (ok) go('orders'); else setTick(tick + 1);
  }
  if (!stores) return <p>กำลังโหลดร้านค้า…</p>;
  if (!stores.length) return <p>ยังไม่มีร้านเปิดอยู่ ลองสร้างร้านที่แท็บ “ร้านของฉัน”</p>;
  return <>
    <h2>เลือกร้าน</h2>
    <select value={store} onChange={e => { setStore(e.target.value); setCart({}); }}>
      <option value="">เลือกร้าน</option>{sorted.map(s => <option key={s.id} value={s.id}>{favS.includes(s.id) ? '♥ ' : ''}{s.name}{stats[s.id]?.average ? `, ${stats[s.id].average} ดาว` : ''}, ขายแล้ว {stats[s.id]?.sold || 0}</option>)}
    </select>
    {store && <>
      <div className="row"><button className="plain" onClick={() => toggle('favorite_stores','store_id',store,favS.includes(store))}>{favS.includes(store) ? '♥ ร้านโปรด' : '♡ บันทึกร้าน'}</button>
        <button className="plain" onClick={async () => { if (await run(() => q(db.from('conversations').upsert({ store_id: store }, { onConflict:'store_id,buyer_id', ignoreDuplicates:true })))) go('chat'); }}>แชทกับร้าน</button></div>
      {!products.length && <p>ร้านนี้ยังไม่มีสินค้า</p>}
      {products.map(p => <label className="row item" key={p.id}><span>{p.name}, {p.price} บาท (เหลือ {p.stock})</span>
        <button className="plain" aria-label="รายการโปรด" onClick={e => { e.preventDefault(); toggle('favorite_products','product_id',p.id,favP.includes(p.id)); }}>{favP.includes(p.id) ? '♥' : '♡'}</button>
        <input type="number" min="0" max={p.stock} value={cart[p.id] || 0} onChange={e => setCart({...cart,[p.id]:Math.floor(+e.target.value)})}/></label>)}
      <h2>เวลารับ</h2>
      <input type="date" min={today()} value={date} onChange={e => { setDate(e.target.value); setSlot(''); }}/>
      {!slots.length && <p>วันนี้ยังไม่มีช่วงเวลาให้จอง ลองเลือกวันอื่น</p>}
      <div className="row">{slots.map(s => <button key={s.slot_id} className={slot===s.slot_id?'':'plain'} disabled={s.state!=='available'} onClick={() => setSlot(s.slot_id)}>
        {time(s.starts_at)}–{time(s.ends_at)} {s.state==='full'?'เต็ม':s.state==='closed'?'ปิด':`ว่าง ${s.capacity-s.booked}`}</button>)}</div>
      <p><button disabled={!slot || !items.length || busy} onClick={order}>{busy ? 'กำลังสั่งซื้อ…' : 'สั่งซื้อและจองคิว'}</button></p>
      <Reviews store={store} run={run}/>
    </>}
  </>;
}
