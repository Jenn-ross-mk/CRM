import type { Metadata } from 'next';
import { Roboto } from 'next/font/google';
import './globals.css';

// Una sola tipografía en todo el CRM (también botones y campos): Roboto.
const roboto = Roboto({
  subsets: ['latin'],
  weight: ['400', '500', '700'],
  variable: '--font-roboto',
});

export const metadata: Metadata = {
  title: 'Akar CRM',
  description: 'Sistema CRM de ventas de Akar Automotores',
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="es" className={roboto.variable}>
      <body>{children}</body>
    </html>
  );
}
