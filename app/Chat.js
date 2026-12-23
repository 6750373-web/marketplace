import { useEffect, useState } from 'react';
import { db, q, time } from '../lib/supabase';
export default function Chat({ user, run }) {
  const [chats, setChats] = useState(null), [id, setId] = useState(''), [list, setList] = useState([]), [body, setBody] = useState('');
  useEffect(() => { run(async () => setChats(await q(db.from('conversations').select('*, stores(name)')))); }, [run]);
  useEffect(() => {
    setList([]); if (!id) return;
    const load = () => run(async () => { await q(db.rpc('mark_read', { p_conversation: id })); setList(await q(db.from('messages').select().eq('conversation_id', id).order('created_at', { ascending:false }).limit(100))); });
    const channel = db.channel('chat-' + id).on('postgres_changes', { event:'*', schema:'public', table:'messages', filter:`conversation_id=eq.${id}` }, load)
      .subscribe(status => { if (status === 'SUBSCRIBED') load(); });
    load();
    return () => { db.removeChannel(channel); };
  }, [id, run]);
  async function send() {
    if (await run(() => q(db.from('messages').insert({ conversation_id: id, body: body.trim() })))) setBody('');
  }
  if (!chats) return <p>กำลังโหลดแชท…</p>;
  if (!chats.length) return <p>ยังไม่มีแชท เลือกร้านแล้วกด “แชทกับร้าน”</p>;
  return <>
    <h2>แชท</h2>
    <select value={id} onChange={e => setId(e.target.value)}><option value="">เลือกการสนทนา</option>
      {chats.map(c => <option key={c.id} value={c.id}>{c.stores.name}{c.buyer_id === user.id ? '' : `, ลูกค้า ${c.buyer_id.slice(0, 4)}`}</option>)}</select>
    {id && <>
      {[...list].reverse().map(m => <div className="item" key={m.id}><b>{m.sender_id === user.id ? 'คุณ' : 'อีกฝ่าย'}</b> {time(m.created_at)} {m.sender_id === user.id && (m.read_at ? 'อ่านแล้ว' : 'ยังไม่อ่าน')}<br/>{m.body}</div>)}
      <div className="row"><input placeholder="พิมพ์ข้อความ" value={body} onChange={e => setBody(e.target.value)}/><button disabled={!body.trim()} onClick={send}>ส่ง</button></div>
    </>}
  </>;
}
