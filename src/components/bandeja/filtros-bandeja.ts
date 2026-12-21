import type { LeadBandeja, LeadEnLista } from '@/lib/tipos';

/**
 * Pestañas de la lista de conversaciones. El vendedor ve No leídos / Leídos / Desatendidos; gestión, Mías / Sin asignar /
 * Asignadas / Desatendidos.
 * En gestión, si se elige un vendedor en el desplegable, se ven todas sus conversaciones ("todas", sin pestañas).
 */
export type FiltroBandeja = 'no' | 'si' | 'mias' | 'sin' | 'asignadas' | 'des' | 'todas';

export const filtroDesdeUrl = (modo: 'vendedor' | 'gestion', f?: string, v?: string): FiltroBandeja => {
  if (modo === 'vendedor') return f === 'si' || f === 'des' ? f : 'no';
  if (v) return 'todas';
  return f === 'sin' || f === 'asignadas' || f === 'des' ? f : 'mias';
};

/** Minutos sin respuesta para que una conversación cuente como desatendida. */
export const MINUTOS_DESATENDIDO = 15;

/**
 * Desatendida: el último mensaje es del cliente y nadie (vendedor ni bot) le contestó en MINUTOS_DESATENDIDO.
 * Haberla leído no cuenta: sale de la pestaña recién cuando se le contesta.
 */
export const minutosSinRespuesta = (l: Pick<LeadBandeja, 'ultimo_autor_tipo' | 'ultimo_mensaje_en'>, ahora: number) =>
  l.ultimo_autor_tipo === 'cliente' && l.ultimo_mensaje_en ? Math.floor((ahora - Date.parse(l.ultimo_mensaje_en)) / 60000) : null;
export const esDesatendido = (l: Pick<LeadBandeja, 'ultimo_autor_tipo' | 'ultimo_mensaje_en'>, ahora: number) =>
  (minutosSinRespuesta(l, ahora) ?? -1) >= MINUTOS_DESATENDIDO;

/** Sin asignar: todavía no tiene vendedor (la atiende el bot o espera un vendedor). */
export const esSinAsignar = (l: Pick<LeadBandeja, 'vendedor_id'>) => !l.vendedor_id;

export const pasaFiltro = (l: Pick<LeadBandeja, 'leido' | 'vendedor_id' | 'ultimo_autor_tipo' | 'ultimo_mensaje_en'>, filtro: FiltroBandeja, yoId: number, ahora: number) => {
  switch (filtro) {
    case 'no': return !l.leido;
    case 'si': return l.leido;
    case 'mias': return l.vendedor_id === yoId;
    case 'sin': return esSinAsignar(l);
    case 'asignadas': return !!l.vendedor_id;
    case 'des': return esDesatendido(l, ahora);
    case 'todas': return true;
  }
};

/** Filtro por etiqueta (parámetro "e" de la URL): sin etiqueta elegida, pasan todas las conversaciones. */
export const etiquetaDesdeUrl = (e?: string | null) => Number(e) || null;
export const pasaEtiqueta = (l: LeadEnLista, etiquetaId: number | null) => etiquetaId === null || l.etiqueta_ids.includes(etiquetaId);
