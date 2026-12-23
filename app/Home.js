import { useEffect, useState } from 'react';
import { db, q } from '../lib/supabase';
export default function Home({ run, go }) {
  const [d, setD] = useState(null), [find, setFind] = useState('');
  useEffect(() => { run(async () => setD({
    rec: await q(db.rpc('recommend')),
    fresh: await q(db.from('stores').select().order('created_at', { ascending:false }).limit(5)),
    stores: await q(db.from('favorite_stores').select('stores(id, name, is_open)')),
    products: await q(db.from('favorite_products').select('products(id, name, price, store_id)')) })); }, [run]);
  if (!d) return <p>กำลังโหลด…</p>;
  const row = (key, store, text) => <div className="row item" key={key}><span>{text}</span><button className="plain" onClick={() => go('shop', store)}>ดูร้าน</button></div>;
  return <>
    <h2>แนะนำสำหรับคุณ</h2>{!d.rec.length && <p>ยังไม่มีสินค้า</p>}
    {d.rec.map(p => row(p.id, p.store_id, `${p.name}, ${p.price} บาท จาก ${p.store_name} (ขายแล้ว ${p.sold})`))}
    <h2>ร้านใหม่</h2>{d.fresh.map(s => row(s.id, s.id, s.name))}
    <h2>ร้านโปรด</h2><input placeholder="ค้นหาร้านโปรด" value={find} onChange={e => setFind(e.target.value)}/>
    {!d.stores.length && <p>กดหัวใจที่หน้าร้านเพื่อบันทึก</p>}
    {d.stores.map(x => x.stores).filter(s => s.name.includes(find)).map(s => row(s.id, s.id, `${s.name}, ${s.is_open ? 'เปิด' : 'ปิด'}`))}
    <h2>สินค้าที่บันทึกไว้</h2>{!d.products.length && <p>ยังไม่มีสินค้าที่บันทึก</p>}
    {d.products.map(x => x.products).filter(Boolean).map(p => row(p.id, p.store_id, `${p.name}, ${p.price} บาท`))}
  </>;
}
