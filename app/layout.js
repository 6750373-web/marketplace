import './globals.css';
export const metadata = { title: 'คิวรับของ' };
export default function Layout({ children }) {
  return <html lang="th"><head><link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans+Thai:wght@400;600;700&display=swap"/></head><body>{children}</body></html>;
}
