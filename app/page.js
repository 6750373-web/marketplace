'use client';
import { useEffect, useState } from 'react';
import Customer from './Customer'; import Admin from './Admin';
export default function Page() {
  const [table, setTable] = useState(undefined);
  useEffect(() => setTable(new URLSearchParams(location.search).get('t')), []);
  if (table === undefined) return <main>กำลังโหลด…</main>;
  return table ? <Customer table={table}/> : <Admin/>;
}
