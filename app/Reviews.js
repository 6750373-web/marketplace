import { useEffect, useState, useCallback } from 'react';
import { db, q } from '../lib/supabase';
export function ReviewForm({ order, run }) {
  const [rating, setRating] = useState(5), [comment, setComment] = useState(''), [done, setDone] = useState(null), [sub, setSub] = useState({ quality:5, service:5, speed:5 });
  useEffect(() => { run(async () => setDone((await q(db.from('store_reviews').select('id').eq('order_id', order.id))).length > 0)); }, [order.id, run]);
  if (done === null) return null;
  if (done) return <p>รีวิวแล้ว</p>;
  return <div className="row">
    <select aria-label="คะแนน" value={rating} onChange={e => setRating(+e.target.value)}>{[5,4,3,2,1].map(n => <option key={n} value={n}>{n} ดาว</option>)}</select>
    {[['quality','สินค้า'],['service','บริการ'],['speed','ความเร็ว']].map(([k, l]) => <label key={k}>{l} <select value={sub[k]} onChange={e => setSub({ ...sub, [k]: +e.target.value })}>{[5,4,3,2,1].map(n => <option key={n}>{n}</option>)}</select></label>)}
    <input placeholder="ความคิดเห็น" value={comment} onChange={e => setComment(e.target.value)}/>
    <button onClick={async () => { if (await run(() => q(db.from('store_reviews').insert({ order_id: order.id, store_id: order.store_id, rating, comment, ...sub })), 'ส่งรีวิวแล้ว')) setDone(true); }}>ส่งรีวิว</button>
  </div>;
}
export function Reviews({ store, run, owner }) {
  const [list, setList] = useState([]), [reply, setReply] = useState({});
  const load = useCallback(() => run(async () => setList(await q(db.from('store_reviews').select('*, review_replies(body)').eq('store_id', store).order('created_at', { ascending:false })))), [store, run]);
  useEffect(() => { load(); }, [load]);
  return <><h2>รีวิว ({list.length})</h2>
    {!list.length && <p>ยังไม่มีรีวิว</p>}
    {list.slice(0, 10).map(r => <div className="item" key={r.id}>{r.rating} ดาว: {r.comment}
      {r.quality && <small> (สินค้า {r.quality}, บริการ {r.service}, ความเร็ว {r.speed})</small>}
      {owner && <button className="plain" onClick={() => { const reason = reply['x' + r.id] || 'ไม่เหมาะสม'; run(() => q(db.from('review_reports').insert({ review_id: r.id, reason })), 'รายงานแล้ว'); }}>รายงาน</button>}
      {r.review_replies ? <p>ร้านตอบ: {r.review_replies.body}</p> : owner && <div className="row">
        <input placeholder="ตอบกลับ" value={reply[r.id] || ''} onChange={e => setReply({ ...reply, [r.id]: e.target.value })}/>
        <button disabled={!reply[r.id]} onClick={async () => { await run(() => q(db.from('review_replies').insert({ review_id: r.id, body: reply[r.id] })), 'ตอบรีวิวแล้ว'); load(); }}>ส่งคำตอบ</button></div>}
    </div>)}</>;
}
