import { useState } from 'react';
import { db, q } from '../lib/supabase';
export default function Auth({ run }) {
  const [f, setF] = useState({ email:'', password:'', name:'' });
  const field = (k, label, type='text') => <input type={type} placeholder={label} aria-label={label} value={f[k]} onChange={e => setF({...f,[k]:e.target.value})}/>;
  return <div className="row">
    {field('email','อีเมล','email')}{field('password','รหัสผ่าน','password')}{field('name','ชื่อ (เมื่อสมัครใหม่)')}
    <button onClick={() => run(() => q(db.auth.signInWithPassword({email:f.email,password:f.password})))}>เข้าสู่ระบบ</button>
    <button className="plain" onClick={() => run(() => q(db.auth.signUp({email:f.email,password:f.password,options:{data:{display_name:f.name}}})), 'สมัครแล้ว ถ้าระบบส่งอีเมลยืนยัน ให้กดลิงก์ก่อนเข้าสู่ระบบ')}>สมัครสมาชิก</button>
  </div>;
}
