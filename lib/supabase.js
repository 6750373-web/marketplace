import { createClient } from '@supabase/supabase-js';
export const db = createClient(
  'https://jgdyrjqochgtmyfxnqrq.supabase.co',
  'sb_publishable_9YFoUvZ8F8f-yvFrpC2FUA_LLqgUCmS');
const th = {
  slot_full:'ช่วงเวลานี้เต็มแล้ว เลือกเวลาอื่น', slot_unavailable:'ช่วงเวลานี้จองไม่ได้', product_unavailable:'สินค้าไม่พอ ลดจำนวนแล้วลองใหม่',
  empty_order:'เลือกสินค้าอย่างน้อย 1 ชิ้น', cannot_cancel:'เลยเงื่อนไขการยกเลิกของร้านแล้ว', invalid_token:'QR นี้ใช้กับร้านคุณไม่ได้',
  already_used:'QR นี้ใช้ไปแล้ว', token_expired:'QR หมดอายุหรือถูกยกเลิก', not_ready:'ออเดอร์ยังไม่พร้อมรับ', not_paid:'ยังไม่ได้บันทึกการชำระเงิน' };
export const message = e => th[e.message] || e.message;
export const time = t => new Date(t).toLocaleTimeString('th-TH',{timeZone:'Asia/Bangkok',hour:'2-digit',minute:'2-digit'});
export const today = () => new Date().toLocaleDateString('en-CA',{timeZone:'Asia/Bangkok'});
export const statusText = { pending:'รอร้านรับ', preparing:'กำลังเตรียม', ready:'พร้อมรับ', completed:'รับแล้ว', cancelled:'ยกเลิกแล้ว' };
// throws on Supabase errors so every caller reports them the same way
export async function q(promise) { const { data, error } = await promise; if (error) throw error; return data; }
export async function upload(userId, file) {
  if (!['image/jpeg','image/png','image/webp'].includes(file.type) || file.size > 2097152) throw new Error('ใช้รูป JPG, PNG หรือ WebP ขนาดไม่เกิน 2 MB');
  const path = `${userId}/${crypto.randomUUID()}.${file.type.split('/')[1]}`;
  await q(db.storage.from('images').upload(path, file));
  return db.storage.from('images').getPublicUrl(path).data.publicUrl;
}
