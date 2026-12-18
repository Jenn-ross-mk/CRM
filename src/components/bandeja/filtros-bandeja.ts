import type { LeadBandeja, LeadEnLista } from '@/lib/tipos';

/**
 * Pestañas de la lista de conversaciones. El vendedor ve No leídos / Leídos; gestión, Mías / Sin asignar / Asignadas.
 * En gestión, si se elige un vendedor en el desplegable, se ven todas sus conversaciones ("todas", sin pestañas).
 */
export type FiltroBandeja = 'no' | 'si' | 'mias' | 'sin' | 'asignadas' | 'todas';

export const filtroDesdeUrl = (modo: 'vendedor' | 'gestion', f?: string, v?: string): FiltroBandeja => {
  if (modo === 'vendedor') return f === 'si' ? 'si' : 'no';
  if (v) return 'todas';
  return f === 'sin' || f === 'asignadas' ? f : 'mias';
};

/** Sin asignar: todavía no tiene vendedor (la atiende el bot o espera un vendedor). */
export const esSinAsignar = (l: Pick<LeadBandeja, 'vendedor_id'>) => !l.vendedor_id;

export const pasaFiltro = (l: Pick<LeadBandeja, 'leido' | 'vendedor_id'>, filtro: FiltroBandeja, yoId: number) => {
  switch (filtro) {
    case 'no': return !l.leido;
    case 'si': return l.leido;
    case 'mias': return l.vendedor_id === yoId;
    case 'sin': return esSinAsignar(l);
    case 'asignadas': return !!l.vendedor_id;
    case 'todas': return true;
  }
};

/** Filtro por etiqueta (parámetro "e" de la URL): sin etiqueta elegida, pasan todas las conversaciones. */
export const etiquetaDesdeUrl = (e?: string | null) => Number(e) || null;
export const pasaEtiqueta = (l: LeadEnLista, etiquetaId: number | null) => etiquetaId === null || l.etiqueta_ids.includes(etiquetaId);
