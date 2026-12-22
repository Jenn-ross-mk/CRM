import 'server-only';
import { enGrupos, todasLasFilas } from './paginar';
import type { ConteoVentas } from './ranking';
import { crearClienteServidor } from './supabase/server';
import { TRAMOS_SEGUIMIENTO, ordenEtapa, ordenFinal } from './constantes';
import { diasDesde, fechaLocal, fechaMasDias, instanteLocal, msHaceDias } from './fechas';
import { COLUMNAS_LEAD_PANEL, type Agenda, type LeadPanel } from './panel';
import type { Alerta, EntradaHistorial, EtapaPipeline, Etiqueta, Horario, HorarioSector, LeadBandeja, LeadEnLista, Mensaje, Miembro, Nota, Notificacion, Reagendamiento, Sucursal, TestDriveOcupado, Turno, Usuario, Venta } from './tipos';

export interface DetalleLead {
  lead: LeadBandeja;
  mensajes: Mensaje[];
  notas: Nota[];
  alertas: Alerta[];
  turnos: Turno[];
  etiquetas: Etiqueta[];
  venta: Venta | null;
  /** Asignaciones del lead (del bot, automáticas o manuales): se muestran como registro dentro del chat. */
  asignaciones: EntradaHistorial[];
}

/** El equipo (todos los usuarios) sin email ni teléfono: para nombres, fotos, sucursales y ranking. */
export async function listarUsuarios(): Promise<Miembro[]> {
  const supabase = await crearClienteServidor();
  return todasLasFilas<Miembro>(() => supabase.from('equipo').select('id, nombre, foto_url, rol, sucursal_id, sector, estado, activo').order('nombre').order('id'));
}

/** Fichas completas de los usuarios (con email y teléfono). Solo las ve el administrador (RLS). */
export async function listarUsuariosCompletos(): Promise<Usuario[]> {
  const supabase = await crearClienteServidor();
  return todasLasFilas<Usuario>(() => supabase.from('usuarios').select('*').order('nombre').order('id'));
}

export async function listarSucursales(): Promise<Sucursal[]> {
  const supabase = await crearClienteServidor();
  const { data } = await supabase.from('sucursales').select('*').order('nombre');
  return (data ?? []) as Sucursal[];
}

/** Horario de atención de cada sector en cada sucursal (para contar los minutos de un chat desatendido). */
export async function listarHorariosSector(): Promise<HorarioSector[]> {
  const supabase = await crearClienteServidor();
  const { data } = await supabase.from('horarios_sector').select('sucursal_id, sector, dia, desde, hasta').order('id');
  return (data ?? []) as HorarioSector[];
}

export async function listarModelos(): Promise<string[]> {
  const supabase = await crearClienteServidor();
  const { data } = await supabase.from('modelos').select('nombre').eq('activo', true).order('nombre');
  return (data ?? []).map((m) => m.nombre as string);
}

export async function listarEtapas(): Promise<EtapaPipeline[]> {
  const supabase = await crearClienteServidor();
  const { data } = await supabase.from('etapas_pipeline').select('*').order('sector').order('orden');
  return (data ?? []) as EtapaPipeline[];
}

export async function listarEtiquetas(): Promise<Etiqueta[]> {
  const supabase = await crearClienteServidor();
  const { data } = await supabase.from('etiquetas').select('*').order('nombre');
  return (data ?? []) as Etiqueta[];
}

/** Columnas que usa la lista de conversaciones (no hace falta traer el lead entero de cada una). */
const COLUMNAS_LEAD_LISTA = 'id, nombre, canal, prioridad, vendedor_id, modo, leido, ultimo_mensaje_en, ultimo_texto, ultimo_tipo, ultimo_autor_tipo, ultimo_autor_usuario_id, sucursal_id, sector';

/** Todas las conversaciones abiertas visibles para el usuario (RLS), con filtros opcionales. Sin tope: ninguna queda afuera. */
export async function listarBandeja(filtros: { vendedorId?: number | null; q?: string }): Promise<LeadEnLista[]> {
  const supabase = await crearClienteServidor();
  const q = filtros.q?.replace(/[%,()]/g, ' ').trim();
  // Los chats cerrados no se listan: se ven en el Panel general.
  const leads = await todasLasFilas<Omit<LeadEnLista, 'etiqueta_ids'>>(() => {
    let query = supabase.from('bandeja').select(COLUMNAS_LEAD_LISTA).neq('estado', 'cerrado');
    if (filtros.vendedorId) query = query.eq('vendedor_id', filtros.vendedorId);
    if (q) query = query.or(`nombre.ilike.%${q}%,telefono.ilike.%${q}%,canal_id.ilike.%${q}%`);
    return query.order('ultimo_mensaje_en', { ascending: false }).order('id', { ascending: false });
  });
  // Etiquetas de los leads de la lista, para mostrarlas en cada conversación y poder filtrar por ellas.
  // Se piden por grupos de ids: con muchas conversaciones, todos los ids juntos no entran en un solo pedido.
  const porLead = new Map<number, number[]>();
  const grupos = await Promise.all(enGrupos(leads.map((l) => l.id)).map((ids) => todasLasFilas<{ lead_id: number; etiqueta_id: number }>(() =>
    supabase.from('lead_etiquetas').select('lead_id, etiqueta_id').in('lead_id', ids).order('creado_en').order('lead_id').order('etiqueta_id'))));
  for (const f of grupos.flat()) porLead.set(f.lead_id, [...(porLead.get(f.lead_id) ?? []), f.etiqueta_id]);
  return leads.map((l) => ({ ...l, etiqueta_ids: porLead.get(l.id) ?? [] }));
}

export async function detalleLead(id: number): Promise<DetalleLead | null> {
  const supabase = await crearClienteServidor();
  // Todo en paralelo: si el lead no es visible (RLS), las demás consultas vuelven vacías.
  const [{ data: lead }, mensajes, notas, alertas, turnos, etiquetas, venta, asignaciones] = await Promise.all([
    supabase.from('bandeja').select('*').eq('id', id).maybeSingle<LeadBandeja>(),
    todasLasFilas<Mensaje>(() => supabase.from('mensajes').select('*').eq('lead_id', id).order('creado_en').order('id')),
    todasLasFilas<Nota>(() => supabase.from('notas').select('*').eq('lead_id', id).order('creado_en').order('id')),
    supabase.from('alertas').select('*').eq('lead_id', id).order('fecha_hora'),
    supabase.from('turnos').select('*').eq('lead_id', id).in('estado', ['pendiente', 'aprobado']).order('fecha_hora'),
    supabase.from('lead_etiquetas').select('etiquetas(*)').eq('lead_id', id).order('creado_en'),
    supabase.from('ventas').select('*').eq('lead_id', id).limit(1).maybeSingle(),
    todasLasFilas<EntradaHistorial>(() => supabase.from('lead_historial').select('*').eq('lead_id', id).eq('tipo', 'asignacion').order('creado_en').order('id')),
  ]);
  if (!lead) return null;
  return {
    lead,
    asignaciones,
    mensajes,
    notas,
    alertas: (alertas.data ?? []) as Alerta[],
    turnos: (turnos.data ?? []) as Turno[],
    etiquetas: ((etiquetas.data ?? []) as unknown as { etiquetas: Etiqueta | null }[]).map((f) => f.etiquetas).filter((e): e is Etiqueta => !!e),
    venta: (venta.data ?? null) as Venta | null,
  };
}

export async function listarAlertasPropias(usuarioId: number): Promise<Alerta[]> {
  const supabase = await crearClienteServidor();
  return todasLasFilas<Alerta>(() => supabase.from('alertas').select('*').eq('usuario_id', usuarioId).order('fecha_hora').order('id'));
}

export async function listarVentas(filtros: { desde?: string; hasta?: string } = {}): Promise<Venta[]> {
  const supabase = await crearClienteServidor();
  return todasLasFilas<Venta>(() => {
    let query = supabase.from('ventas').select('*');
    if (filtros.desde) query = query.gte('fecha', filtros.desde);
    if (filtros.hasta) query = query.lt('fecha', filtros.hasta);
    return query.order('fecha', { ascending: false }).order('id', { ascending: false });
  });
}

/**
 * Cantidad de ventas por vendedor, sucursal y sector en un rango de fechas, de todas las sucursales.
 * Lo calcula la base (ranking_ventas): así todos ven el ranking completo sin ver las ventas de los demás.
 */
export async function rankingVentas(filtros: { desde?: string; hasta?: string } = {}): Promise<ConteoVentas[]> {
  const supabase = await crearClienteServidor();
  const { data, error } = await supabase.rpc('ranking_ventas', { p_desde: filtros.desde ?? null, p_hasta: filtros.hasta ?? null });
  if (error) throw new Error(error.message);
  return (data ?? []) as ConteoVentas[];
}

/** Horarios de test drive ya tomados desde un instante (de todos los vendedores, sin datos de los clientes). */
export async function testDrivesOcupados(desde: string): Promise<TestDriveOcupado[]> {
  const supabase = await crearClienteServidor();
  const { data, error } = await supabase.rpc('test_drives_ocupados', { p_desde: desde });
  if (error) throw new Error(error.message);
  return (data ?? []) as TestDriveOcupado[];
}

/** Turnos de test drive desde una fecha (instante ISO). */
export async function listarTurnos(filtros: { desde?: string } = {}): Promise<Turno[]> {
  const supabase = await crearClienteServidor();
  return todasLasFilas<Turno>(() => {
    let query = supabase.from('turnos').select('*').eq('tipo', 'test_drive');
    if (filtros.desde) query = query.gte('fecha_hora', filtros.desde);
    return query.order('fecha_hora').order('id');
  });
}

/** Agendamientos propios desde una fecha (los horarios tomados por otros vienen de testDrivesOcupados). */
export async function listarAgendamientos(filtros: { desde: string; vendedorId: number }): Promise<Turno[]> {
  const supabase = await crearClienteServidor();
  return todasLasFilas<Turno>(() => supabase.from('turnos').select('*').gte('fecha_hora', filtros.desde)
    .eq('vendedor_id', filtros.vendedorId).order('fecha_hora').order('id'));
}

export type AlertaHoy = Alerta & { turno: Pick<Turno, 'tipo' | 'estado'> | null };

/** Alertas de hoy que todavía no se marcaron como hechas: las del aviso emergente y el ícono rojo de Agendamientos. */
export async function alertasDeHoy(usuarioId: number): Promise<AlertaHoy[]> {
  const supabase = await crearClienteServidor();
  const hoy = fechaLocal();
  const { data } = await supabase.from('alertas').select('*, turno:turnos(tipo, estado)').eq('usuario_id', usuarioId).eq('leida', false)
    .gte('fecha_hora', instanteLocal(hoy, '00:00')).lt('fecha_hora', instanteLocal(fechaMasDias(hoy, 1), '00:00')).order('fecha_hora');
  return (data ?? []) as AlertaHoy[];
}

/** Últimas notificaciones del usuario (las nuevas llegan después por Realtime). */
export async function notificacionesRecientes(usuarioId: number): Promise<Notificacion[]> {
  const supabase = await crearClienteServidor();
  const { data } = await supabase.from('notificaciones').select('id, lead_id, tipo, mensaje, leida, creado_en')
    .eq('usuario_id', usuarioId).order('creado_en', { ascending: false }).limit(30);
  return (data ?? []) as Notificacion[];
}

/** Horarios de los vendedores desde una fecha 'YYYY-MM-DD'. */
export async function listarHorarios(desde: string): Promise<Horario[]> {
  const supabase = await crearClienteServidor();
  return todasLasFilas<Horario>(() => supabase.from('horarios_vendedor').select('*').gte('fecha', desde).order('fecha').order('hora_desde').order('id'));
}

/** Rango [desde, hasta) de un mes 'YYYY-MM'. */
export function rangoMes(clave: string): { desde: string; hasta: string } {
  const [y, m] = clave.split('-').map(Number);
  const sig = m === 12 ? `${y + 1}-01` : `${y}-${String(m + 1).padStart(2, '0')}`;
  return { desde: `${clave}-01`, hasta: `${sig}-01` };
}

export interface PendienteSeguimiento {
  lead: Pick<LeadBandeja, 'id' | 'nombre' | 'vendedor_id' | 'sector' | 'ultimo_mensaje_en'>;
  tramo: number;
  dias: number;
}

/** Agrupa los leads asignados sin contacto (1 semana a 18 meses), excluyendo los ya ganados/adjudicados. */
export async function calcularSeguimiento(filtros: { vendedorId?: number; sucursales?: number[] | null }) {
  const supabase = await crearClienteServidor();
  const limite = new Date(Date.now() - 7 * 86400000).toISOString();
  const [data, etapas] = await Promise.all([
    todasLasFilas<PendienteSeguimiento['lead'] & { etapa_id: number | null }>(() => {
      let query = supabase.from('bandeja').select('id, nombre, vendedor_id, sector, etapa_id, ultimo_mensaje_en, sucursal_id')
        .not('vendedor_id', 'is', null).lt('ultimo_mensaje_en', limite).not('estado', 'in', '(no_contactar,cerrado)');
      if (filtros.vendedorId) query = query.eq('vendedor_id', filtros.vendedorId);
      if (filtros.sucursales) query = query.in('sucursal_id', filtros.sucursales);
      return query.order('ultimo_mensaje_en').order('id');
    }),
    listarEtapas(),
  ]);

  const conteos = TRAMOS_SEGUIMIENTO.map(() => 0);
  const pendientes: PendienteSeguimiento[] = [];
  for (const lead of data) {
    const final = ordenFinal(etapas, lead.sector);
    if (final && ordenEtapa(etapas, lead.etapa_id) >= final) continue;
    const dias = diasDesde(lead.ultimo_mensaje_en);
    let tramo = -1;
    TRAMOS_SEGUIMIENTO.forEach((t, i) => { if (dias >= t.dias) tramo = i; });
    if (tramo < 0) continue;
    conteos[tramo]++;
    pendientes.push({ lead, tramo, dias });
  }
  pendientes.sort((a, b) => b.dias - a.dias);
  return { conteos, pendientes };
}

// ---------- Panel general ----------

export interface DatosPanel {
  leads: LeadPanel[];
  agendas: Agenda[];
  ventas: Venta[];
  etapas: EtapaPipeline[];
}

/**
 * Leads del Panel general. Lo que ve cada uno lo define RLS (admin: todo; supervisor: sus sucursales; vendedor: lo suyo).
 * El período filtra los leads abiertos por fecha de ingreso, los cerrados por fecha de cierre y las ventas por fecha de venta.
 */
export async function cargarPanel(filtros: {
  rango: { desde: string; hasta: string } | null;
  vendedorId: number | null;
  /** Para las ventas, que todos pueden leer: null = todas (admin). */
  sucursales: number[] | null;
  yoId: number;
  soloPropias: boolean;
}): Promise<DatosPanel> {
  const supabase = await crearClienteServidor();
  const desde = filtros.rango && instanteLocal(filtros.rango.desde, '00:00');
  const hasta = filtros.rango && instanteLocal(filtros.rango.hasta, '00:00');

  const rango = filtros.rango;
  const abiertos = todasLasFilas<LeadPanel>(() => {
    let q = supabase.from('bandeja').select(COLUMNAS_LEAD_PANEL).neq('estado', 'cerrado');
    if (desde && hasta) q = q.gte('creado_en', desde).lt('creado_en', hasta);
    if (filtros.vendedorId) q = q.eq('vendedor_id', filtros.vendedorId);
    return q.order('ultimo_mensaje_en', { ascending: false }).order('id', { ascending: false });
  });
  const cerrados = todasLasFilas<LeadPanel>(() => {
    let q = supabase.from('bandeja').select(COLUMNAS_LEAD_PANEL).eq('estado', 'cerrado');
    if (desde && hasta) q = q.gte('cerrado_en', desde).lt('cerrado_en', hasta);
    if (filtros.vendedorId) q = q.eq('vendedor_id', filtros.vendedorId);
    return q.order('cerrado_en', { ascending: false }).order('id', { ascending: false });
  });
  const ventas = todasLasFilas<Venta>(() => {
    let q = supabase.from('ventas').select('*');
    if (rango) q = q.gte('fecha', rango.desde).lt('fecha', rango.hasta);
    if (filtros.vendedorId) q = q.eq('vendedor_id', filtros.vendedorId);
    else if (filtros.soloPropias) q = q.eq('vendedor_id', filtros.yoId);
    else if (filtros.sucursales) q = q.or(`vendedor_id.eq.${filtros.yoId},sucursal_id.in.(${filtros.sucursales.join(',') || 0})`);
    return q.order('fecha', { ascending: false }).order('id', { ascending: false });
  });
  // Agendamientos vigentes de los últimos 6 meses en adelante (los más viejos ya cuentan como "sin respuesta").
  // El test drive cuenta recién cuando está aprobado; las llamadas y visitas, mientras no se hayan hecho ni cancelado.
  const desdeAgendas = new Date(msHaceDias(180)).toISOString();
  const agendas = todasLasFilas<Agenda>(() => supabase.from('turnos').select('id, tipo, lead_id, fecha_hora, estado, vehiculo, vendedor_id')
    .not('lead_id', 'is', null).or('and(tipo.eq.test_drive,estado.eq.aprobado),and(tipo.neq.test_drive,estado.eq.pendiente)').gte('fecha_hora', desdeAgendas).order('fecha_hora').order('id'));

  const [a, c, v, t, etapas] = await Promise.all([abiertos, cerrados, ventas, agendas, listarEtapas()]);
  return { leads: [...a, ...c], agendas: t, ventas: v, etapas };
}

// ---------- Perfil del cliente ----------

export interface PerfilCliente {
  lead: LeadBandeja;
  primerMensaje: Mensaje | null;
  notas: Nota[];
  turnos: Turno[];
  reagendamientos: Reagendamiento[];
  historial: EntradaHistorial[];
  venta: Venta | null;
  etiquetas: Etiqueta[];
}

/** Todo lo del perfil de un cliente en paralelo. Si el lead no es visible para el usuario (RLS), devuelve null. */
export async function perfilCliente(id: number): Promise<PerfilCliente | null> {
  const supabase = await crearClienteServidor();
  const [{ data: lead }, primero, notas, turnos, reagendamientos, historial, venta, etiquetas] = await Promise.all([
    supabase.from('bandeja').select('*').eq('id', id).maybeSingle<LeadBandeja>(),
    supabase.from('mensajes').select('*').eq('lead_id', id).order('creado_en').order('id').limit(1).maybeSingle(),
    supabase.from('notas').select('*').eq('lead_id', id).order('creado_en', { ascending: false }),
    supabase.from('turnos').select('*').eq('lead_id', id).order('fecha_hora', { ascending: false }),
    supabase.from('reagendamientos').select('*').eq('lead_id', id).order('creado_en', { ascending: false }),
    supabase.from('lead_historial').select('*').eq('lead_id', id).order('creado_en', { ascending: false }).limit(50),
    supabase.from('ventas').select('*').eq('lead_id', id).limit(1).maybeSingle(),
    supabase.from('lead_etiquetas').select('etiquetas(*)').eq('lead_id', id).order('creado_en'),
  ]);
  if (!lead) return null;
  return {
    lead,
    primerMensaje: (primero.data ?? null) as Mensaje | null,
    notas: (notas.data ?? []) as Nota[],
    turnos: (turnos.data ?? []) as Turno[],
    reagendamientos: (reagendamientos.data ?? []) as Reagendamiento[],
    historial: (historial.data ?? []) as EntradaHistorial[],
    venta: (venta.data ?? null) as Venta | null,
    etiquetas: ((etiquetas.data ?? []) as unknown as { etiquetas: Etiqueta | null }[]).map((f) => f.etiquetas).filter((e): e is Etiqueta => !!e),
  };
}
