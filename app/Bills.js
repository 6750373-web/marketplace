import { useEffect, useState, useCallback, useRef } from 'react';
import { db, q, time } from '../lib/supabase';
const errors = { amount_changed:'ยอดเปลี่ยน กรุณาตรวจสอบใหม่', already_closed:'รอบนี้ปิดไปแล้ว', reason_required:'ต้องระบุเหตุผล', wrong_password:'รหัสผู้จัดการไม่ถูกต้อง' };
const state = v => v.pay_request === 'told' ? 'ลูกค้าแจ้งโอนแล้ว รอตรวจสอบ' : v.pay_request === 'cash' ? 'เรียกเก็บเงิน' : v.pay_request === 'online' ? 'กำลังจ่ายออนไลน์' : 'ค้างชำระ';
export default function Bills({ token, show, onOpen, setMsg }) {
  const [d, setD] = useState({ open:[], history:[] }), seen = useRef(null), [slips, setSlips] = useState({});
  async function viewSlips(id) {
    if (slips[id]) return setSlips(({ [id]: _, ...rest }) => rest);
    try { const list = await q(db.rpc('r_slip_list', { p_token: token, p_visit: id })); if (!list.length) return setMsg('รอบนี้ไม่มีสลิป'); setSlips(x => ({ ...x, [id]: list })); }
    catch (e) { setMsg('ดูสลิปไม่สำเร็จ: ' + e.message); }
  }
  const slipView = id => <><button className="plain" onClick={() => viewSlips(id)}>{slips[id] ? 'ซ่อนสลิป' : 'ดูสลิป'}</button>
    {slips[id]?.map(x => <figure key={x.id}><img className="preview qr" src={x.image} alt="สลิป"/><figcaption>ส่ง {time(x.created)} น. ยอดตอนส่ง ฿{x.amount}</figcaption></figure>)}</>;
  const act = useCallback(async (extra = {}) => {
    try {
      const x = await q(db.rpc('r_bill', { p_token: token, ...extra }));
      const now = Object.fromEntries(x.open.map(v => [v.id, v]));
      if (seen.current) { const news = x.open.flatMap(v => { const old = seen.current[v.id] || { orders:0 };
        return [v.orders > old.orders && `โต๊ะ ${v.table_no}: ออเดอร์ใหม่`, v.pay_request !== old.pay_request && v.pay_request && `โต๊ะ ${v.table_no}: ${state(v)}`,
          v.all_served && !old.all_served && `โต๊ะ ${v.table_no}: เสิร์ฟครบ ค้างชำระ ฿${v.due}`].filter(Boolean); });
        if (news.length) { setMsg('🔔 ' + news.join(' · ')); navigator.vibrate?.(200); } }
      seen.current = now; setD(x); onOpen(x.open.map(v => v.id)); return true;
    } catch (e) { setMsg(errors[e.message] || 'ไม่สำเร็จ: ' + e.message); return false; }
  }, [token]);
  useEffect(() => { act(); const t = setInterval(act, 5000); return () => clearInterval(t); }, [act]);
  if (!show) return null;
  const close = (v, extra) => act({ p_visit: v.id, p_amount: v.due, ...extra });
  async function force(v) {
    const p_reason = prompt(`โต๊ะ ${v.table_no} ยังค้าง ฿${v.due}\nเหตุผลที่ปิดโดยไม่รับเงิน`); if (!p_reason) return;
    const p_pass = prompt('รหัสผู้จัดการ'); if (p_pass) close(v, { p_action:'force', p_reason, p_pass });
  }
  const due = d.open.filter(v => v.due > 0);
  return <><h2>ยอดค้างชำระ ({due.length} โต๊ะ)</h2>
    {due.map(v => <div className="row item" key={v.id}><span><b>โต๊ะ {v.table_no} · ฿{v.due}</b><br/><small>{state(v)}</small></span>
      <button onClick={() => confirm(`ตรวจสอบแล้วว่าได้รับเงิน ฿${v.due} จากโต๊ะ ${v.table_no}?`) && close(v, { p_action:'paid' })}>ได้รับเงินแล้ว</button>
      <button className="plain" onClick={() => force(v)}>ปิดโดยค้างชำระ</button>{slipView(v.id)}</div>)}
    {d.open.filter(v => !v.due && v.pay_request === 'cash').map(v => <p key={v.id}>โต๊ะ {v.table_no} เรียกพนักงาน</p>)}
    <details><summary>ประวัติ 30 รอบล่าสุด</summary>{d.history.map(h => <div className="item" key={h.id}>
      <b>โต๊ะ {h.table_no} · ฿{h.amount} · {h.result === 'paid' ? `PAID (${h.method})` : 'ค้างชำระ (อนุมัติปิด)'}</b><br/>
      <small>{new Date(h.closed).toLocaleDateString('th-TH')} {time(h.closed)}{h.reason && ` · ${h.reason}`}</small>
      {slipView(h.id)}
      {h.orders?.map(o => <div key={o.id}>{o.items.map(i => `${i.name} × ${i.qty}`).join(', ')}{o.status === 'cancelled' && ' (ยกเลิก)'}</div>)}</div>)}</details></>;
}
