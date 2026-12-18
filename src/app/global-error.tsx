'use client';

import { PantallaError } from '@/components/pantalla-error';

/** Errores que no puede atrapar ninguna otra pantalla (por ejemplo, en el armado general de la página). */
export default function GlobalError(props: { error: Error & { digest?: string }; retry: () => void }) {
  return (
    <html lang="es">
      <body style={{ margin: 0, background: '#fff' }}>
        <title>Error · Akar CRM</title>
        <PantallaError {...props} />
      </body>
    </html>
  );
}
