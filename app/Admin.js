import { useEffect, useState, useCallback } from 'react';
import QRCode from 'qrcode';
import { db, q, time } from '../lib/supabase';
const cats = ['ของกิน','ของทานเล่น','ของหวาน','เครื่องดื่ม'];
// shrink pictures in the browser so they can be stored with the data
async function shrink(file, max) {
  const img = await createImageBitmap(file), k = Math.min(1, max / Math.max(img.width, img.height));
  const c = Object.assign(document.createElement('canvas'), { width: img.width * k, height: img.height * k });
  const x = c.getContext('2d'); x.fillStyle = '#fff'; x.fillRect(0, 0, c.width, c.height); x.drawImage(img, 0, 0, c.width, c.height);
  return c.toDataURL('image/jpeg', 0.82);
}
export default function Admin() {
  const [token, setToken] = useState(''), [d, setD] = useState(null), [msg, setMsg] = useState(''), [tab, setTab] = useState('orders');
  const [f, setF] = useState({ user:'', pass:'', cat:cats[0], bulk:'' }), [ids, setIds] = useState([]), [qrs, setQrs] = useState([]);
  const set = (k, v) => setF(x => ({ ...x, [k]: v }));
  const act = useCallback(async (action = 'state', data = {}) => {
    try { setD(await q(db.rpc('r_admin', { p_token: token, p_action: action, d: data }))); if (action !== 'state') setMsg('บันทึกแล้ว'); }
    catch (e) { if (e.message === 'login_required') { setToken(''); setD(null); } setMsg('ไม่สำเร็จ: ' + e.message); }
  }, [token]);
  useEffect(() => { setToken(sessionStorage.getItem('admin') || ''); }, []);
  useEffect(() => { if (!token) return; act(); const t = setInterval(act, 5000); return () => clearInterval(t); }, [token, act]);
  useEffect(() => { if (d) Promise.all(d.tables.map(async t => ({ no: t.no, src: await QRCode.toDataURL(`${location.origin}${location.pathname}?t=${t.token}`, { width: 300 }) }))).then(setQrs); }, [d?.tables.map(t => t.token).join()]);
  async function login() {
    try { const t = await q(db.rpc('r_login', { p_user: f.user, p_pass: f.pass }));
      if (!t) return setMsg('รหัสผิด (ผิด 5 ครั้งจะล็อก 5 นาที)');
      sessionStorage.setItem('admin', t); setToken(t); setMsg(''); set('pass', ''); }
    catch (e) { setMsg(e.message); }
  }
  const input = (k, label, type = 'text') => <input type={type} placeholder={label} aria-label={label} value={f[k] || ''} onChange={e => set(k, e.target.value)}/>;
  const pick = (label, max, done) => <label className="pick">📷 {label}<input type="file" accept="image/*" onChange={async e => { const file = e.target.files[0]; e.target.value = ''; if (file) try { done(await shrink(file, max)); } catch { setMsg('เปิดรูปนี้ไม่ได้'); } }}/></label>;
  if (!token) return <main><h1>เข้าสู่ระบบร้าน</h1><p>ลูกค้า: กรุณาสแกน QR ที่โต๊ะ</p><div className="row">{input('user','ชื่อผู้ใช้')}{input('pass','รหัสผ่าน','password')}<button onClick={login}>เข้าสู่ระบบ</button></div><p>{msg}</p></main>;
  if (!d) return <main>กำลังโหลด…</main>;
  const bulkAdd = () => {
    const items = f.bulk.split('\n').filter(x => x.trim()).map(x => { const [name, price] = x.split(',').map(s => s.trim()); return { name, price: price ? +price : NaN, category: f.cat.trim() }; });
    if (!items.length || !f.cat.trim() || items.some(i => !i.name || !(i.price >= 0))) return setMsg('ใส่บรรทัดละ 1 เมนู เช่น ข้าวผัด, 50');
    act('add', { items }); set('bulk', '');
  };
  const many = (action, data = {}) => { if (!ids.length) return setMsg('ติ๊กเลือกเมนูก่อน'); act(action, { ids, ...data }); setIds([]); };
  return <main>
    <h1>{d.name} · จัดการร้าน</h1>
    {msg && <div className="note" onClick={() => setMsg('')}>{msg}</div>}
    {tab === 'orders' && <><h2>คิวออเดอร์ (มาก่อนอยู่บน)</h2>{!d.orders.length && <p>ยังไม่มีออเดอร์</p>}
      {d.orders.map((o, n) => <article className="ticket" key={o.id}><b>{o.table_no}</b><div>
        <strong>คิว {n + 1} · โต๊ะ {o.table_no} · {o.items.reduce((s, i) => s + i.qty, 0)} จาน</strong><br/><small>{time(o.created)} น. · ฿{o.total} {o.pay_told && '· ลูกค้าแจ้งจ่ายแล้ว'}</small>
        {o.items.map((i, k) => <div key={k}>{i.name} × {i.qty}</div>)}
        <div className="row">{o.status === 'waiting' && <button onClick={() => act('status', { id: o.id, status: 'cooking' })}>เริ่มทำ</button>}
          {o.status === 'cooking' && <button onClick={() => act('status', { id: o.id, status: 'served' })}>เสิร์ฟแล้ว</button>}
          {o.status === 'served' && <span>เสิร์ฟแล้ว</span>}
          {o.status === 'waiting' && <button className="plain" onClick={() => act('status', { id: o.id, status: 'cancelled' })}>ยกเลิก</button>}</div></div></article>)}
      <h2>เก็บเงิน</h2>{[...new Set(d.orders.map(o => o.table_no))].map(t => { const sum = d.orders.filter(o => o.table_no === t).reduce((s, o) => s + o.total, 0);
        return <div className="row item" key={t}><span>โต๊ะ {t} · ฿{sum}</span><button onClick={() => confirm(`รับเงินโต๊ะ ${t} ฿${sum} แล้ว?`) && act('paid', { table: t })}>รับเงินแล้ว</button></div>; })}</>}
    {tab === 'menu' && <><h2>เพิ่มหลายเมนู</h2>
      <input list="cats" aria-label="หมวดหมู่" value={f.cat} onChange={e => set('cat', e.target.value)}/><datalist id="cats">{[...new Set([...cats, ...d.menu.map(i => i.category)])].map(c => <option key={c} value={c}/>)}</datalist>
      <textarea rows="4" placeholder={'ชื่อเมนู, ราคา (บรรทัดละ 1 เมนู)\nข้าวผัด, 50\nเฟรนช์ฟรายส์, 39'} value={f.bulk} onChange={e => set('bulk', e.target.value)}/>
      <button onClick={bulkAdd}>เพิ่มเมนู</button>
      <h2>จัดการเมนูที่เลือก ({ids.length})</h2><div className="row">{input('price','ราคาใหม่','number')}
        <button onClick={() => f.price && many('edit', { price: +f.price })}>เปลี่ยนราคา</button>
        <button className="plain" onClick={() => many('edit', { category: f.cat.trim() })}>ย้ายไปหมวด “{f.cat}”</button>
        <button className="plain" onClick={() => many('edit', { active: false })}>ปิดขาย</button><button className="plain" onClick={() => many('edit', { active: true })}>เปิดขาย</button>
        <button className="plain" onClick={() => confirm('ลบเมนูที่เลือก?') && many('delete')}>ลบ</button></div>
      {d.menu.map(i => <div className="row item" key={i.id}><label><input type="checkbox" checked={ids.includes(i.id)} onChange={() => setIds(ids.includes(i.id) ? ids.filter(x => x !== i.id) : [...ids, i.id])}/> {i.name} · ฿{i.price} <small>{i.category}{!i.active && ' · ปิดขาย'}</small></label>
        {i.image && <img className="thumb" src={i.image} alt=""/>}{pick('รูป', 500, image => act('edit', { ids:[i.id], image }))}</div>)}</>}
    {tab === 'shop' && <><h2>หน้าร้าน</h2><div className="row">{input('name', d.name)}<button onClick={() => f.name?.trim() && act('shop', { name: f.name.trim() })}>เปลี่ยนชื่อร้าน</button></div>
      {d.banner && <img className="preview" src={d.banner} alt="banner"/>}<div className="row">{pick('เปลี่ยน banner', 1200, banner => act('shop', { banner }))}{pick('QR พร้อมเพย์', 700, pay_qr => act('shop', { pay_qr }))}</div>
      {d.pay_qr && <img className="preview qr" src={d.pay_qr} alt="QR พร้อมเพย์"/>}
      <h2>เปลี่ยนรหัสผ่าน</h2><div className="row">{input('newpass','รหัสใหม่ 6 ตัวขึ้นไป','password')}<button onClick={() => { act('password', { pass: f.newpass || '' }); set('newpass', ''); }}>เปลี่ยนรหัส</button></div></>}
    {tab === 'tables' && <><h2>โต๊ะและ QR ({d.tables.length} โต๊ะ)</h2><div className="row">{input('n','จำนวนโต๊ะ','number')}<button onClick={() => act('tables', { n: Math.floor(+f.n) })}>สร้าง QR</button><button className="plain" onClick={() => print()}>พิมพ์</button></div>
      <div className="grid qrs">{qrs.map(t => <figure key={t.no}><img src={t.src} alt={`QR โต๊ะ ${t.no}`}/><figcaption>โต๊ะ {t.no}</figcaption></figure>)}</div></>}
    <nav className="row">{[['orders','ออเดอร์'],['menu','เมนู'],['shop','หน้าร้าน'],['tables','โต๊ะ/QR']].map(([k,l]) => <button key={k} className={tab === k ? '' : 'plain'} onClick={() => setTab(k)}>{l}</button>)}
      <button className="plain" onClick={() => { sessionStorage.removeItem('admin'); setToken(''); setD(null); }}>ออก</button></nav>
  </main>;
}
