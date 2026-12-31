'use client';

import { useEffect, useState } from 'react';

/**
 * Lo que se ve si algo falla al mostrar una pantalla o al guardar. Muestra el detalle técnico
 * (mensaje y código) para poder encontrar la causa exacta, y permite reintentar o recargar.
 */
// Estilos propios: esta pantalla también se usa cuando no cargaron los estilos generales del CRM.
const boton: React.CSSProperties = { background: '#00264d', color: '#fff', border: '1px solid #00264d', borderRadius: 6, padding: '8px 14px', fontSize: 13, fontWeight: 600, fontFamily: 'inherit', cursor: 'pointer' };

/**
 * Después de cada publicación cambian los códigos internos de los botones (las Server Actions de Next.js). Una pestaña
 * abierta desde antes sigue usando los viejos y el servidor ya no los reconoce: eso no se arregla reintentando,
 * solo recargando la página. Lo detectamos por el mensaje que da Next.js en ese caso.
 */
const esVersionVieja = (e: Error) =>
  e.name === 'UnrecognizedActionError' || /Server Action "[^"]*" was not found on the server/.test(e.message);

const CLAVE_RECARGA = 'crm-recarga-version';
const ESPERA_MS = 3000;

export function PantallaError({ error, retry }: { error: Error & { digest?: string }; retry: () => void }) {
  const versionVieja = esVersionVieja(error);
  // Se recarga sola, salvo que ya se haya recargado por esto hace menos de un minuto (así no entra en un bucle).
  const [recargaSola] = useState(
    () => versionVieja && typeof window !== 'undefined' && Date.now() - (Number(sessionStorage.getItem(CLAVE_RECARGA)) || 0) >= 60_000
  );

  useEffect(() => {
    if (!recargaSola) return;
    const t = setTimeout(() => {
      sessionStorage.setItem(CLAVE_RECARGA, String(Date.now()));
      window.location.reload();
    }, ESPERA_MS);
    return () => clearTimeout(t);
  }, [recargaSola]);

  if (recargaSola) {
    return (
      <div style={{ maxWidth: 520, margin: '12vh auto', padding: '0 16px', fontFamily: 'Roboto, system-ui, sans-serif', color: '#0b1b33' }}>
        <h2 style={{ fontSize: 20, margin: '0 0 8px' }}>Hay una versión nueva del CRM</h2>
        <p style={{ margin: '0 0 16px', color: '#4a5a73', fontSize: 14 }}>
          Se está recargando la página. Lo que estabas haciendo no se guardó: cuando termine de cargar, hacelo de nuevo.
        </p>
        <button type="button" style={boton} onClick={() => window.location.reload()}>Recargar ahora</button>
      </div>
    );
  }

  const detalle = [error.message, error.digest && `Código: ${error.digest}`].filter(Boolean).join('\n');
  return (
    <div style={{ maxWidth: 520, margin: '12vh auto', padding: '0 16px', fontFamily: 'Roboto, system-ui, sans-serif', color: '#0b1b33' }}>
      <h2 style={{ fontSize: 20, margin: '0 0 8px' }}>No se pudo completar la acción</h2>
      <p style={{ margin: '0 0 16px', color: '#4a5a73', fontSize: 14 }}>
        Probá de nuevo. Si vuelve a pasar, sacale una captura a esta pantalla (con el detalle de abajo) y mandásela a quien mantiene el CRM.
      </p>
      <div style={{ display: 'flex', gap: 8, marginBottom: 16 }}>
        <button type="button" style={boton} onClick={() => (versionVieja ? window.location.reload() : retry())}>Reintentar</button>
        <button type="button" style={{ ...boton, background: '#fff', color: '#0b1b33', border: '1px solid #d0d7e2' }} onClick={() => window.location.reload()}>Recargar la página</button>
      </div>
      {detalle && (
        <pre style={{ whiteSpace: 'pre-wrap', wordBreak: 'break-word', background: '#f4f6f9', border: '1px solid #e2e7ef', borderRadius: 6, padding: 12, fontSize: 12, color: '#4a5a73' }}>
          {detalle}
        </pre>
      )}
    </div>
  );
}
