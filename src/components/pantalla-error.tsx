'use client';

/**
 * Lo que se ve si algo falla al mostrar una pantalla o al guardar. Muestra el detalle técnico
 * (mensaje y código) para poder encontrar la causa exacta, y permite reintentar o recargar.
 */
// Estilos propios: esta pantalla también se usa cuando no cargaron los estilos generales del CRM.
const boton: React.CSSProperties = { background: '#00264d', color: '#fff', border: '1px solid #00264d', borderRadius: 6, padding: '8px 14px', fontSize: 13, fontWeight: 600, fontFamily: 'inherit', cursor: 'pointer' };

export function PantallaError({ error, retry }: { error: Error & { digest?: string }; retry: () => void }) {
  const detalle = [error.message, error.digest && `Código: ${error.digest}`].filter(Boolean).join('\n');
  return (
    <div style={{ maxWidth: 520, margin: '12vh auto', padding: '0 16px', fontFamily: 'Roboto, system-ui, sans-serif', color: '#0b1b33' }}>
      <h2 style={{ fontSize: 20, margin: '0 0 8px' }}>No se pudo completar la acción</h2>
      <p style={{ margin: '0 0 16px', color: '#4a5a73', fontSize: 14 }}>
        Probá de nuevo. Si vuelve a pasar, sacale una captura a esta pantalla (con el detalle de abajo) y mandásela a quien mantiene el CRM.
      </p>
      <div style={{ display: 'flex', gap: 8, marginBottom: 16 }}>
        <button type="button" style={boton} onClick={() => retry()}>Reintentar</button>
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
