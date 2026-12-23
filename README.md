# คิวรับของ 
## ติดตั้ง
1. สร้าง Supabase project แล้วรันไฟล์ใน `supabase/migrations/` ตามลำดับ 001 ถึง 004 ใน SQL Editor
2. `cp .env.example .env.local` แล้วใส่ Project URL และ anon key (ห้ามใช้ service_role)
3. `npm install && npm run dev` แล้วเปิด http://localhost:3000

## Deploy
push ขึ้น GitHub จากนั้น Import ใน Vercel ใส่ตัวแปรสองตัวจาก `.env.example` แล้วกด Deploy
ตั้ง Site URL ใน Supabase Authentication ให้ตรงกับโดเมน Vercel
กล้องสแกนใช้ได้เฉพาะ HTTPS หรือ localhost

## ทดลองใช้ (ใช้สองบัญชี)
ผู้ขาย: เปิดร้าน เพิ่มสินค้า เปิดช่วงเวลา (ต้องล่วงหน้าเกิน 30 นาที)
ผู้ซื้อ: สั่งซื้อ แล้วกด "แสดง QR"
ผู้ขาย: เริ่มเตรียม, พร้อมรับ, รับเงินแล้ว, สแกน QR, ยืนยันการส่งมอบ

## ทดสอบฐานข้อมูล
`bash tests/run.sh` กับ PostgreSQL 16 ในเครื่อง (ครอบคลุม migration 001 ถึง 004)

## ยังไม่มี
รูปภาพในแชทและรีวิว, สถานะออนไลน์, ค้นหาข้อความ, หน้า Admin, สถิติร้าน, อัปโหลดรูป, วันหยุดและเวลาเปิดปิดร้าน,
คิวต่อชั่วโมง, แก้ไขหรือลบสินค้าและช่วงเวลา, ชำระเงินออนไลน์
