import { useEffect, useState, useCallback } from 'react';
import { db, q } from '../lib/supabase';
const label = { waiting:'รอครัวรับ', cooking:'กำลังทำ', served:'เสิร์ฟแล้ว' };
export default function Customer({ table }) {
  const [d, setD] = useState(null), [cart, setCart] = useState({}), [tab, setTab] = useState('menu'), [error, setError] = useState(''), [busy, setBusy] = useState(false);
  const call = useCallback(async (extra = {}) => {
    try { setD(await q(db.rpc('r_table', { p_table: table, ...extra }))); setError(''); return true; }
    catch (e) { setError(e.message === 'bad_table' ? 'QR โต๊ะนี้ใช้ไม่ได้ กรุณาเรียกพนักงาน' : 'ทำรายการไม่สำเร็จ ลองอีกครั้ง'); return false; }
  }, [table]);
  useEffect(() => { call(); const t = setInterval(call, 6000); return () => clearInterval(t); }, [call]);
  if (!d) return <main>{error || 'กำลังโหลดเมนู…'}</main>;
  const chosen = d.menu.filter(i => cart[i.id]);
  const sum = chosen.reduce((s, i) => s + i.price * cart[i.id], 0), due = d.orders.reduce((s, o) => s + o.total, 0);
  const add = (id, n) => setCart(c => ({ ...c, [id]: Math.max(0, Math.min(50, (c[id] || 0) + n)) }));
  async function send() {
    setBusy(true);
    if (await call({ p_items: chosen.map(i => ({ id: i.id, qty: cart[i.id] })) })) { setCart({}); setTab('status'); }
    setBusy(false);
  }
  const line = i => <div className="menu" key={i.id}>{i.image ? <img src={i.image} alt={i.name}/> : <div className="noimg">ไม่มีรูป</div>}
    <div><b>{i.name}</b><br/><strong>฿{i.price}</strong></div>
    <div className="qty">{cart[i.id] > 0 && <><button className="plain" onClick={() => add(i.id, -1)}>−</button><b>{cart[i.id]}</b></>}<button onClick={() => add(i.id, 1)}>+</button></div></div>;
  return <main>
    <h1>{d.name} · โต๊ะ {d.table}</h1>
    {error && <p className="item">{error}</p>}
    {tab === 'menu' && <>{d.banner && <img className="hero" src={d.banner} alt=""/>}
      {[...new Set(d.menu.map(i => i.category))].map(c => <section key={c}><h2>{c}</h2>{d.menu.filter(i => i.category === c).map(line)}</section>)}
      {!d.menu.length && <p>ร้านยังไม่ได้เพิ่มเมนู</p>}</>}
    {tab === 'cart' && <><h2>ตะกร้า</h2>{!chosen.length && <p>ยังไม่ได้เลือกอาหาร</p>}{chosen.map(line)}
      {chosen.length > 0 && <button className="wide" disabled={busy} onClick={send}>{busy ? 'กำลังส่ง…' : `ยืนยันสั่ง ฿${sum}`}</button>}</>}
    {tab === 'status' && <><h2>รายการที่สั่ง</h2>{!d.orders.length && <p>ยังไม่มีรายการ</p>}
      {d.orders.map(o => <div className="item" key={o.id}><b>{label[o.status]}</b><br/>{o.items.map(i => `${i.name} × ${i.qty}`).join(', ')}</div>)}</>}
    {tab === 'pay' && <><h2>ยอดที่ต้องจ่าย ฿{due}</h2>
      {due > 0 ? <>{d.pay_qr ? <img className="preview" src={d.pay_qr} alt="QR พร้อมเพย์"/> : <p>กรุณาจ่ายที่เคาน์เตอร์</p>}
        <button className="wide" disabled={d.orders.every(o => o.pay_told)} onClick={() => call({ p_pay: true })}>{d.orders.every(o => o.pay_told) ? 'แจ้งแล้ว รอร้านตรวจสอบ' : 'แจ้งว่าจ่ายแล้ว'}</button></> : <p>ไม่มียอดค้างชำระ</p>}</>}
    <nav className="row">{[['menu','เมนู'],['cart',`ตะกร้า (${chosen.reduce((n, i) => n + cart[i.id], 0)})`],['status','กำลังทำ'],['pay','จ่ายเงิน']].map(([k,l]) =>
      <button key={k} className={tab === k ? '' : 'plain'} onClick={() => setTab(k)}>{l}</button>)}</nav>
  </main>;
}
