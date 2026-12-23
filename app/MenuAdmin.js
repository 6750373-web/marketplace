import { useEffect, useState } from 'react';
import { db, q } from '../lib/supabase';
const empty = { name:'', price:'', image:'' };
export default function MenuAdmin({ token, menu, act, pick, setMsg }) {
  const [cats, setCats] = useState([]), [cat, setCat] = useState(''), [newCat, setNewCat] = useState(''), [f, setF] = useState(empty), [ids, setIds] = useState([]), [busy, setBusy] = useState(false);
  async function categories(extra = {}) {
    try { const list = await q(db.rpc('r_categories', { p_token: token, ...extra })); setCats(list); setCat(c => extra.p_add?.trim() || (list.includes(c) ? c : list[0])); }
    catch (e) { setMsg(e.message === 'category_in_use' ? 'ลบไม่ได้ ยังมีเมนูในหมวดนี้' : 'ไม่สำเร็จ: ' + e.message); }
  }
  useEffect(() => { categories(); }, []);
  async function add() {
    if (!f.name.trim() || f.price === '' || +f.price < 0 || !cat) return setMsg('ใส่ชื่อ ราคา และเลือกหมวดก่อน');
    setBusy(true);
    const data = await act('add', { items: [{ name: f.name.trim(), price: +f.price, category: cat }] });
    if (data && f.image) await act('edit', { ids: [Math.max(...data.menu.map(i => i.id))], image: f.image });
    if (data) setF(empty);
    setBusy(false);
  }
  const many = (action, extra = {}) => { act(action, { ids, ...extra }); setIds([]); };
  async function tag(extra) {
    try { await q(db.rpc('r_tag', { p_token: token, p_ids: ids, ...extra })); await act(); setIds([]); setMsg('บันทึกแล้ว'); }
    catch (e) { setMsg(e.message === 'promo_too_high' ? 'ราคาโปรต้องต่ำกว่าราคาปกติ' : 'ไม่สำเร็จ: ' + e.message); }
  }
  const toggle = id => setIds(ids.includes(id) ? ids.filter(x => x !== id) : [...ids, id]);
  const all = [...new Set([...cats, ...menu.map(i => i.category)])];
  return <>
    <h2>1. เลือกหมวด</h2>
    <div className="chips">{all.map(c => <button key={c} className={c === cat ? '' : 'plain'} onClick={() => setCat(c)}>{c}</button>)}</div>
    <div className="row"><input placeholder="ชื่อหมวดใหม่" value={newCat} onChange={e => setNewCat(e.target.value)}/>
      <button className="plain" disabled={!newCat.trim()} onClick={() => { categories({ p_add: newCat }); setNewCat(''); }}>+ สร้างหมวด</button>
      {cat && !menu.some(i => i.category === cat) && <button className="plain" onClick={() => categories({ p_remove: cat })}>ลบหมวด “{cat}”</button>}</div>
    <h2>2. เพิ่มเมนูใน “{cat}”</h2>
    <div className="card">{f.image && <img className="preview" src={f.image} alt=""/>}{pick('ใส่รูปอาหาร', 500, image => setF(x => ({ ...x, image })))}
      <input placeholder="ชื่ออาหาร" value={f.name} onChange={e => setF({ ...f, name: e.target.value })}/>
      <input type="number" min="0" placeholder="ราคา (บาท)" value={f.price} onChange={e => setF({ ...f, price: e.target.value })}/>
      <button className="wide" disabled={busy} onClick={add}>{busy ? 'กำลังเพิ่ม…' : '+ เพิ่มเมนู'}</button></div>
    <h2>เมนูทั้งหมด</h2><small>ติ๊กเลือกเพื่อแก้หลายรายการพร้อมกัน</small>
    {ids.length > 0 && <div className="row bar"><b>เลือก {ids.length}</b>
      <button onClick={() => { const p = prompt('ราคาใหม่ (บาท)'); if (p && +p >= 0) many('edit', { price: +p }); }}>เปลี่ยนราคา</button>
      <button onClick={() => tag({ p_recommended: true })}>ติดแนะนำ</button>
      <button className="plain" onClick={() => tag({ p_recommended: false })}>เอาแนะนำออก</button>
      <button onClick={() => { const p = prompt('ราคาโปร (บาท)'); if (p && +p > 0) tag({ p_promo: +p }); }}>ตั้งราคาโปร</button>
      <button className="plain" onClick={() => tag({ p_promo: 0 })}>ยกเลิกโปร</button>
      <button className="plain" onClick={() => many('edit', { category: cat })}>ย้ายไป “{cat}”</button>
      <button className="plain" onClick={() => many('edit', { active: false })}>ปิดขาย</button>
      <button className="plain" onClick={() => many('edit', { active: true })}>เปิดขาย</button>
      <button className="plain" onClick={() => confirm('ลบเมนูที่เลือก?') && many('delete')}>ลบ</button></div>}
    {all.filter(c => menu.some(i => i.category === c)).map(c => <section key={c}><h2>{c}</h2><div className="grid">
      {menu.filter(i => i.category === c).map(i => <div className={`food ${ids.includes(i.id) ? 'on' : ''}`} key={i.id}>
        {i.image ? <img src={i.image} alt={i.name}/> : <div className="noimg">ไม่มีรูป</div>}
        <div><label><input type="checkbox" checked={ids.includes(i.id)} onChange={() => toggle(i.id)}/> {i.name}</label><strong>฿{i.price}</strong>{i.recommended && <span className="tag">แนะนำ</span>}{i.promo_price && i.promo_price < i.price && <span className="tag">โปร ฿{i.promo_price}</span>}{!i.active && <small>ปิดขาย</small>}
          {pick('เปลี่ยนรูป', 500, image => act('edit', { ids: [i.id], image }))}</div></div>)}
    </div></section>)}
  </>;
}
