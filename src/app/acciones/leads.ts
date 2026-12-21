'use server';

import { refresh } from 'next/cache';
import { contexto, error, ok, texto } from '@/lib/acciones';
import { CANALES_MANUALES, COLORES_ETIQUETA, ETIQUETA_CANAL, FORMAS_PAGO, MOTIVOS_CIERRE, PLANTILLA_LIBRE, PLANTILLA_SEGUIMIENTO, SECTORES_VENTA, WEBHOOK_ENVIO_N8N, dentroDeVentanaWhatsapp, etiquetaMotivoCierre, limpiarVariable, tipoAdjunto } from '@/lib/constantes';
import { crearClienteAdmin } from '@/lib/supabase/server';
import type { Canal, EtapaPipeline, Lead, MotivoCierre, Prioridad, Resultado, Sector } from '@/lib/tipos';

type Supabase = Awaited<ReturnType<typeof contexto>>['supabase'];

async function etapasDelSector(supabase: Supabase, sector: Sector | null): Promise<EtapaPipeline[]> {
  if (!sector) return [];
  const { data } = await supabase.from('etapas_pipeline').select('*').eq('sector', sector).order('orden');
  return (data ?? []) as EtapaPipeline[];
}

type DatosEnvio = { canal: Canal; telefono: string | null; ultima_interaccion: string | null; sector: Sector | null; etapa_id: number | null; estado: Lead['estado'] };

/** Guarda un mensaje del vendedor como pendiente y le avisa a n8n para que lo mande a WhatsApp en el momento. */
async function guardarYEnviar(supabase: Supabase, usuarioId: number, leadId: number, datos: DatosEnvio, tipo: 'texto' | 'plantilla' | 'imagen' | 'documento', contenido: string | null, mediaUrl: string | null = null, plantilla: { nombre: string; variables: string[] } | null = null): Promise<Resultado> {
  // La base también lo controla: a un chat cerrado no se le escribe hasta reabrirlo.
  if (datos.estado === 'cerrado') return error('El chat está cerrado. Reabrilo para volver a escribirle al cliente.');
  const { data: mensaje, error: e } = await supabase.from('mensajes').insert({
    lead_id: leadId,
    direccion: 'saliente',
    autor_tipo: 'vendedor',
    autor_usuario_id: usuarioId,
    tipo,
    contenido,
    media_url: mediaUrl,
    plantilla: plantilla?.nombre ?? null,
    plantilla_variables: plantilla?.variables ?? null,
    estado_envio: 'pendiente',
  }).select('id').single<{ id: number }>();
  if (e || !mensaje) return error(e ?? 'No se pudo guardar el mensaje.');

  // Si el aviso no llega (n8n caído o lento), n8n igual revisa los pendientes cada 5 minutos.
  await fetch(WEBHOOK_ENVIO_N8N, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ mensaje_id: mensaje.id }),
    signal: AbortSignal.timeout(5000),
  }).catch(() => undefined);

  // La primera respuesta pasa el lead de "Nuevo" a "Contactado".
  const etapas = await etapasDelSector(supabase, datos.sector);
  const actual = etapas.find((x) => x.id === datos.etapa_id)?.orden ?? 1;
  const contactado = etapas.find((x) => x.orden === 2);
  if (actual <= 1 && contactado) await supabase.from('leads').update({ etapa_id: contactado.id }).eq('id', leadId);
  refresh();
  return ok();
}

async function datosEnvio(supabase: Supabase, leadId: number) {
  const { data } = await supabase.from('bandeja').select('canal, telefono, ultima_interaccion, sector, etapa_id, estado').eq('id', leadId).maybeSingle<DatosEnvio>();
  return data;
}

/**
 * Mensaje escrito por el vendedor. Se envía por WhatsApp (lo manda n8n). Al guardarse, el trigger pasa el
 * lead a modo 'humano' (el bot deja de responder). WhatsApp solo acepta texto libre dentro de las 24 horas
 * del último mensaje del cliente; después hay que usar la plantilla de seguimiento.
 */
export async function enviarMensaje(leadId: number, cuerpo: string): Promise<Resultado> {
  const contenido = cuerpo.trim();
  if (!contenido) return error('Escribí un mensaje.');
  const { supabase, usuario } = await contexto();
  const datos = await datosEnvio(supabase, leadId);
  if (!datos) return error('No se encontró el lead.');
  if (datos.canal !== 'whatsapp') {
    return error(`Este cliente no escribió por WhatsApp (${ETIQUETA_CANAL[datos.canal] ?? datos.canal}). Por WhatsApp solo se le puede mandar la plantilla de seguimiento.`);
  }
  if (!dentroDeVentanaWhatsapp(datos.ultima_interaccion)) {
    return error('Pasaron más de 24 horas desde el último mensaje del cliente. WhatsApp solo deja escribirle con la plantilla de seguimiento.');
  }
  return guardarYEnviar(supabase, usuario.id, leadId, datos, 'texto', contenido);
}

/**
 * Archivo adjunto (foto o documento) que el navegador ya subió a crm/<lead>/ en la carpeta "mensajes".
 * Igual que el texto, solo dentro de las 24 horas del último mensaje del cliente. El texto opcional va como pie.
 */
export async function enviarArchivo(leadId: number, ruta: string, mime: string, pie: string): Promise<Resultado> {
  const tipo = tipoAdjunto(mime);
  if (!tipo) return error('Ese tipo de archivo no se puede mandar por WhatsApp. Usá una foto (JPG o PNG) o un documento (PDF, Word, Excel).');
  if (!ruta.startsWith(`crm/${leadId}/`)) return error('El archivo no corresponde a esta conversación.');
  const { supabase, usuario } = await contexto();
  const datos = await datosEnvio(supabase, leadId);
  if (!datos) return error('No se encontró el lead.');
  if (datos.canal !== 'whatsapp' || !dentroDeVentanaWhatsapp(datos.ultima_interaccion)) {
    return error('Por WhatsApp solo se pueden mandar archivos dentro de las 24 horas del último mensaje del cliente.');
  }
  return guardarYEnviar(supabase, usuario.id, leadId, datos, tipo, pie.trim() || null, ruta);
}

/** Plantilla de seguimiento aprobada en Meta: se puede mandar en cualquier momento a un cliente con celular. */
export async function usarPlantilla(leadId: number): Promise<Resultado> {
  const { supabase, usuario } = await contexto();
  const datos = await datosEnvio(supabase, leadId);
  if (!datos) return error('No se encontró el lead.');
  if (!datos.telefono) return error('Este cliente no tiene un celular cargado. Agregalo en sus datos para poder mandarle la plantilla.');
  const r = await guardarYEnviar(supabase, usuario.id, leadId, datos, 'plantilla', PLANTILLA_SEGUIMIENTO);
  return r.ok ? ok('Plantilla enviada.') : r;
}

/**
 * Plantilla "Mensaje libre" aprobada en Meta: el nombre del cliente y el mensaje del vendedor van como variables.
 * Igual que la de seguimiento, se puede mandar en cualquier momento a un cliente con celular.
 */
export async function usarPlantillaLibre(leadId: number, nombre: string, mensaje: string): Promise<Resultado> {
  const n = limpiarVariable(nombre);
  const m = limpiarVariable(mensaje);
  if (!n) return error('Escribí el nombre del cliente.');
  if (!m) return error('Escribí el mensaje.');
  if (n.length > PLANTILLA_LIBRE.maxNombre) return error(`El nombre puede tener hasta ${PLANTILLA_LIBRE.maxNombre} letras.`);
  if (m.length > PLANTILLA_LIBRE.maxMensaje) return error(`El mensaje puede tener hasta ${PLANTILLA_LIBRE.maxMensaje} letras.`);
  const { supabase, usuario } = await contexto();
  const datos = await datosEnvio(supabase, leadId);
  if (!datos) return error('No se encontró el lead.');
  if (!datos.telefono) return error('Este cliente no tiene un celular cargado. Agregalo en sus datos para poder mandarle la plantilla.');
  // El texto que se ve en el chat lo vuelve a armar la base con las mismas variables (Parte 26).
  const r = await guardarYEnviar(supabase, usuario.id, leadId, datos, 'plantilla', PLANTILLA_LIBRE.texto(n, m), null,
    { nombre: PLANTILLA_LIBRE.nombreMeta, variables: [n, m] });
  return r.ok ? ok('Plantilla enviada.') : r;
}

/**
 * Marca la conversación como leída sin refrescar la vista (la lista se reordena en la próxima navegación).
 * "Leído" es del responsable: solo lo marca el vendedor asignado. Si un administrador o supervisor abre el chat
 * de un vendedor, al vendedor le sigue apareciendo como no leído. Sin vendedor asignado, lo marca quien lo abre.
 */
export async function marcarLeido(leadId: number): Promise<void> {
  const { supabase, usuario } = await contexto();
  await supabase.from('leads').update({ leido: true }).eq('id', leadId).eq('leido', false)
    .or(`vendedor_id.eq.${usuario.id},vendedor_id.is.null`);
}

export async function agregarNota(leadId: number, cuerpo: string): Promise<Resultado> {
  const contenido = cuerpo.trim();
  if (!contenido) return error('La nota está vacía.');
  const { supabase, usuario } = await contexto();
  const { error: e } = await supabase.from('notas').insert({ lead_id: leadId, usuario_id: usuario.id, texto: contenido });
  if (e) return error(e);
  refresh();
  return ok();
}

/** Agrega una etiqueta al lead. Las etiquetas son un catálogo: solo el admin puede crear una nueva. */
export async function agregarEtiqueta(leadId: number, nombre: string): Promise<Resultado> {
  const n = nombre.trim();
  if (!n) return error('La etiqueta está vacía.');
  const { supabase, esAdmin } = await contexto();
  let { data: etiqueta } = await supabase.from('etiquetas').select('id').ilike('nombre', n.replace(/[%_\\]/g, '\\$&')).maybeSingle();
  if (!etiqueta) {
    if (!esAdmin) return error('Esa etiqueta no existe. Elegí una de la lista o pedile a un administrador que la cree.');
    // Cada etiqueta nueva toma el color de la paleta que menos se usa.
    const { data: usadas } = await supabase.from('etiquetas').select('color');
    const usos = (c: string) => (usadas ?? []).filter((u) => u.color?.toLowerCase() === c.toLowerCase()).length;
    const color = [...COLORES_ETIQUETA].sort((a, b) => usos(a) - usos(b))[0];
    const { data, error: e } = await supabase.from('etiquetas').insert({ nombre: n, color }).select('id').single();
    if (e) return error(e);
    etiqueta = data;
  }
  const { error: e } = await supabase.from('lead_etiquetas').upsert({ lead_id: leadId, etiqueta_id: etiqueta.id }, { onConflict: 'lead_id,etiqueta_id', ignoreDuplicates: true });
  if (e) return error(e);
  refresh();
  return ok();
}

/** Agrega al lead varias etiquetas ya existentes (las que se marcaron en la lista y se confirmaron). */
export async function agregarEtiquetas(leadId: number, etiquetaIds: number[]): Promise<Resultado> {
  const ids = [...new Set(etiquetaIds.filter((id) => Number.isInteger(id) && id > 0))];
  if (!ids.length) return error('Elegí al menos una etiqueta.');
  const { supabase } = await contexto();
  const { error: e } = await supabase.from('lead_etiquetas').upsert(ids.map((id) => ({ lead_id: leadId, etiqueta_id: id })), { onConflict: 'lead_id,etiqueta_id', ignoreDuplicates: true });
  if (e) return error(e);
  refresh();
  return ok();
}

export async function quitarEtiqueta(leadId: number, etiquetaId: number): Promise<Resultado> {
  const { supabase } = await contexto();
  const { error: e } = await supabase.from('lead_etiquetas').delete().eq('lead_id', leadId).eq('etiqueta_id', etiquetaId);
  if (e) return error(e);
  refresh();
  return ok();
}

const formaPago = (v: string) => (FORMAS_PAGO.some((f) => f.valor === v) ? v : null);
const prioridad = (v: string): Prioridad => (v === 'alta' || v === 'baja' ? v : 'media');

export async function actualizarDatosLead(leadId: number, fd: FormData): Promise<Resultado> {
  const { supabase } = await contexto();
  const { error: e } = await supabase.from('leads').update({
    nombre_cliente: texto(fd, 'nombre_cliente') || null,
    vehiculo_interes: texto(fd, 'vehiculo_interes') || null,
    forma_pago: formaPago(texto(fd, 'forma_pago')),
    monto_capital: texto(fd, 'monto_capital') || null,
    prioridad: prioridad(texto(fd, 'prioridad')),
  }).eq('id', leadId);
  if (e) return error(e);
  refresh();
  return ok();
}

const opcion = (v: string, validos: string[]) => (validos.includes(v) ? v : null);
const siNo = (v: string) => (v === 'si' ? true : v === 'no' ? false : null);

/** Datos del perfil del cliente. Todos son opcionales: lo que queda vacío se guarda vacío. */
export async function actualizarPerfilCliente(leadId: number, fd: FormData): Promise<Resultado> {
  const { supabase } = await contexto();
  const email = texto(fd, 'email');
  if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return error('El email no parece válido.');
  const { error: e } = await supabase.from('leads').update({
    nombre_cliente: texto(fd, 'nombre_cliente') || null,
    email: email || null,
    localidad: texto(fd, 'localidad') || null,
    vehiculo_interes: texto(fd, 'vehiculo_interes') || null,
    tipo: opcion(texto(fd, 'tipo'), ['0km', 'usado', 'promocion']),
    forma_pago: formaPago(texto(fd, 'forma_pago')),
    monto_capital: texto(fd, 'monto_capital') || null,
    entrega_vehiculo: siNo(texto(fd, 'entrega_vehiculo')),
    usado_descripcion: texto(fd, 'usado_descripcion') || null,
    uso: opcion(texto(fd, 'uso'), ['familiar', 'laboral', 'comercial']),
    urgencia: texto(fd, 'urgencia') || null,
    clasificacion: opcion(texto(fd, 'clasificacion'), ['frio', 'tibio', 'caliente']),
    prioridad: prioridad(texto(fd, 'prioridad')),
    preferencias: texto(fd, 'preferencias') || null,
  }).eq('id', leadId);
  if (e) return error(e);
  refresh();
  return ok('Datos guardados.');
}

/**
 * Cambia la etapa del pipeline (orden 1..N del sector del lead). Al llegar a la última etapa se
 * registra la venta automáticamente; si se desmarca, se elimina la venta generada desde el lead.
 * Lo hace la base en una sola operación: si la venta no se puede crear o borrar, la etapa no cambia.
 */
export async function cambiarEtapa(leadId: number, orden: number): Promise<Resultado> {
  const { supabase } = await contexto();
  const { data, error: e } = await supabase.rpc('cambiar_etapa_lead', { p_lead_id: leadId, p_orden: orden });
  if (e) return error(e);
  refresh();
  return ok(data === 'venta' ? 'Venta registrada.' : undefined);
}

/**
 * Asigna o reasigna un lead a mano (admin o supervisor). Lo hace la base en una sola operación (reasignar_lead):
 * valida que el destino esté activo y, para el supervisor, que sea de sus sucursales; registra asignación e historial.
 */
export async function reasignarLead(leadId: number, vendedorId: number): Promise<Resultado> {
  const { supabase, esGestion } = await contexto();
  if (!esGestion) return error('No tenés permisos para reasignar conversaciones.');
  const { data: destino, error: e } = await supabase.rpc('reasignar_lead', { p_lead_id: leadId, p_vendedor_id: vendedorId });
  if (e) return error(e);
  refresh();
  return ok(`Conversación asignada a ${destino}.`);
}

/**
 * Lo que dijo el cliente al cargarlo a mano (por teléfono, en persona…) se guarda como nota interna: no es un
 * mensaje que haya llegado por WhatsApp, así que no abre la ventana de 24 horas ni cuenta como mensaje del cliente.
 */
async function guardarPrimerMensaje(admin: ReturnType<typeof crearClienteAdmin>, leadId: number, usuarioId: number, fd: FormData) {
  const primerMensaje = texto(fd, 'mensaje');
  if (primerMensaje) await admin.from('notas').insert({ lead_id: leadId, usuario_id: usuarioId, texto: `Primer mensaje del cliente: ${primerMensaje}` });
}

/**
 * Alta manual de un cliente que ya tenía un chat cerrado: se reabre ese chat con los datos nuevos, en lugar de crear
 * otro lead para la misma persona (así el bot y el CRM siguen usando una sola conversación por cliente).
 */
async function reabrirCargado(leadId: number, fd: FormData, d: { usuario: { id: number; nombre: string }; vendedorId: number | null; sucursalId: number; sector: Sector; nombre: string }): Promise<Resultado> {
  const admin = crearClienteAdmin();
  const ahora = new Date().toISOString();
  const { data: anterior } = await admin.from('leads').select('vendedor_id, sector').eq('id', leadId).single<{ vendedor_id: number | null; sector: Sector | null }>();
  const { data: reabierto, error: e } = await admin.from('leads').update({
    estado: d.vendedorId ? 'derivado' : 'asignacion_manual',
    modo: 'humano',
    vendedor_id: d.vendedorId,
    derivado_en: d.vendedorId ? ahora : null,
    sucursal_id: d.sucursalId,
    sector: d.sector,
    // Las etapas son de cada sector: si cambia el sector, el pipeline empieza de nuevo.
    ...(anterior?.sector !== d.sector ? { etapa_id: null } : {}),
    nombre_cliente: d.nombre,
    ...(texto(fd, 'vehiculo_interes') ? { vehiculo_interes: texto(fd, 'vehiculo_interes') } : {}),
    ...(formaPago(texto(fd, 'forma_pago')) ? { forma_pago: formaPago(texto(fd, 'forma_pago')) } : {}),
    ...(texto(fd, 'monto_capital') ? { monto_capital: texto(fd, 'monto_capital') } : {}),
    leido: true,
  }).eq('id', leadId).eq('estado', 'cerrado').select('id');
  if (e) return error(e);
  if (!reabierto?.length) return error(`Ese cliente ya tiene una conversación abierta (lead N.º ${leadId}).`);

  if (d.vendedorId && d.vendedorId !== anterior?.vendedor_id) {
    await admin.from('asignaciones').insert({ lead_id: leadId, vendedor_id: d.vendedorId, motivo: 'manual', asignado_por: d.usuario.id });
  }
  await admin.from('lead_historial').insert({ lead_id: leadId, tipo: 'asignacion', descripcion: `Chat reabierto: lo volvió a cargar a mano ${d.usuario.nombre}`, usuario_id: d.usuario.id });
  await guardarPrimerMensaje(admin, leadId, d.usuario.id, fd);
  refresh();
  return ok(String(leadId));
}

/**
 * Alta manual de un lead (llamado, visita, etc.). Crea el contacto y el lead desde el servidor,
 * después de validar los permisos (los leads normalmente los crea n8n). Queda en modo 'humano'.
 */
export async function crearLead(fd: FormData): Promise<Resultado> {
  const { usuario, misSucursales, esAdmin, esGestion } = await contexto();
  const nombre = texto(fd, 'nombre');
  if (!nombre) return error('Ingresá el nombre del lead.');
  const canal = (CANALES_MANUALES.includes(texto(fd, 'canal') as Canal) ? texto(fd, 'canal') : 'telefono') as Canal;
  const sector = (SECTORES_VENTA.includes(texto(fd, 'sector') as Sector) ? texto(fd, 'sector') : usuario.sector ?? 'convencional') as Sector;
  const telefono = texto(fd, 'telefono');
  const digitos = telefono.replace(/\D/g, '');

  const sucursalId = esGestion ? Number(texto(fd, 'sucursal_id')) || null : usuario.sucursal_id;
  if (!sucursalId) return error('Elegí una sucursal.');
  if (!esAdmin && !misSucursales.includes(sucursalId)) return error('No podés cargar leads en esa sucursal.');
  const vendedorId = esGestion ? Number(texto(fd, 'vendedor_id')) || null : usuario.id;

  const admin = crearClienteAdmin();
  if (vendedorId && esGestion) {
    const { data: v } = await admin.from('usuarios').select('sucursal_id, activo').eq('id', vendedorId).single();
    if (!v?.activo || (!esAdmin && !misSucursales.includes(v.sucursal_id))) return error('No podés asignarle leads a ese vendedor.');
  }

  // El contacto se identifica por canal + id en ese canal. Sin teléfono se genera un id propio del CRM.
  const canalId = digitos || `crm-${Date.now()}`;
  const { data: existente } = await admin.from('contactos').select('id').eq('canal', canal).eq('canal_id', canalId).maybeSingle();

  // ¿Ya está este cliente en el CRM? Se busca por teléfono en todos sus contactos (WhatsApp, teléfono, presencial…),
  // aunque el número esté escrito de otra forma (con 0, 15, +54 9…), y además por el mismo contacto exacto.
  type Previo = { lead_id: number; contacto_id: number; estado: string; creado_en: string };
  const previos: Previo[] = [];
  if (digitos.length >= 8) {
    const { data, error: ep } = await admin.rpc('leads_por_telefono', { p_telefono: telefono });
    if (ep) return error(ep);
    previos.push(...((data ?? []) as Previo[]));
  }
  if (existente) {
    const { data } = await admin.from('leads').select('lead_id:id, contacto_id, estado, creado_en').eq('contacto_id', existente.id);
    previos.push(...((data ?? []) as Previo[]).filter((p) => !previos.some((x) => x.lead_id === p.lead_id)));
  }
  previos.sort((a, b) => b.creado_en.localeCompare(a.creado_en) || b.lead_id - a.lead_id);
  const abierto = previos.find((p) => p.estado !== 'cerrado');
  if (abierto) return error(`Ya existe una conversación abierta con ese cliente (lead N.º ${abierto.lead_id}).`);
  // Si solo tiene chats cerrados, se reabre el último (con su historial) en lugar de crear otro lead para la misma persona.
  if (previos.length) return reabrirCargado(previos[0].lead_id, fd, { usuario, vendedorId, sucursalId, sector, nombre });

  let contactoId = existente?.id as number | undefined;
  if (!contactoId) {
    const { data: c, error: ec } = await admin.from('contactos')
      .insert({ canal, canal_id: canalId, nombre_perfil: nombre, telefono: telefono || null }).select('id').single();
    if (ec || !c) return error(ec ?? 'No se pudo crear el contacto.');
    contactoId = c.id;
  }

  const ahora = new Date().toISOString();
  const { data: lead, error: e } = await admin.from('leads').insert({
    contacto_id: contactoId,
    modo: 'humano',
    estado: vendedorId ? 'derivado' : 'asignacion_manual',
    nombre_cliente: nombre,
    sucursal_id: sucursalId,
    sector,
    vendedor_id: vendedorId,
    derivado_en: vendedorId ? ahora : null,
    vehiculo_interes: texto(fd, 'vehiculo_interes') || null,
    forma_pago: formaPago(texto(fd, 'forma_pago')),
    monto_capital: texto(fd, 'monto_capital') || null,
    leido: true,
  }).select('id').single();
  if (e || !lead) return error(e ?? 'No se pudo crear el lead.');

  if (vendedorId) await admin.from('asignaciones').insert({ lead_id: lead.id, vendedor_id: vendedorId, motivo: 'manual', asignado_por: usuario.id });
  await admin.from('lead_historial').insert({ lead_id: lead.id, tipo: 'asignacion', descripcion: `Lead cargado a mano por ${usuario.nombre}`, usuario_id: usuario.id });

  await guardarPrimerMensaje(admin, lead.id, usuario.id, fd);
  refresh();
  return ok(String(lead.id));
}

/**
 * Cierra el chat con un motivo obligatorio: deja de verse en la bandeja y pasa al bloque "Cerrados" del Panel general.
 * El motivo "otros" (con texto) es solo para administradores; la base lo vuelve a controlar.
 */
export async function cerrarLead(leadId: number, motivo: string, detalle: string): Promise<Resultado> {
  const { supabase, usuario, esAdmin } = await contexto();
  const elegido = MOTIVOS_CIERRE.find((m) => m.valor === motivo);
  if (!elegido) return error('Elegí un motivo de cierre.');
  if (elegido.soloAdmin && !esAdmin) return error('Solo un administrador puede cerrar con el motivo "Otros".');
  const texto = detalle.trim();
  if (elegido.valor === 'otros' && !texto) return error('Escribí el motivo del cierre.');

  const { data, error: e } = await supabase.from('leads').update({
    estado: 'cerrado',
    motivo_cierre: elegido.valor,
    detalle_cierre: elegido.valor === 'otros' ? texto : null,
    cerrado_en: new Date().toISOString(),
    cerrado_por: usuario.id,
  }).eq('id', leadId).neq('estado', 'cerrado').select('id');
  if (e) return error(e);
  if (!data?.length) return error('Este chat ya estaba cerrado o no tenés permiso para cerrarlo.');

  await supabase.from('lead_historial').insert({
    lead_id: leadId,
    tipo: 'sistema',
    descripcion: `Chat cerrado por ${usuario.nombre}: ${etiquetaMotivoCierre(elegido.valor as MotivoCierre)}${elegido.valor === 'otros' ? ` (${texto})` : ''}`,
    usuario_id: usuario.id,
  });
  refresh();
  return ok('Chat cerrado.');
}

/** Reabre un chat cerrado (admin o supervisor): vuelve a la bandeja y la base borra los datos del cierre. */
export async function reabrirLead(leadId: number): Promise<Resultado> {
  const { supabase, usuario, esGestion } = await contexto();
  if (!esGestion) return error('Solo un administrador o supervisor puede reabrir un chat.');
  const { data: lead } = await supabase.from('leads').select('vendedor_id').eq('id', leadId).maybeSingle<Pick<Lead, 'vendedor_id'>>();
  if (!lead) return error('No se encontró el lead.');
  // Si su vendedor fue dado de baja, vuelve sin asignar (igual que cuando el cliente escribe y se reabre solo).
  const { data: vendedor } = lead.vendedor_id
    ? await crearClienteAdmin().from('usuarios').select('nombre, activo').eq('id', lead.vendedor_id).maybeSingle<{ nombre: string; activo: boolean }>()
    : { data: null };
  const sigue = !!vendedor?.activo;
  const { data, error: e } = await supabase.from('leads').update({ estado: sigue ? 'derivado' : 'asignacion_manual', ...(sigue ? {} : { vendedor_id: null }) })
    .eq('id', leadId).eq('estado', 'cerrado').select('id');
  if (e) return error(e);
  if (!data?.length) return error('Este chat no está cerrado o no tenés permiso para reabrirlo.');
  const detalle = sigue ? '' : vendedor ? `. Su vendedor (${vendedor.nombre}) está dado de baja: queda para asignación manual` : '';
  await supabase.from('lead_historial').insert({ lead_id: leadId, tipo: 'sistema', descripcion: `Chat reabierto por ${usuario.nombre}${detalle}`, usuario_id: usuario.id });
  refresh();
  return ok('Chat reabierto.');
}
