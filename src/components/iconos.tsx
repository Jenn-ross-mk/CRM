// Íconos del riel (mismos trazos SVG que el mockup).
const base = { viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', strokeWidth: 2 } as const;

export const Iconos = {
  tablero: (
    <svg {...base}><rect x="3" y="3" width="7.5" height="9" rx="1.5" /><rect x="13.5" y="3" width="7.5" height="5" rx="1.5" /><rect x="13.5" y="11" width="7.5" height="10" rx="1.5" /><rect x="3" y="15" width="7.5" height="6" rx="1.5" /></svg>
  ),
  cliente: (
    <svg {...base}><rect x="3" y="4" width="18" height="16" rx="2" /><circle cx="9" cy="10.5" r="2.5" /><path d="M5.5 17c.6-2 2-3 3.5-3s2.9 1 3.5 3M14.5 9h4M14.5 12.5h4" /></svg>
  ),
  inicio: (
    <svg {...base}><path d="M3 10.5 12 3l9 7.5" /><path d="M5 9.5V21h14V9.5" /></svg>
  ),
  externo: (
    <svg {...base}><path d="M14 4h6v6" /><path d="M20 4l-9 9" /><path d="M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5" /></svg>
  ),
  plantilla: (
    <svg {...base}><rect x="4" y="3" width="16" height="18" rx="2" /><path d="M8 8h8M8 12h8M8 16h5" /></svg>
  ),
  clip: (
    <svg {...base}><path d="M21 11.5 12.5 20a5 5 0 0 1-7-7L14 4.5a3.3 3.3 0 0 1 4.7 4.7L10.2 17.7a1.7 1.7 0 0 1-2.4-2.4L15.5 7.6" /></svg>
  ),
  mensajes: (
    <svg {...base}><path d="M4 4h16v12H7l-3 3V4Z" /></svg>
  ),
  calendario: (
    <svg {...base}><rect x="3" y="5" width="18" height="16" rx="2" /><path d="M3 10h18M8 3v4M16 3v4" /></svg>
  ),
  reloj: (
    <svg {...base}><circle cx="12" cy="12" r="9" /><path d="M12 7v5l3.5 2" /></svg>
  ),
  trofeo: (
    <svg {...base}><path d="M8 21h8M12 17v4M7 4h10v4a5 5 0 0 1-10 0V4Z" /><path d="M7 6H4a3 3 0 0 0 3 5M17 6h3a3 3 0 0 1-3 5" /></svg>
  ),
  embudo: (
    <svg {...base}><path d="M3 5h18l-7 9v6l-4 2v-8L3 5Z" /></svg>
  ),
  personas: (
    <svg {...base}><circle cx="9" cy="8" r="3.2" /><path d="M3 20c0-3.3 2.7-6 6-6s6 2.7 6 6" /><circle cx="17.5" cy="9" r="2.4" /><path d="M15.3 14.2c2.6.3 4.7 2.5 4.7 5.8" /></svg>
  ),
  ubicacion: (
    <svg {...base}><path d="M12 21s7-6.3 7-11.5A7 7 0 0 0 5 9.5C5 14.7 12 21 12 21Z" /><circle cx="12" cy="9.5" r="2.4" /></svg>
  ),
  documento: (
    <svg {...base}><path d="M4 4h11l5 5v11H4Z" /><path d="M9 12h6M9 16h6M9 8h3" /></svg>
  ),
  megafono: (
    <svg {...base}><path d="M3 11v2a1 1 0 0 0 1 1h2l5 4V6L6 10H4a1 1 0 0 0-1 1Z" /><path d="M15 9a4 4 0 0 1 0 6M18 6a8 8 0 0 1 0 12" /></svg>
  ),
  salir: (
    <svg {...base} width="16" height="16"><path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4" /><path d="M16 17l5-5-5-5" /><path d="M21 12H9" /></svg>
  ),
  horario: (
    <svg {...base}><rect x="3" y="4" width="18" height="17" rx="2" /><path d="M3 9h18M8 2v4M16 2v4" /><circle cx="12" cy="15" r="3" /><path d="M12 13.8V15l.9.7" /></svg>
  ),
  bot: (
    <svg {...base}><rect x="4" y="8" width="16" height="11" rx="3" /><path d="M12 4v4M9 13h.01M15 13h.01" /><path d="M2 13v2M22 13v2" /></svg>
  ),
  campana: (
    <svg {...base}><path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9" /><path d="M13.7 21a2 2 0 0 1-3.4 0" /></svg>
  ),
  buscar: (
    <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2"><circle cx="11" cy="11" r="7" /><path d="m21 21-4.3-4.3" /></svg>
  ),
};
