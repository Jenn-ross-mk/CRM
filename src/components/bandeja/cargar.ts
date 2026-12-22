import 'server-only';
import { detalleLead, listarBandeja, listarEtapas, listarHorariosSector, listarEtiquetas, listarModelos, listarSucursales, listarUsuarios } from '@/lib/datos';
import type { Sesion } from '@/lib/sesion';
import type { PropsBandeja } from './bandeja';
import { etiquetaDesdeUrl, filtroDesdeUrl, pasaEtiqueta, pasaFiltro } from './filtros-bandeja';

export type ParamsBandeja = { f?: string; lead?: string; q?: string; v?: string; e?: string };

/** Carga todo lo que necesita la bandeja según el rol y los parámetros de la URL. */
export async function cargarBandeja(modo: 'vendedor' | 'gestion', sesion: Sesion, params: ParamsBandeja): Promise<PropsBandeja> {
  const yo = sesion.usuario;
  const filtro = filtroDesdeUrl(modo, params.f, params.v);
  const etiquetaId = etiquetaDesdeUrl(params.e);
  // Si la URL ya dice qué lead abrir, su detalle se busca en paralelo con la lista.
  const leadPedido = Number(params.lead) || null;
  const [leads, usuarios, sucursales, modelos, etapas, etiquetas, horarios, detallePedido] = await Promise.all([
    listarBandeja({
      vendedorId: modo === 'vendedor' ? yo.id : Number(params.v) || null,
      q: params.q,
    }),
    listarUsuarios(),
    listarSucursales(),
    listarModelos(),
    listarEtapas(),
    listarEtiquetas(),
    listarHorariosSector(),
    leadPedido ? detalleLead(leadPedido) : Promise.resolve(null),
  ]);

  let seleccionado = detallePedido;
  if (!leadPedido) {
    const primero = leads.find((l) => pasaEtiqueta(l, etiquetaId) && pasaFiltro(l, filtro, yo.id, Date.now(), horarios))?.id;
    if (primero) seleccionado = await detalleLead(primero);
  }

  return { modo, leads, filtro, seleccionado, usuarios, sucursales, modelos, etapas, etiquetas, horarios, yo, misSucursales: sesion.misSucursales };
}
