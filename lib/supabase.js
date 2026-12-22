import { createClient } from '@supabase/supabase-js';
export const db = createClient(
  process.env.NEXT_PUBLIC_SUPABASE_URL || 'http://localhost:54321',
  process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY || 'missing-key');
const th = {
  slot_full:'ช่วงเวลานี้เต็มแล้ว เลือกเวลาอื่น', slot_unavailable:'ช่วงเวลานี้จองไม่ได้', product_unavailable:'สินค้าไม่พอ ลดจำนวนแล้วลองใหม่',
  empty_order:'เลือกสินค้าอย่างน้อย 1 ชิ้น', cannot_cancel:'เลยเงื่อนไขการยกเลิกของร้านแล้ว', invalid_token:'QR นี้ใช้กับร้านคุณไม่ได้',
  already_used:'QR นี้ใช้ไปแล้ว', token_expired:'QR หมดอายุหรือถูกยกเลิก', not_ready:'ออเดอร์ยังไม่พร้อมรับ', not_paid:'ยังไม่ได้บันทึกการชำระเงิน',
  review_requires_completed_order:'รีวิวได้หลังจากรับสินค้าเรียบร้อยแล้วเท่านั้น', review_order_unique:'ออเดอร์นี้มีรีวิวแล้ว', cannot_reschedule:'ไม่สามารถเปลี่ยนเวลารับของออเดอร์นี้ได้',
  store_unavailable:'ร้านค้านี้ยังไม่เปิดรับแชทหรือออเดอร์', conversation_not_found:'ไม่พบบทสนทนาหรือคุณไม่มีสิทธิ์เข้าถึง', empty_message:'กรุณาพิมพ์ข้อความหรือแนบรูปภาพ', not_allowed:'คุณไม่มีสิทธิ์ดำเนินการนี้' };
export const message = e => th[e.message] || e.message;
export const time = t => new Date(t).toLocaleTimeString('th-TH',{timeZone:'Asia/Bangkok',hour:'2-digit',minute:'2-digit'});
export const today = () => new Date().toLocaleDateString('en-CA',{timeZone:'Asia/Bangkok'});
export const statusText = { pending:'รอร้านรับ', preparing:'กำลังเตรียม', ready:'พร้อมรับ', completed:'รับแล้ว', cancelled:'ยกเลิกแล้ว' };
// throws on Supabase errors so every caller reports them the same way
export async function q(promise) { const { data, error } = await promise; if (error) throw error; return data; }
