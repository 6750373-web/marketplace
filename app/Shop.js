import { useEffect, useState } from 'react';
import { Reviews } from './Reviews';
import { db, q, time, today } from '../lib/supabase';
export default function Shop({ run, go, picked }) {
  const [stores, setStores] = useState(null), [stats, setStats] = useState({}), [store, setStore] = useState(picked || ''), [find, setFind] = useState('');
  const [products, setProducts] = useState([]), [cart, setCart] = useState({});
  const [date, setDate] = useState(today()), [slots, setSlots] = useState([]), [slot, setSlot] = useState('');
  const [favS, setFavS] = useState([]), [favP, setFavP] = useState([]), [busy, setBusy] = useState(false), [tick, setTick] = useState(0);
  const loadFav = () => run(async () => {
    setFavS((await q(db.from('favorite_stores').select())).map(x => x.store_id));
    setFavP((await q(db.from('favorite_products').select())).map(x => x.product_id));
  });
  useEffect(() => { loadFav(); run(async () => {
    setStats(Object.fromEntries((await q(db.rpc('store_stats'))).map(x => [x.store_id, x])));
    setStores(await q(db.from('stores').select().eq('is_open', true)));
  }); }, [run]);
  useEffect(() => {
    setSlot(''); if (!store) return;
    run(async () => {
      setProducts(await q(db.from('products').select().eq('store_id', store).eq('is_active', true)));
      setSlots(await q(db.rpc('get_slots', { p_store: store, p_date: date })));
    });
  }, [store, date, tick, run]);
  const toggle = async (table, column, id, on) => {
    await run(() => q(on ? db.from(table).delete().eq(column, id) : db.from(table).insert({ [column]: id })));
    loadFav();
  };
  if (!stores) return <p>กำลังโหลดร้านค้า…</p>;
  const current = stores.find(s => s.id === store);
  const rating = s => `★ ${stats[s.id]?.average || 'ใหม่'} · ขายแล้ว ${stats[s.id]?.sold || 0}`;
  const banner = s => <div className="banner" style={s.banner_url ? { backgroundImage: `url("${s.banner_url}")` } : null}>{!s.banner_url && s.name}</div>;

  if (!current) {
    const shown = stores.filter(s => s.name.toLowerCase().includes(find.toLowerCase()))
      .sort((a, b) => favS.includes(b.id) - favS.includes(a.id) || (stats[b.id]?.sold || 0) - (stats[a.id]?.sold || 0));
    return <>
      <input className="search" placeholder="🔍 ค้นหาร้านค้า" value={find} onChange={e => setFind(e.target.value)}/>
      <h2>ร้านค้าแนะนำ</h2>
      {!shown.length && <p>ไม่พบร้านที่เปิดอยู่</p>}
      <div className="grid">{shown.map(s => <button className="store" key={s.id} onClick={() => { setStore(s.id); setCart({}); }}>
        {banner(s)}<span><b>{favS.includes(s.id) && '♥ '}{s.name}</b><small>{rating(s)}</small></span></button>)}</div>
    </>;
  }

  const items = Object.entries(cart).filter(([,n]) => n > 0).map(([product_id, quantity]) => ({ product_id, quantity }));
  const count = items.reduce((n, i) => n + i.quantity, 0);
  const total = products.reduce((n, p) => n + p.price * (cart[p.id] || 0), 0);
  const add = (p, n) => setCart({ ...cart, [p.id]: Math.max(0, Math.min(p.stock, (cart[p.id] || 0) + n)) });
  async function order() {
    setBusy(true);
    const ok = await run(() => q(db.rpc('place_order', { p_slot: slot, p_items: items })), 'สั่งซื้อแล้ว');
    setBusy(false); if (ok) go('orders'); else setTick(tick + 1);
  }
  return <>
    <button className="plain" onClick={() => { setStore(''); setCart({}); }}>← ร้านทั้งหมด</button>
    <div className="hero">{banner(current)}</div>
    <h2>{current.name}</h2><small>{rating(current)}</small>
    <div className="row"><button className="plain" onClick={() => toggle('favorite_stores','store_id',store,favS.includes(store))}>{favS.includes(store) ? '♥ ร้านโปรด' : '♡ บันทึกร้าน'}</button>
      <button className="plain" onClick={async () => { if (await run(() => q(db.from('conversations').upsert({ store_id: store }, { onConflict:'store_id,buyer_id', ignoreDuplicates:true })))) go('chat'); }}>แชทกับร้าน</button></div>
    <h2>เมนู</h2>
    {!products.length && <p>ร้านนี้ยังไม่มีสินค้า</p>}
    {products.map(p => <div className="menu" key={p.id}>
      {p.image_url ? <img src={p.image_url} alt={p.name}/> : <div className="noimg">ไม่มีรูป</div>}
      <div><b>{p.name}</b><br/><small>{p.stock ? `เหลือ ${p.stock}` : 'หมด'}</small><br/><strong>฿{p.price}</strong></div>
      <div className="qty"><button className="plain" aria-label="รายการโปรด" onClick={() => toggle('favorite_products','product_id',p.id,favP.includes(p.id))}>{favP.includes(p.id) ? '♥' : '♡'}</button>
        {cart[p.id] > 0 && <><button className="plain" aria-label="ลด" onClick={() => add(p, -1)}>−</button><b>{cart[p.id]}</b></>}
        <button aria-label="เพิ่ม" disabled={(cart[p.id] || 0) >= p.stock} onClick={() => add(p, 1)}>+</button></div>
    </div>)}
    <h2>เวลารับ</h2>
    <input type="date" min={today()} value={date} onChange={e => { setDate(e.target.value); setSlot(''); }}/>
    {!slots.length && <p>วันนี้ยังไม่มีช่วงเวลาให้จอง</p>}
    <div className="row">{slots.map(s => <button key={s.slot_id} className={slot===s.slot_id?'':'plain'} disabled={s.state!=='available'} onClick={() => setSlot(s.slot_id)}>
      {time(s.starts_at)}–{time(s.ends_at)} {s.state==='full'?'เต็ม':s.state==='closed'?'ปิด':`ว่าง ${s.capacity-s.booked}`}</button>)}</div>
    <Reviews store={store} run={run}/>
    {count > 0 && <button className="cart" disabled={!slot || busy} onClick={order}>{busy ? 'กำลังสั่งซื้อ…' : slot ? `สั่ง ${count} รายการ · ฿${total}` : `${count} รายการ · ฿${total} · เลือกเวลารับก่อน`}</button>}
  </>;
}
