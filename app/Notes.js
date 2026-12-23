import { useEffect, useState, useCallback } from 'react';
import { db, q, time } from '../lib/supabase';
export default function Notes({ run }) {
  const [list, setList] = useState([]);
  const load = useCallback(() => run(async () => setList(await q(db.from('notifications').select().is('read_at', null).order('created_at', { ascending:false }).limit(20)))), [run]);
  useEffect(() => {
    load();
    const ch = db.channel('notes').on('postgres_changes', { event:'INSERT', schema:'public', table:'notifications' }, load).subscribe();
    return () => { db.removeChannel(ch); };
  }, [load]);
  if (!list.length) return null;
  return <details><summary>แจ้งเตือนใหม่ {list.length} รายการ</summary>
    {list.map(n => <div className="item" key={n.id}>{n.body} <small>{time(n.created_at)}</small></div>)}
    <button className="plain" onClick={async () => { await run(() => q(db.from('notifications').update({ read_at: new Date().toISOString() }).in('id', list.map(n => n.id)))); load(); }}>อ่านแล้วทั้งหมด</button>
  </details>;
}
