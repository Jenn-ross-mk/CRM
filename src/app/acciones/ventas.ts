'use server';

import { refresh } from 'next/cache';
import { contexto, error, ok, texto } from '@/lib/acciones';
import { SECTORES_VENTA } from '@/lib/constantes';
import type { CampoExtra, Resultado, Sector } from '@/lib/tipos';

/**
 * Monto escrito a mano -> número. Se acepta el formato argentino y el que usa punto para los centavos:
 * "$ 30.000.000,50" / "30000000,50" / "30000000.50" -> 30000000.5 · "1.500" / "30.000.000" -> miles.
 * Con coma, la coma es la de los centavos y los puntos son de miles. Sin coma, el último punto seguido de 1 o 2
 * cifras al final es el de los centavos; los demás puntos son de miles. Vacío o inválido -> null.
 */
function monto(valor: string): number | null {
  const limpio = valor.replace(/[^\d,.-]/g, '');
  if (!limpio) return null;
  const normal = limpio.includes(',')
    ? limpio.replace(/\./g, '').replace(',', '.')
    : limpio.replace(/\.(?=.*\.)/g, '').replace(/\.(\d{3})$/, '$1');
  const n = Number(normal);
  return Number.isFinite(n) ? n : null;
}

/** Datos del formulario de venta (alta o edición), ya validados. */
async function datosVenta(supabase: Awaited<ReturnType<typeof contexto>>['supabase'], fd: FormData) {
  const cliente = texto(fd, 'cliente');
  const vehiculo = texto(fd, 'vehiculo');
  const vendedorId = Number(texto(fd, 'vendedor_id'));
  if (!cliente || !vehiculo || !vendedorId) return null;
  const fecha = texto(fd, 'fecha');
  const { data: vendedor } = await supabase.from('equipo').select('sucursal_id, sector').eq('id', vendedorId).maybeSingle<{ sucursal_id: number | null; sector: Sector | null }>();
  const sectorElegido = texto(fd, 'sector') as Sector;
  const sector = SECTORES_VENTA.includes(sectorElegido) ? sectorElegido : vendedor?.sector && SECTORES_VENTA.includes(vendedor.sector) ? vendedor.sector : 'convencional';
  return {
    cliente_nombre: cliente,
    vehiculo,
    vendedor_id: vendedorId,
    sucursal_id: Number(texto(fd, 'sucursal_id')) || vendedor?.sucursal_id || null,
    sector,
    fecha: /^\d{4}-\d{2}-\d{2}$/.test(fecha) ? fecha : undefined,
    monto: monto(texto(fd, 'monto')),
  };
}

export async function crearVenta(fd: FormData): Promise<Resultado> {
  const { supabase, esGestion } = await contexto();
  if (!esGestion) return error('No tenés permisos para registrar ventas.');
  const datos = await datosVenta(supabase, fd);
  if (!datos) return error('Completá cliente, vehículo y vendedor.');
  const { error: e } = await supabase.from('ventas').insert(datos);
  if (e) return error(e);
  refresh();
  return ok('Venta registrada.');
}

/**
 * Corrige una venta cargada a mano. Las ventas que nacen de un lead se manejan desde la etapa del lead
 * (si se vuelve atrás la etapa, la venta se borra sola).
 */
export async function editarVenta(id: number, fd: FormData): Promise<Resultado> {
  const { supabase, esGestion } = await contexto();
  if (!esGestion) return error('No tenés permisos para modificar ventas.');
  const datos = await datosVenta(supabase, fd);
  if (!datos) return error('Completá cliente, vehículo y vendedor.');
  const { data, error: e } = await supabase.from('ventas').update(datos).eq('id', id).is('lead_id', null).select('id');
  if (e) return error(e);
  if (!data?.length) return error('No se pudo modificar: la venta no existe, viene de un lead o no tenés permiso.');
  refresh();
  return ok('Venta modificada.');
}

/** Borra una venta cargada a mano. */
export async function eliminarVenta(id: number): Promise<Resultado> {
  const { supabase, esGestion } = await contexto();
  if (!esGestion) return error('No tenés permisos para borrar ventas.');
  const { data, error: e } = await supabase.from('ventas').delete().eq('id', id).is('lead_id', null).select('id');
  if (e) return error(e);
  if (!data?.length) return error('No se pudo borrar: la venta no existe, viene de un lead o no tenés permiso.');
  refresh();
  return ok('Venta borrada.');
}

/** Agrega un dato a la venta. Lo hace la base en una sola operación: si dos personas agregan a la vez, quedan los dos. */
export async function agregarCampoExtra(ventaId: number, campo: CampoExtra): Promise<Resultado> {
  const k = campo.k.trim();
  const v = campo.v.trim();
  if (!k || !v) return error('Completá el campo y el valor.');
  const { supabase } = await contexto();
  const { error: e } = await supabase.rpc('agregar_dato_venta', { p_venta_id: ventaId, p_campo: k, p_valor: v });
  if (e) return error(e);
  refresh();
  return ok();
}
