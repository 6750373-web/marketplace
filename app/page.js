'use client';
import { useCallback, useEffect, useState } from 'react';
import { db, message } from '../lib/supabase';
import Auth from './Auth';
import { Marketplace } from './Marketplace';

const nav=[['home','หน้าหลัก','⌂'],['shop','ร้านค้า','▦'],['orders','คำสั่งซื้อ','▤'],['favorites','รายการโปรด','♡'],['chat','แชท','✉'],['seller','จัดการร้าน','▣']];
export default function Page(){
 const [user,setUser]=useState(undefined),[tab,setTab]=useState('home'),[notice,setNotice]=useState(''),[initialStore,setInitialStore]=useState(''),[unread,setUnread]=useState(0),[profile,setProfile]=useState(null),[isAdmin,setIsAdmin]=useState(false);
 useEffect(()=>{db.auth.getSession().then(({data})=>setUser(data.session?.user??null));const {data}=db.auth.onAuthStateChange((_,s)=>setUser(s?.user??null));return()=>data.subscription.unsubscribe()},[]);
 const run=useCallback(async(fn,ok)=>{try{await fn();setNotice(ok||'');return true}catch(e){setNotice(message(e));return false}},[]);
 useEffect(()=>{if(!user)return;db.from('profiles').select('*').eq('id',user.id).maybeSingle().then(({data})=>setProfile(data));db.rpc('is_marketplace_admin').then(({data})=>setIsAdmin(!!data));const load=()=>db.from('notifications').select('id',{count:'exact',head:true}).eq('user_id',user.id).is('read_at',null).then(({count})=>setUnread(count||0));load();const c=db.channel(`nav-notifications-${user.id}`).on('postgres_changes',{event:'INSERT',schema:'public',table:'notifications',filter:`user_id=eq.${user.id}`},load).subscribe();return()=>db.removeChannel(c)},[user]);
 const go=(next,storeId)=>{if(storeId)setInitialStore(storeId);else if(next!=='shop')setInitialStore('');setTab(next);window.scrollTo({top:0,behavior:'smooth'})};
 if(user===undefined)return <main className="loading-screen"><div className="brand-mark">M</div><p>กำลังเปิด Marketplace…</p></main>;
 return <div className="app-shell">{notice&&<div className="toast" role="status" onClick={()=>setNotice('')}>{notice}<button aria-label="ปิด">×</button></div>}
 {!user?<div className="auth-page"><div className="auth-brand"><div className="brand-mark">M</div><span>MARKETPLACE</span><h1>ตลาดของคุณ<br/>เริ่มต้นได้ที่นี่</h1><p>ค้นหาร้านค้า สั่งซื้อล่วงหน้า และรับสินค้าตามเวลาที่สะดวก</p><div className="auth-illustration">🛍️</div></div><div className="auth-content"><Auth run={run}/></div></div>:<>
 <header className="topbar"><button className="brand" onClick={()=>go('home')}><span className="brand-mark">M</span><span>MARKET<span className="brand-accent">PLACE</span><small>LOCAL SHOPPING, MADE EASY</small></span></button><div className="top-actions"><button className="icon-btn notification-button" onClick={()=>go('notifications')}>♧{unread>0&&<i>{unread>9?'9+':unread}</i>}</button><span className="user-chip">{profile?.display_name||user.email?.split('@')[0]||'สมาชิก'}</span><button className="secondary-btn signout" onClick={()=>db.auth.signOut()}>ออกจากระบบ</button></div></header>
 <div className="app-layout"><aside className="sidebar"><small className="nav-caption">เมนูหลัก</small>{[...nav,...(isAdmin?[['admin','ดูแลระบบ','⚙']]:[])].map(([key,label,icon])=><button key={key} className={`nav-item ${tab===key?'active':''}`} onClick={()=>go(key)}><span>{icon}</span>{label}{key==='chat'&&unread>0&&<i>{unread}</i>}</button>)}<div className="sidebar-bottom"><div className="help-card"><b>ต้องการความช่วยเหลือ?</b><p>ติดต่อร้านค้าผ่านระบบแชทได้ทันที</p><button onClick={()=>go('chat')}>ไปที่แชท →</button></div><small>Marketplace · Thailand</small></div></aside>
 <main className="content"><Marketplace user={user} run={run} tab={tab} go={go} initialStore={initialStore} isAdmin={isAdmin}/></main></div>
 <nav className="mobile-nav">{nav.slice(0,5).map(([key,label,icon])=><button key={key} className={tab===key?'active':''} onClick={()=>go(key)}><span>{icon}</span><small>{label}</small></button>)}</nav>
 </> }</div>;
}
