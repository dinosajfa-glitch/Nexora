import './globals.css';
import type { Metadata } from 'next';
export const metadata: Metadata = { title: 'NEXORA — одна платформа. Больше возможностей.', description: 'Сообщество, AI и мини-игры NEXORA' };
export default function RootLayout({children}:{children:React.ReactNode}) { return <html lang="ru"><body>{children}</body></html>; }
