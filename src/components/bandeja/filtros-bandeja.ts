import { diaSemana, fechaLocal, fechaMasDias, horaCorta, instanteLocal } from '@/lib/fechas';
import type { HorarioSector, LeadBandeja, LeadEnLista } from '@/lib/tipos';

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
 * Minutos entre dos instantes que caen dentro del horario de atención (horarios de un sector en una sucursal,
 * hora de Argentina). Sin horario cargado, cuentan todos los minutos. Igual que minutos_habiles en la base.
 */
export function minutosHabiles(horarios: HorarioSector[], desde: number, hasta: number): number {
  if (hasta <= desde) return 0;
  if (horarios.length === 0) return (hasta - desde) / 60000;
  let total = 0;
  for (let dia = fechaLocal(new Date(desde)), fin = fechaLocal(new Date(hasta)); dia <= fin; dia = fechaMasDias(dia, 1)) {
    const iso = diaSemana(dia) || 7;
    for (const h of horarios) {
      if (h.dia !== iso) continue;
      const ini = Math.max(Date.parse(instanteLocal(dia, horaCorta(h.desde))), desde);
      const cierre = Math.min(Date.parse(instanteLocal(dia, horaCorta(h.hasta))), hasta);
      if (cierre > ini) total += (cierre - ini) / 60000;
    }
  }
  return total;
}

/** Horarios del sector y la sucursal de un chat. */
export const horariosDe = (todos: HorarioSector[], l: Pick<LeadEnLista, 'sucursal_id' | 'sector'>) =>
  todos.filter((h) => h.sucursal_id === l.sucursal_id && h.sector === l.sector);

type LeadDesatendido = Pick<LeadEnLista, 'ultimo_autor_tipo' | 'ultimo_mensaje_en' | 'sucursal_id' | 'sector'>;

/**
 * Desatendida: el último mensaje es del cliente y nadie (vendedor ni bot) le contestó en MINUTOS_DESATENDIDO,
 * contando solo los minutos dentro del horario de atención del sector en su sucursal.
 * Haberla leído no cuenta: sale de la pestaña recién cuando se le contesta.
 * minutosSinRespuesta es el tiempo real de espera (el que se muestra en la lista).
 */
export const minutosSinRespuesta = (l: Pick<LeadEnLista, 'ultimo_autor_tipo' | 'ultimo_mensaje_en'>, ahora: number) =>
  l.ultimo_autor_tipo === 'cliente' && l.ultimo_mensaje_en ? Math.floor((ahora - Date.parse(l.ultimo_mensaje_en)) / 60000) : null;
export const esDesatendido = (l: LeadDesatendido, ahora: number, horarios: HorarioSector[]) =>
  l.ultimo_autor_tipo === 'cliente' && !!l.ultimo_mensaje_en &&
  minutosHabiles(horariosDe(horarios, l), Date.parse(l.ultimo_mensaje_en), ahora) >= MINUTOS_DESATENDIDO;

/** Sin asignar: todavía no tiene vendedor (la atiende el bot o espera un vendedor). */
export const esSinAsignar = (l: Pick<LeadBandeja, 'vendedor_id'>) => !l.vendedor_id;

export const pasaFiltro = (l: Pick<LeadBandeja, 'leido' | 'vendedor_id'> & LeadDesatendido, filtro: FiltroBandeja, yoId: number, ahora: number, horarios: HorarioSector[]) => {
  switch (filtro) {
    case 'no': return !l.leido;
    case 'si': return l.leido;
    case 'mias': return l.vendedor_id === yoId;
    case 'sin': return esSinAsignar(l);
    case 'asignadas': return !!l.vendedor_id;
    case 'des': return esDesatendido(l, ahora, horarios);
    case 'todas': return true;
  }
};

/** Filtro por etiqueta (parámetro "e" de la URL): sin etiqueta elegida, pasan todas las conversaciones. */
export const etiquetaDesdeUrl = (e?: string | null) => Number(e) || null;
export const pasaEtiqueta = (l: LeadEnLista, etiquetaId: number | null) => etiquetaId === null || l.etiqueta_ids.includes(etiquetaId);
