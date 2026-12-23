import { useEffect, useState, useCallback, useRef } from 'react';
import { shrink } from './Admin';
import { db, q } from '../lib/supabase';
const label = { waiting:'รอครัวรับ', cooking:'กำลังทำ', served:'เสิร์ฟแล้ว' };
export default function Customer({ table }) {
  const [d, setD] = useState(null), [cart, setCart] = useState({}), [tab, setTab] = useState('menu'), [error, setError] = useState(''), [busy, setBusy] = useState(false);
  // the round this tab belongs to; a fresh scan opens a new tab and so starts without one
  const visit = useRef(null);
  const [slip, setSlip] = useState('');
  async function sendSlip() {
    setBusy(true);
    try { await q(db.rpc('r_slip', { p_table: table, p_visit: visit.current, p_image: slip })); setSlip(''); await call(); }
    catch { await call(); setError('ส่งสลิปไม่สำเร็จ ลองอีกครั้งหรือเรียกคนเก็บเงิน'); }
    setBusy(false);
  }
  const call = useCallback(async (extra = {}) => {
    try {
      const x = await q(db.rpc('r_visit', { p_table: table, p_visit: visit.current, ...extra }));
      if (x.ended) { setCart({}); setD(x); return false; }
      visit.current = x.visit; sessionStorage.setItem('visit:' + table, x.visit); setD(x); setError(''); return true;
    } catch (e) { setError(e.message === 'bad_table' ? 'QR โต๊ะนี้ใช้ไม่ได้ กรุณาเรียกพนักงาน' : 'ทำรายการไม่สำเร็จ ลองอีกครั้ง'); return false; }
  }, [table]);
  useEffect(() => { visit.current = sessionStorage.getItem('visit:' + table); call(); const t = setInterval(call, 5000); return () => clearInterval(t); }, [call, table]);
  if (!d) return <main>{error || 'กำลังโหลดเมนู…'}</main>;
  if (d.ended) return <main><h1>โต๊ะ {d.table}</h1><p>รอบนี้ปิดแล้ว ขอบคุณที่ใช้บริการ</p>
    <button className="wide" onClick={() => { sessionStorage.removeItem('visit:' + table); visit.current = null; setD(null); setTab('menu'); call(); }}>เริ่มสั่งอาหารเลย</button></main>;
  const menu = d.menu.map(i => ({ ...i, full: i.price, price: i.promo_price && i.promo_price < i.price ? i.promo_price : i.price }));
  const price = i => <strong>฿{i.price}{i.price < i.full && <> <s>฿{i.full}</s></>}</strong>;
  const tags = i => <span>{i.recommended && <span className="tag">แนะนำ</span>} {i.price < i.full && <span className="tag">โปร</span>}</span>;
  const picks = [['⭐ เมนูแนะนำ', menu.filter(i => i.recommended)], ['🔥 โปรโมชั่น', menu.filter(i => i.price < i.full)]].filter(x => x[1].length);
  const chosen = menu.filter(i => cart[i.id]);
  const sum = chosen.reduce((s, i) => s + i.price * cart[i.id], 0), due = d.orders.reduce((s, o) => s + o.total, 0);
  const add = (id, n) => setCart(c => ({ ...c, [id]: Math.max(0, Math.min(50, (c[id] || 0) + n)) }));
  async function send() {
    setBusy(true);
    if (await call({ p_items: chosen.map(i => ({ id: i.id, qty: cart[i.id] })) })) { setCart({}); setTab('status'); }
    setBusy(false);
  }
  const line = i => <div className="menu" key={i.id}>{i.image ? <img src={i.image} alt={i.name}/> : <div className="noimg">ไม่มีรูป</div>}
    <div><b>{i.name}</b><br/>{price(i)}</div>
    <div className="qty">{cart[i.id] > 0 && <><button className="plain" onClick={() => add(i.id, -1)}>−</button><b>{cart[i.id]}</b></>}<button onClick={() => add(i.id, 1)}>+</button></div></div>;
  const card = i => <div className="food" key={i.id}>{i.image ? <img src={i.image} alt={i.name}/> : <div className="noimg">ไม่มีรูป</div>}
    <div><b>{i.name}</b>{tags(i)}{price(i)}<div className="qty">{cart[i.id] > 0 && <><button className="plain" onClick={() => add(i.id, -1)}>−</button><b>{cart[i.id]}</b></>}<button onClick={() => add(i.id, 1)}>+</button></div></div></div>;
  return <main>
    <h1>{d.name} · โต๊ะ {d.table}</h1>
    {error && <p className="item">{error}</p>}
    {tab === 'menu' && <>{d.banner && <img className="hero" src={d.banner} alt=""/>}
      <div className="chips sticky">{[...new Set(d.menu.map(i => i.category))].map(c => <button className="plain" key={c} onClick={() => document.getElementById(c)?.scrollIntoView({ behavior:'smooth' })}>{c}</button>)}</div>
      {picks.map(([title, list]) => <section key={title}><h2>{title}</h2><div className="grid">{list.map(card)}</div></section>)}
      {[...new Set(menu.map(i => i.category))].map(c => <section id={c} key={c}><h2>{c}</h2><div className="grid">{menu.filter(i => i.category === c).map(card)}</div></section>)}
      {!d.menu.length && <p>ร้านยังไม่ได้เพิ่มเมนู</p>}</>}
    {tab === 'cart' && <><h2>ตะกร้า</h2>{!chosen.length && <p>ยังไม่ได้เลือกอาหาร</p>}{chosen.map(line)}
      {chosen.length > 0 && <button className="wide" disabled={busy} onClick={send}>{busy ? 'กำลังส่ง…' : `ยืนยันสั่ง ฿${sum}`}</button>}</>}
    {tab === 'status' && <><h2>รายการที่สั่ง</h2>{!d.orders.length && <p>ยังไม่มีรายการ</p>}
      {d.orders.map(o => <div className="item" key={o.id}><b>{label[o.status]}</b><br/>{o.items.map(i => `${i.name} × ${i.qty}`).join(', ')}</div>)}</>}
    {tab === 'pay' && <><h2>ยอดค้างชำระ ฿{due}</h2>
      {due > 0 ? <><p>{d.request === 'told' ? 'แจ้งโอนแล้ว รอพนักงานตรวจสอบ' : d.request === 'cash' ? 'เรียกพนักงานแล้ว กรุณารอสักครู่' : 'ยังไม่ได้ชำระ'}</p>
        <div className="row"><button onClick={() => call({ p_pay:'online' })}>จ่ายออนไลน์</button><button className="plain" onClick={() => call({ p_pay:'cash' })}>เรียกคนเก็บเงิน</button></div>
        {(d.request === 'online' || d.request === 'told') && (d.pay_qr ? <><img className="preview" src={d.pay_qr} alt="QR พร้อมเพย์"/><p>สแกนแล้วโอน ฿{due}</p>
          {d.request === 'told' ? <p>ส่งสลิปแล้ว ✓</p> : <><label className="pick">📎 แนบรูปสลิปการโอน<input type="file" accept="image/*" onChange={async e => { const file = e.target.files[0]; e.target.value = ''; if (file) try { setSlip(await shrink(file, 1000)); setError(''); } catch { setError('เปิดรูปนี้ไม่ได้'); } }}/></label>
            {slip && <img className="preview qr" src={slip} alt="สลิปที่แนบ"/>}
            <button className="wide" disabled={!slip || busy} onClick={sendSlip}>{busy ? 'กำลังส่ง…' : 'ส่งสลิปและแจ้งว่าโอนแล้ว'}</button></>}</> : <p>ร้านยังไม่ได้ใส่ QR พร้อมเพย์ กรุณาเรียกคนเก็บเงิน</p>)}</> : <p>ไม่มียอดค้างชำระ</p>}</>}
    <nav className="row">{[['menu','เมนู'],['cart',`ตะกร้า (${chosen.reduce((n, i) => n + cart[i.id], 0)})`],['status','กำลังทำ'],['pay','จ่ายเงิน']].map(([k,l]) =>
      <button key={k} className={tab === k ? '' : 'plain'} onClick={() => setTab(k)}>{l}</button>)}</nav>
  </main>;
}
