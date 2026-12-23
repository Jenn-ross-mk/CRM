'use server';

import { refresh } from 'next/cache';
import { contexto, error, ok } from '@/lib/acciones';
import { instanteLocal, yaPaso } from '@/lib/fechas';
import type { LeadBandeja, Resultado } from '@/lib/tipos';

/**
 * Agenda una llamada o visita para un lead. Queda "pendiente" hasta que se marca como realizada o se cancela.
 * La usa el Panel general (agendados / agenda vencida).
 */
export async function agendarContacto(leadId: number, datos: { tipo: string; fecha: string; hora: string }): Promise<Resultado> {
  if (datos.tipo !== 'llamada' && datos.tipo !== 'visita') return error('Elegí llamada o visita.');
  if (!/^\d{4}-\d{2}-\d{2}$/.test(datos.fecha) || !/^\d{2}:\d{2}$/.test(datos.hora)) return error('Completá la fecha y la hora.');
  if (yaPaso(instanteLocal(datos.fecha, datos.hora))) return error('Ese horario ya pasó. Elegí uno futuro.');
  const { supabase, usuario } = await contexto();
  const { data: lead } = await supabase.from('bandeja').select('nombre, telefono, sucursal_id, vendedor_id, vehiculo_interes')
    .eq('id', leadId).maybeSingle<Pick<LeadBandeja, 'nombre' | 'telefono' | 'sucursal_id' | 'vendedor_id' | 'vehiculo_interes'>>();
  if (!lead) return error('No se encontró el lead.');
  const { error: e } = await supabase.from('turnos').insert({
    tipo: datos.tipo,
    lead_id: leadId,
    cliente_nombre: lead.nombre,
    cliente_telefono: lead.telefono,
    vehiculo: lead.vehiculo_interes,
    sucursal_id: lead.sucursal_id,
    vendedor_id: lead.vendedor_id ?? usuario.id,
    fecha_hora: instanteLocal(datos.fecha, datos.hora),
    estado: 'pendiente',
  });
  if (e) return error(e);
  refresh();
  return ok(datos.tipo === 'llamada' ? 'Llamada agendada. Se creó la alerta para ese día.' : 'Visita agendada. Se creó la alerta para ese día.');
}

/** Mueve un agendamiento a otra fecha. El motivo es obligatorio; la base lo valida y lo registra en el historial. */
export async function reagendarTurno(id: number, datos: { fecha: string; hora: string; motivo: string }): Promise<Resultado> {
  if (!datos.motivo) return error('Elegí el motivo del reagendamiento.');
  if (!/^\d{4}-\d{2}-\d{2}$/.test(datos.fecha) || !/^\d{2}:\d{2}$/.test(datos.hora)) return error('Elegí la nueva fecha y hora.');
  if (yaPaso(instanteLocal(datos.fecha, datos.hora))) return error('Ese horario ya pasó. Elegí uno futuro.');
  const { supabase } = await contexto();
  const { error: e } = await supabase.rpc('reagendar_turno', { p_turno_id: id, p_fecha_hora: instanteLocal(datos.fecha, datos.hora), p_motivo: datos.motivo });
  if (e) return error(e);
  refresh();
  return ok('Reagendado. La alerta se movió a la nueva fecha.');
}

/** Marca un agendamiento como realizado. */
export async function marcarTurnoRealizado(id: number): Promise<Resultado> {
  const { supabase } = await contexto();
  const { error: e } = await supabase.rpc('marcar_turno_realizado', { p_turno_id: id });
  if (e) return error(e);
  refresh();
  return ok();
}

/** Marca como realizada ('hecho') o cancela ('rechazado') una llamada o visita. */
export async function cerrarAgenda(id: number, estado: 'hecho' | 'rechazado'): Promise<Resultado> {
  if (estado !== 'hecho' && estado !== 'rechazado') return error('Estado inválido.');
  const { supabase } = await contexto();
  // Solo mientras está pendiente: una llamada o visita ya hecha o cancelada no cambia más.
  const { data, error: e } = await supabase.from('turnos').update({ estado }).eq('id', id).neq('tipo', 'test_drive').eq('estado', 'pendiente').select('id');
  if (e) return error(e);
  if (!data?.length) return error('Esta agenda ya se realizó o se canceló, o no tenés permiso para modificarla.');
  refresh();
  return ok();
}
