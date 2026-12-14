'use server';

import { contexto, error, ok } from '@/lib/acciones';
import type { Resultado } from '@/lib/tipos';

/** Marca como leídas las notificaciones indicadas del usuario logueado (o todas si no se indican). */
export async function marcarNotificacionesLeidas(ids?: number[]): Promise<Resultado> {
  const { supabase, usuario } = await contexto();
  let consulta = supabase.from('notificaciones').update({ leida: true }).eq('usuario_id', usuario.id).eq('leida', false);
  if (ids?.length) consulta = consulta.in('id', ids);
  const { error: e } = await consulta;
  if (e) return error(e);
  return ok();
}
