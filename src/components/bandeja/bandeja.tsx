'use client';

import Link from 'next/link';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { useEffect, useMemo, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { agregarNota, enviarArchivo, enviarMensaje, marcarLeido, reabrirLead, usarPlantilla, usarPlantillaLibre } from '@/app/acciones/leads';
import { ADJUNTOS, ETIQUETA_CANAL, colorEtiqueta, ETIQUETA_ESTADO_LEAD, dentroDeVentanaWhatsapp, etiquetaMotivoCierre, etiquetaSector, limpiarVariable, PLANTILLA_LIBRE, PLANTILLA_SEGUIMIENTO, tipoAdjunto, URL_COTIZADOR } from '@/lib/constantes';
import type { DetalleLead } from '@/lib/datos';
import { fechaCorta, horaBandeja, horaLocal } from '@/lib/fechas';
import { crearClienteNavegador } from '@/lib/supabase/client';
import type { EntradaHistorial, EtapaPipeline, Etiqueta, HorarioSector, LeadEnLista, Mensaje, Nota, Resultado, Sucursal, Usuario, Miembro } from '@/lib/tipos';
import { Iconos } from '../iconos';
import { FormCerrarLead } from '../cerrar-lead';
import { Avatar, Toast, useAccion } from '../ui';
import { FormNuevoLead } from './form-nuevo-lead';
import { PanelDetalle } from './panel-detalle';
import { useBandejaEnVivo } from './en-vivo';
import { esDesatendido, esSinAsignar, etiquetaDesdeUrl, minutosSinRespuesta, pasaEtiqueta, pasaFiltro, type FiltroBandeja } from './filtros-bandeja';

export interface PropsBandeja {
  modo: 'vendedor' | 'gestion';
  leads: LeadEnLista[];
  filtro: FiltroBandeja;
  seleccionado: DetalleLead | null;
  usuarios: Miembro[];
  sucursales: Sucursal[];
  modelos: string[];
  etapas: EtapaPipeline[];
  etiquetas: Etiqueta[];
  /** Horario de atención de cada sector en cada sucursal (para la pestaña Desatendidos). */
  horarios: HorarioSector[];
  yo: Usuario;
  misSucursales: number[];
  /** Gestión: selector de vendedor, que se muestra junto al filtro de etiquetas. */
  filtroVendedor?: React.ReactNode;
}

/** Vista previa del último mensaje: "Vos:" si lo escribió uno mismo; el nombre del vendedor si fue otro. */
const snippet = (l: LeadEnLista, yoId: number, porId: Map<number, Miembro>) => {
  const vendedor = l.ultimo_autor_usuario_id === yoId ? 'Vos' : (l.ultimo_autor_usuario_id && porId.get(l.ultimo_autor_usuario_id)?.nombre.split(' ')[0]) || 'Vendedor';
  const autor = l.ultimo_autor_tipo === 'vendedor' ? `${vendedor}: ` : l.ultimo_autor_tipo === 'bot' ? 'Bot: ' : '';
  const texto = l.ultimo_texto || (l.ultimo_tipo && l.ultimo_tipo !== 'texto' ? `[${l.ultimo_tipo}]` : null);
  return texto ? `${autor}${texto}` : 'Sin mensajes';
};

const TANDA_LISTA = 200;

/** Hora actual que se actualiza cada 30 segundos: así un chat entra solo a "Desatendidos" al cumplirse el tiempo. */
function useAhora() {
  const [ahora, setAhora] = useState(() => Date.now());
  useEffect(() => {
    const t = setInterval(() => setAhora(Date.now()), 30000);
    return () => clearInterval(t);
  }, []);
  return ahora;
}
const tiempoEspera = (min: number) => (min < 60 ? `${min} min` : min < 1440 ? `${Math.floor(min / 60)} h ${min % 60 ? `${min % 60} min` : ''}`.trim() : `${Math.floor(min / 1440)} d`);

const suscribirStorage = (aviso: () => void) => {
  window.addEventListener('storage', aviso);
  return () => window.removeEventListener('storage', aviso);
};
const leerDetalleOculto = () => {
  try { return localStorage.getItem('bandeja-detalle-oculto') === '1'; } catch { return false; }
};

export function Bandeja(props: PropsBandeja) {
  const { modo, filtro, seleccionado, usuarios, sucursales, etiquetas, horarios, yo } = props;
  const router = useRouter();
  const pathname = usePathname();
  const params = useSearchParams();
  useBandejaEnVivo();
  const [nuevoAbierto, setNuevoAbierto] = useState(false);
  // En pantallas chicas se ve una sola parte por vez: la lista, el chat o los datos del lead.
  const [vista, setVista] = useState<'lista' | 'chat' | 'info'>(params.get('lead') ? 'chat' : 'lista');
  const [cargando, iniciar] = useTransition();
  const [abriendo, setAbriendo] = useState<number | null>(null);

  const porId = useMemo(() => new Map(usuarios.map((u) => [u.id, u])), [usuarios]);
  const sucursalNombre = useMemo(() => new Map(sucursales.map((s) => [s.id, s.nombre])), [sucursales]);
  const etiquetaPorId = useMemo(() => new Map(etiquetas.map((e) => [e.id, e])), [etiquetas]);
  // Con una etiqueta elegida, las pestañas y sus números cuentan solo las conversaciones que la tienen.
  const etiquetaId = etiquetaDesdeUrl(params.get('e'));
  const etiquetaFiltro = etiquetaId ? etiquetaPorId.get(etiquetaId) ?? null : null;
  const leads = props.leads.filter((l) => pasaEtiqueta(l, etiquetaId));
  const noLeidos = leads.filter((l) => !l.leido).length;
  const ahora = useAhora();
  const desatendidos = leads.filter((l) => esDesatendido(l, ahora, horarios)).length;
  const lista = leads.filter((l) => pasaFiltro(l, filtro, yo.id, ahora, horarios));
  // La conversación abierta sigue visible en la lista (por ejemplo, en "No leídos" después de leerla).
  if (seleccionado && !lista.some((l) => l.id === seleccionado.lead.id)) {
    const actual = props.leads.find((l) => l.id === seleccionado.lead.id);
    if (actual) lista.unshift(actual);
  }
  // Se dibujan de a 200 (con muchas conversaciones, dibujarlas todas juntas hace lenta la pantalla).
  // Al cambiar de pestaña, etiqueta o búsqueda se vuelve a empezar desde las primeras.
  const claveLista = `${filtro}|${etiquetaId ?? ''}|${params.get('q') ?? ''}|${params.get('v') ?? ''}`;
  const [mostradas, setMostradas] = useState({ clave: claveLista, cantidad: TANDA_LISTA });
  const cantidadVisible = mostradas.clave === claveLista ? mostradas.cantidad : TANDA_LISTA;
  const visibles = lista.slice(0, cantidadVisible);
  const pestanas: { valor: FiltroBandeja; titulo: string; cantidad: number }[] = modo === 'gestion'
    ? [
        { valor: 'mias', titulo: 'Mías', cantidad: leads.filter((l) => l.vendedor_id === yo.id).length },
        { valor: 'sin', titulo: 'Sin asignar', cantidad: leads.filter(esSinAsignar).length },
        { valor: 'asignadas', titulo: 'Asignadas', cantidad: leads.filter((l) => l.vendedor_id).length },
      ]
    : [
        { valor: 'no', titulo: 'No leídos', cantidad: noLeidos },
        { valor: 'si', titulo: 'Leídos', cantidad: leads.length - noLeidos },
        { valor: 'des', titulo: 'Desatendidos', cantidad: desatendidos },
      ];
  // La primera pestaña es la que se abre sin parámetro en la URL.
  const pestanaInicial = pestanas[0].valor;

  // Los datos del lead se pueden contraer para darle más lugar a la conversación (se recuerda en este navegador).
  // En el servidor se muestra abierto; en el navegador se toma lo último que eligió.
  const guardado = useSyncExternalStore(suscribirStorage, leerDetalleOculto, () => false);
  const [elegido, setElegido] = useState<boolean | null>(null);
  const detalleOculto = elegido ?? guardado;
  const cambiarDetalle = (oculto: boolean) => {
    setElegido(oculto);
    try { localStorage.setItem('bandeja-detalle-oculto', oculto ? '1' : '0'); } catch { /* sin almacenamiento */ }
  };

  const navegar = (cambios: Record<string, string | null>) => {
    const p = new URLSearchParams(params);
    Object.entries(cambios).forEach(([k, v]) => (v === null ? p.delete(k) : p.set(k, v)));
    iniciar(() => router.push(`${pathname}?${p.toString()}`, { scroll: false }));
  };
  const abrir = (id: number) => {
    setAbriendo(id);
    setVista('chat');
    navegar({ lead: String(id) });
  };

  useEffect(() => {
    if (!seleccionado) return;
    if (!seleccionado.lead.leido) marcarLeido(seleccionado.lead.id);
    // Fijar en la URL el lead abierto por defecto: así los refrescos posteriores (enviar, reasignar…) no cambian de conversación.
    if (!params.get('lead')) {
      const p = new URLSearchParams(params);
      p.set('lead', String(seleccionado.lead.id));
      router.replace(`${pathname}?${p.toString()}`, { scroll: false });
    }
  }, [seleccionado, params, pathname, router]);

  const lead = seleccionado?.lead;
  const marcado = cargando && abriendo ? abriendo : lead?.id;

  return (
    <div className={`body-row${detalleOculto ? ' detalle-oculto' : ''}`} data-vista={vista} style={modo === 'gestion' ? { height: '100%' } : undefined}>
      {cargando && <div className="loading-bar" />}
      <div className="inbox">
        {filtro === 'todas' ? (
          <div className="inbox-tabs inbox-tabs-gestion">
            <div className="inbox-tab active">Todas sus conversaciones <span className="detail-tab-badge">{leads.length}</span></div>
          </div>
        ) : (
          <div className={`inbox-tabs${modo === 'gestion' ? ' inbox-tabs-gestion' : ''}`}>
            {pestanas.map((p) => (
              <div key={p.valor} className={`inbox-tab${filtro === p.valor ? ' active' : ''}${p.valor === 'des' && p.cantidad ? ' inbox-tab-alerta' : ''}`} onClick={() => navegar({ f: p.valor === pestanaInicial ? null : p.valor, lead: null })}>
                {modo === 'gestion' ? <>{p.titulo} <span className="detail-tab-badge">{p.cantidad}</span></> : <>{p.titulo} <span>· {p.cantidad}</span></>}
              </div>
            ))}
          </div>
        )}
        <div className="inbox-actions">
          <span className="pipe-filters-note">{lista.length} conversaciones</span>
          <button className="btn-link" onClick={() => setNuevoAbierto(true)}>+ Nuevo lead</button>
        </div>
        <div className="inbox-filtro">
          {props.filtroVendedor}
          <select className="inbox-etiqueta" aria-label="Filtrar por etiqueta" value={etiquetaId ?? ''}
            onChange={(e) => navegar({ e: e.target.value || null, lead: null })}
            style={etiquetaId && etiquetaPorId.get(etiquetaId) ? { background: colorEtiqueta(etiquetaPorId.get(etiquetaId)!), color: '#fff', borderColor: 'transparent' } : undefined}>
            <option value="">Etiqueta: todas</option>
            {etiquetas.map((e) => <option key={e.id} value={e.id}>{e.nombre}</option>)}
          </select>
        </div>
        {modo === 'gestion' && filtro !== 'todas' && (
          // Gestión: las desatendidas van en una franja aparte, debajo de los filtros (las pestañas quedan como estaban).
          <button type="button" className={`inbox-desatendidas${filtro === 'des' ? ' active' : ''}`} aria-pressed={filtro === 'des'}
            onClick={() => navegar({ f: filtro === 'des' ? null : 'des', lead: null })}>
            <span className={`inbox-desatendidas-punto${desatendidos ? ' alerta' : ''}`} />
            Desatendidas <span className="detail-tab-badge">{desatendidos}</span>
            {filtro === 'des' && <span className="inbox-desatendidas-volver">Volver ✕</span>}
          </button>
        )}
        {etiquetaFiltro && (
          // Con una etiqueta elegida se ven solo esas conversaciones: se avisa siempre y se puede quitar con un clic.
          <div className="inbox-filtro-activo" role="status">
            <span>Solo con la etiqueta <b>{etiquetaFiltro.nombre}</b> · {leads.length} de {props.leads.length}</span>
            <button type="button" className="btn-link" onClick={() => navegar({ e: null, lead: null })}>Quitar filtro ✕</button>
          </div>
        )}
        <div className="inbox-list">
          {lista.length ? visibles.map((l) => (
            <div key={l.id} className={`chat-item${l.id === marcado ? ' selected' : ''}`} onClick={() => abrir(l.id)}>
              <Avatar nombre={l.nombre} />
              <div className="chat-meta">
                <div className="chat-top-row">
                  <span className="chat-name">{l.nombre}</span>
                  <span className="chat-time">{horaBandeja(l.ultimo_mensaje_en)}</span>
                </div>
                <div className="chat-snippet">{snippet(l, yo.id, porId)}</div>
                <div className="chat-badges">
                  <span className="chan-tag">{(ETIQUETA_CANAL[l.canal] ?? l.canal).toUpperCase()}</span>
                  <span className={`priority-dot p-${l.prioridad}`} title={`Prioridad ${l.prioridad}`} />
                  {modo === 'gestion' && (
                    <span className="msg-vendor-tag" style={l.vendedor_id ? undefined : { color: 'var(--slate)', fontWeight: 600 }}>
                      {l.vendedor_id ? porId.get(l.vendedor_id)?.nombre ?? '—' : l.modo === 'bot' ? 'Atiende el bot' : 'Esperando vendedor'}
                    </span>
                  )}
                  {l.etiqueta_ids.map((id) => etiquetaPorId.get(id)).filter((e) => !!e).map((e) => (
                    <span key={e.id} className="chat-etiqueta" style={{ background: colorEtiqueta(e) }}>{e.nombre}</span>
                  ))}
                  {filtro === 'des' && (
                    <span className="chat-desatendido">Sin respuesta · {tiempoEspera(minutosSinRespuesta(l, ahora) ?? 0)}</span>
                  )}
                  {!l.leido && l.id !== lead?.id && (
                    <span className="unread-dot" title={modo === 'gestion' && l.vendedor_id && l.vendedor_id !== yo.id ? 'Su vendedor todavía no lo leyó' : 'Sin leer'} />
                  )}
                </div>
              </div>
            </div>
          )) : (
            <div className="empty-slots" style={{ padding: '30px 16px' }}>
              {etiquetaFiltro ? (
                <>
                  Ninguna conversación de esta pestaña tiene la etiqueta «{etiquetaFiltro.nombre}».
                  <button type="button" className="alert-btn" style={{ display: 'block', margin: '12px auto 0' }} onClick={() => navegar({ e: null, lead: null })}>
                    Ver todas las conversaciones
                  </button>
                </>
              ) : filtro === 'des' ? 'No hay conversaciones desatendidas. ¡Bien!' : modo === 'vendedor' ? 'No tenés conversaciones acá.' : 'No hay conversaciones en esta categoría.'}
            </div>
          )}
          {lista.length > visibles.length && (
            <button type="button" className="inbox-mas" onClick={() => setMostradas({ clave: claveLista, cantidad: cantidadVisible + TANDA_LISTA })}>
              Mostrar más conversaciones · quedan {lista.length - visibles.length}
            </button>
          )}
        </div>
      </div>

      {seleccionado && lead ? (
        <>
          <Conversacion key={`conv-${lead.id}`} detalle={seleccionado} modo={modo} yo={props.yo} porId={porId} sucursal={lead.sucursal_id ? sucursalNombre.get(lead.sucursal_id) ?? '—' : '—'}
            onVolver={() => setVista('lista')} onInfo={() => setVista('info')}
            onCerrado={() => { setVista('lista'); navegar({ lead: null }); }} />
          <PanelDetalle key={`panel-${lead.id}`} {...props} detalle={seleccionado} porId={porId} sucursalNombre={sucursalNombre} onVolver={() => setVista('chat')} onContraer={() => cambiarDetalle(true)} />
          <button className="detail-tira" onClick={() => cambiarDetalle(false)} title="Mostrar los datos del lead" aria-label="Mostrar los datos del lead">
            <span aria-hidden>‹</span><span className="detail-tira-texto">Datos del lead</span>
          </button>
        </>
      ) : (
        <div className="conversation">
          <div className="conv-header">
            <div className="conv-header-top"><span className="conv-name">Sin conversaciones</span></div>
            <div className="conv-sub">{modo === 'vendedor' ? 'No tenés conversaciones en esta bandeja todavía.' : 'Elegí una conversación de la lista.'}</div>
          </div>
          <div className="messages" />
        </div>
      )}

      <FormNuevoLead abierto={nuevoAbierto} onCerrar={() => setNuevoAbierto(false)} {...props}
        onCreado={(id) => { setNuevoAbierto(false); setVista('chat'); navegar({ lead: id, f: modo === 'gestion' ? null : 'si' }); }} />
    </div>
  );
}

function Conversacion({ detalle, modo, yo, porId, sucursal, onVolver, onInfo, onCerrado }: {
  detalle: DetalleLead; modo: 'vendedor' | 'gestion'; yo: Usuario; porId: Map<number, Miembro>; sucursal: string;
  onVolver: () => void; onInfo: () => void; onCerrado: () => void;
}) {
  const { lead, mensajes, notas, asignaciones } = detalle;
  // Mensajes, notas internas y asignaciones en una sola línea de tiempo.
  const linea = useMemo(() => [
    ...mensajes.map((m) => ({ clave: `m${m.id}`, cuando: m.creado_en, m, n: null, a: null })),
    ...notas.map((n) => ({ clave: `n${n.id}`, cuando: n.creado_en, m: null, n, a: null })),
    ...asignaciones.map((a) => ({ clave: `a${a.id}`, cuando: a.creado_en, m: null, n: null, a })),
  ].sort((x, y) => x.cuando.localeCompare(y.cuando)), [mensajes, notas, asignaciones]);
  const [modoNota, setModoNota] = useState(false);
  const [textoNota, setTextoNota] = useState('');
  const nota = useAccion();
  const [texto, setTexto] = useState('');
  const [archivo, setArchivo] = useState<File | null>(null);
  const elegirArchivo = useRef<HTMLInputElement>(null);
  const [cerrando, setCerrando] = useState(false);
  const { pendiente, resultado, ejecutar } = useAccion();
  const reabrir = useAccion();
  const plantilla = useAccion();
  const [verPlantilla, setVerPlantilla] = useState(false);
  const cerrado = lead.estado === 'cerrado';
  // WhatsApp solo acepta texto libre dentro de las 24 horas del último mensaje del cliente; después, la plantilla.
  const soloPlantilla = lead.canal !== 'whatsapp' || !dentroDeVentanaWhatsapp(lead.ultima_interaccion);
  // A un chat cerrado no se le escribe al cliente hasta reabrirlo (la base también lo controla). Las notas internas sí.
  const sinEscribir = cerrado || soloPlantilla;
  const fin = useRef<HTMLDivElement>(null);

  useEffect(() => { fin.current?.scrollIntoView({ block: 'end' }); }, [linea.length, lead.id]);

  const campo = useRef<HTMLTextAreaElement>(null);
  const guardarNota = () => {
    const t = textoNota;
    if (t.trim()) nota.ejecutar(() => agregarNota(lead.id, t), (r) => r.ok && setTextoNota(''));
  };
  // Enter envía (o guarda la nota); Shift + Enter agrega una línea.
  const enterEnvia = (e: React.KeyboardEvent<HTMLTextAreaElement>) => {
    if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) { e.preventDefault(); e.currentTarget.form?.requestSubmit(); }
  };
  // El emoji se agrega donde está el cursor (en el mensaje o en la nota, según la pestaña).
  const ponerEmoji = (emoji: string) => {
    const el = campo.current;
    const actual = modoNota ? textoNota : texto;
    const desde = el?.selectionStart ?? actual.length;
    const hasta = el?.selectionEnd ?? actual.length;
    const nuevo = actual.slice(0, desde) + emoji + actual.slice(hasta);
    if (modoNota) setTextoNota(nuevo); else setTexto(nuevo);
    requestAnimationFrame(() => { el?.focus(); el?.setSelectionRange(desde + emoji.length, desde + emoji.length); });
  };

  const enviar = () => {
    const t = texto;
    if (archivo) {
      const a = archivo;
      ejecutar(() => subirYEnviarArchivo(lead.id, a, t), (r) => { if (r.ok) { setTexto(''); setArchivo(null); } });
      return;
    }
    if (!t.trim()) return;
    ejecutar(() => enviarMensaje(lead.id, t), (r) => r.ok && setTexto(''));
  };

  const prioridad = { alta: 'Prioridad alta', media: 'Prioridad media', baja: 'Prioridad baja' }[lead.prioridad];
  const atiende = lead.vendedor_id ? `Atiende ${porId.get(lead.vendedor_id)?.nombre ?? '—'}` : lead.modo === 'bot' ? 'Atiende el bot' : 'Esperando vendedor';

  return (
    <div className="conversation">
      <div className="conv-header">
        <div className="conv-header-top">
          <button className="movil-volver solo-movil" onClick={onVolver} aria-label="Volver a la lista">‹</button>
          <span className="conv-name">{lead.nombre}</span>
          <Link href={`/clientes/${lead.id}`} className="btn-link" style={{ fontSize: 11 }}>Ver perfil</Link>
          <button className="movil-info solo-tablet" onClick={onInfo}>Datos</button>
          <span className={`pill ${lead.prioridad === 'alta' ? 'pill-navy' : lead.prioridad === 'media' ? 'pill-charcoal' : 'pill-outline'}`}>{prioridad}</span>
          <span className="pill pill-outline">{etiquetaSector(lead.sector)}</span>
          {modo === 'gestion' && <span className="pill pill-outline">{ETIQUETA_ESTADO_LEAD[lead.estado] ?? lead.estado}</span>}
          <a className="conv-cotizador" href={URL_COTIZADOR} target="_blank" rel="noopener noreferrer">{Iconos.externo}Cotizador</a>
          {!cerrado && !cerrando && <button className="conv-cerrar" onClick={() => setCerrando(true)}>Cerrar chat</button>}
        </div>
        <div className="conv-sub">
          {lead.telefono || 'Sin teléfono'} · {ETIQUETA_CANAL[lead.canal] ?? lead.canal} · Sucursal {sucursal}{modo === 'gestion' ? ` · ${atiende}` : ''}
        </div>
      </div>
      {cerrando && !cerrado && (
        <div className="cerrar-chat-caja">
          <FormCerrarLead leadId={lead.id} esAdmin={yo.rol === 'admin'} onCancelar={() => setCerrando(false)} onCerrado={onCerrado} />
        </div>
      )}
      {cerrado && (
        <div className="conv-cerrado">
          <span>
            Chat cerrado · {etiquetaMotivoCierre(lead.motivo_cierre)}{lead.detalle_cierre ? ` (${lead.detalle_cierre})` : ''}
            {lead.cerrado_en ? ` · ${fechaCorta(lead.cerrado_en)}` : ''}. No aparece en la lista de mensajes.
          </span>
          {modo === 'gestion' && (
            <button className="btn-link" disabled={reabrir.pendiente} onClick={() => reabrir.ejecutar(() => reabrirLead(lead.id))}>
              {reabrir.pendiente ? 'Reabriendo…' : 'Reabrir chat'}
            </button>
          )}
          <Toast resultado={reabrir.resultado?.ok ? null : reabrir.resultado} />
        </div>
      )}
      {!cerrado && soloPlantilla && (
        <div className="conv-plantilla-aviso" role="alert">
          <span className="conv-plantilla-icono" aria-hidden>⚠</span>
          <span className="conv-plantilla-texto">
            {lead.canal === 'whatsapp'
              ? 'Pasaron más de 24 horas desde el último mensaje del cliente. WhatsApp solo deja escribirle con una plantilla.'
              : 'Este cliente no escribió por WhatsApp: solo se le puede mandar una plantilla.'}
          </span>
          <button type="button" onClick={() => { setModoNota(false); setVerPlantilla(true); }}>Enviar plantilla</button>
        </div>
      )}
      <div className="messages">
        {linea.map((x) => x.m
          ? <Burbuja key={x.clave} m={x.m} autor={x.m.autor_usuario_id ? porId.get(x.m.autor_usuario_id) : undefined} />
          : x.n
            ? <NotaInterna key={x.clave} n={x.n} autor={x.n.usuario_id ? porId.get(x.n.usuario_id) : undefined} />
            : <RegistroAsignacion key={x.clave} a={x.a!} />)}
        {!linea.length && <div className="empty-slots">Todavía no hay mensajes en esta conversación.</div>}
        <div ref={fin} />
      </div>
      {resultado && !resultado.ok && <div className="toast toast-error" style={{ margin: '0 16px 8px' }}>{resultado.error}</div>}
      {/* Un solo cuadro: arriba se elige si es un mensaje al cliente o una nota interna, abajo emojis, adjuntar y enviar. */}
      <form className={`composer-caja${modoNota ? ' composer-caja-nota' : ''}`} onSubmit={(e) => { e.preventDefault(); if (modoNota) guardarNota(); else if (!sinEscribir) enviar(); }}>
        <div className="composer-modos" role="tablist" aria-label="Qué escribir">
          <button type="button" role="tab" aria-selected={!modoNota} className={`composer-modo${modoNota ? '' : ' active'}`} onClick={() => setModoNota(false)}>Responder</button>
          <button type="button" role="tab" aria-selected={modoNota} className={`composer-modo composer-modo-nota${modoNota ? ' active' : ''}`} onClick={() => setModoNota(true)}>Nota interna</button>
        </div>
        {modoNota ? (
          <textarea ref={campo} className="composer-texto" rows={2} value={textoNota} aria-label="Nota interna"
            placeholder="Escribí una nota interna. Enter para guardar, Shift + Enter para otra línea."
            onChange={(e) => setTextoNota(e.target.value)} onKeyDown={enterEnvia} />
        ) : cerrado ? (
          <p className="composer-aviso">
            {modo === 'gestion'
              ? 'El chat está cerrado. Para escribirle al cliente, primero reabrilo (arriba, «Reabrir chat»). Las notas internas sí se pueden agregar.'
              : 'El chat está cerrado. Para escribirle al cliente, pedile a un administrador o supervisor que lo reabra. Las notas internas sí se pueden agregar.'}
          </p>
        ) : soloPlantilla ? (
          <textarea className="composer-texto" rows={2} disabled aria-label="Mensaje"
            placeholder='Para escribirle, mandale una plantilla (botón "Plantillas").' />
        ) : (
          <>
            {archivo && (
              <div className="composer-adjunto">
                {Iconos.clip}<span>{archivo.name} · {(archivo.size / 1048576).toFixed(1)} MB</span>
                <button type="button" className="btn-link" onClick={() => setArchivo(null)} aria-label="Quitar archivo">Quitar</button>
              </div>
            )}
            <textarea ref={campo} className="composer-texto" rows={2} value={texto} aria-label="Mensaje"
              placeholder={archivo ? 'Agregá un texto (opcional)…' : 'Escribí un mensaje. Enter para enviar, Shift + Enter para otra línea.'}
              onChange={(e) => setTexto(e.target.value)} onKeyDown={enterEnvia} />
          </>
        )}
        <div className="composer-barra">
          {verPlantilla && !modoNota && !cerrado && (
            <VistaPlantilla pendiente={plantilla.pendiente} onCancelar={() => setVerPlantilla(false)}
              nombreCliente={primerNombre(lead.nombre_cliente ?? lead.nombre)}
              agregables={[
                { titulo: 'Vehículo de interés', valor: lead.vehiculo_interes },
                { titulo: 'Mi nombre', valor: yo.nombre },
                { titulo: 'Sucursal', valor: sucursal === '—' ? null : sucursal },
              ]}
              onEnviar={() => plantilla.ejecutar(() => usarPlantilla(lead.id), (r) => r.ok && setVerPlantilla(false))}
              onEnviarLibre={(nombre, mensaje) => plantilla.ejecutar(() => usarPlantillaLibre(lead.id, nombre, mensaje), (r) => r.ok && setVerPlantilla(false))} />
          )}
          {!(sinEscribir && !modoNota) && <SelectorEmoji onElegir={ponerEmoji} />}
          {!modoNota && !sinEscribir && (
            <>
              <button type="button" className="composer-icono" title="Adjuntar foto o documento" aria-label="Adjuntar archivo"
                disabled={pendiente} onClick={() => elegirArchivo.current?.click()}>{Iconos.clip}</button>
              <input ref={elegirArchivo} type="file" hidden accept={[...ADJUNTOS.imagen.tipos, ...ADJUNTOS.documento.tipos].join(',')}
                onChange={(e) => { setArchivo(e.target.files?.[0] ?? null); e.target.value = ''; }} />
            </>
          )}
          {!modoNota && !cerrado && (
            <button type="button" className={`composer-plantillas${verPlantilla ? ' active' : ''}`} aria-expanded={verPlantilla}
              onClick={() => setVerPlantilla(!verPlantilla)}>{Iconos.plantilla}Plantillas</button>
          )}
          <span className="composer-espacio" />
          {modoNota ? (
            <button className="send-btn send-btn-nota" disabled={nota.pendiente || !textoNota.trim()}>{nota.pendiente ? 'Guardando…' : 'Guardar nota'}</button>
          ) : cerrado ? null : soloPlantilla ? (
            <button type="button" className="send-btn send-btn-bloqueado" disabled>Enviar</button>
          ) : (
            <button className="send-btn" disabled={pendiente || (!archivo && !texto.trim())}>{pendiente ? 'Enviando…' : 'Enviar'}</button>
          )}
        </div>
        <Toast resultado={modoNota ? (nota.resultado?.ok ? null : nota.resultado) : (plantilla.resultado?.ok ? null : plantilla.resultado)} />
      </form>
    </div>
  );
}

/** Primer nombre para saludar ("Juan Pérez" → "Juan"). Si es un número de teléfono, queda vacío para escribirlo. */
const primerNombre = (nombre: string | null) => {
  const n = (nombre ?? '').trim();
  return !n || /^[+\d\s()-]+$/.test(n) ? '' : n.split(/\s+/)[0];
};

/**
 * Plantillas aprobadas en Meta (las únicas que WhatsApp deja mandar pasadas 24 horas del último mensaje del cliente):
 * la de seguimiento, con texto fijo, y "Mensaje libre", con el nombre del cliente y el mensaje que escribe el vendedor.
 * Siempre se muestra exactamente el texto que le llega al cliente antes de mandarlo.
 */
function VistaPlantilla({ pendiente, nombreCliente, agregables, onCancelar, onEnviar, onEnviarLibre }: {
  pendiente: boolean; nombreCliente: string; agregables: { titulo: string; valor: string | null }[];
  onCancelar: () => void; onEnviar: () => void; onEnviarLibre: (nombre: string, mensaje: string) => void;
}) {
  const cancelar = useRef(onCancelar);
  useEffect(() => { cancelar.current = onCancelar; });
  useEffect(() => {
    const escape = (e: KeyboardEvent) => { if (e.key === 'Escape') cancelar.current(); };
    document.addEventListener('keydown', escape);
    return () => document.removeEventListener('keydown', escape);
  }, []);
  const [libre, setLibre] = useState(false);
  const [nombre, setNombre] = useState(nombreCliente);
  const [mensaje, setMensaje] = useState('');
  const campoMensaje = useRef<HTMLTextAreaElement>(null);
  const n = limpiarVariable(nombre);
  const m = limpiarVariable(mensaje);
  const listo = !!n && !!m && m.length <= PLANTILLA_LIBRE.maxMensaje;
  // Agrega un dato del lead donde está el cursor del mensaje.
  const agregar = (valor: string) => {
    const t = campoMensaje.current;
    const desde = t?.selectionStart ?? mensaje.length;
    const hasta = t?.selectionEnd ?? mensaje.length;
    const antes = mensaje.slice(0, desde);
    const separador = antes && !antes.endsWith(' ') ? ' ' : '';
    const nuevo = antes + separador + valor + mensaje.slice(hasta);
    setMensaje(nuevo);
    const cursor = (antes + separador + valor).length;
    requestAnimationFrame(() => { t?.focus(); t?.setSelectionRange(cursor, cursor); });
  };
  return (
    <div className="plantilla-panel" role="dialog" aria-label="Plantillas">
      <div className="plantilla-tabs" role="tablist">
        <button type="button" role="tab" aria-selected={!libre} className={`plantilla-tab${libre ? '' : ' active'}`} onClick={() => setLibre(false)}>Seguimiento</button>
        <button type="button" role="tab" aria-selected={libre} className={`plantilla-tab${libre ? ' active' : ''}`} onClick={() => setLibre(true)}>Mensaje libre</button>
      </div>
      {libre ? (
        <>
          <label className="plantilla-etiqueta" htmlFor="plantilla-nombre">Nombre del cliente</label>
          <input id="plantilla-nombre" className="plantilla-campo" value={nombre} maxLength={PLANTILLA_LIBRE.maxNombre}
            onChange={(e) => setNombre(e.target.value)} placeholder="Ej.: Juan" />
          <label className="plantilla-etiqueta" htmlFor="plantilla-mensaje">Mensaje</label>
          <textarea id="plantilla-mensaje" ref={campoMensaje} className="plantilla-campo plantilla-campo-mensaje" rows={3} value={mensaje}
            onChange={(e) => setMensaje(e.target.value)} placeholder="Escribí el mensaje para el cliente." />
          <div className="plantilla-agregar">
            <span>Agregar:</span>
            {agregables.filter((a) => a.valor).map((a) => (
              <button key={a.titulo} type="button" className="plantilla-chip" title={a.valor ?? ''} onClick={() => agregar(a.valor!)}>+ {a.titulo}</button>
            ))}
            <span className={`plantilla-cuenta${m.length > PLANTILLA_LIBRE.maxMensaje ? ' excedido' : ''}`}>{m.length} / {PLANTILLA_LIBRE.maxMensaje}</span>
          </div>
          <p className="plantilla-etiqueta">Así le llega</p>
          <p className="plantilla-cuerpo">
            Hola <b className="plantilla-variable">{n || 'nombre'}</b>, ¿cómo estás?<br /><br />
            <b className="plantilla-variable">{m || 'mensaje'}</b><br /><br />
            Cualquier duda, escribime por acá y lo vemos.
          </p>
          <p className="plantilla-nota">WhatsApp lo manda en un solo párrafo: los saltos de línea se reemplazan por espacios.</p>
        </>
      ) : (
        <p className="plantilla-cuerpo">{PLANTILLA_SEGUIMIENTO}</p>
      )}
      <div className="plantilla-acciones">
        <button type="button" className="btn-link" onClick={onCancelar}>Cancelar</button>
        <button type="button" className="send-btn" disabled={pendiente || (libre && !listo)}
          onClick={() => (libre ? onEnviarLibre(n, m) : onEnviar())}>{pendiente ? 'Enviando…' : 'Enviar plantilla'}</button>
      </div>
    </div>
  );
}

/** Registro de una asignación dentro del chat (del bot, automática o manual): una línea chica centrada. */
function RegistroAsignacion({ a }: { a: EntradaHistorial }) {
  const hora = horaBandeja(a.creado_en) === horaLocal(a.creado_en) ? horaLocal(a.creado_en) : `${horaBandeja(a.creado_en)} · ${horaLocal(a.creado_en)}`;
  return (
    <div className="msg-registro" role="note">
      <span>{a.descripcion}</span>
      <span className="msg-registro-hora">{hora}</span>
    </div>
  );
}

/** Nota interna dentro del chat: la ven solo los usuarios del CRM. */
function NotaInterna({ n, autor }: { n: Nota; autor?: Miembro }) {
  const hora = horaBandeja(n.creado_en) === horaLocal(n.creado_en) ? horaLocal(n.creado_en) : `${horaBandeja(n.creado_en)} · ${horaLocal(n.creado_en)}`;
  return (
    <div className="msg-row msg-row-nota">
      <div className="msg msg-nota">
        <div className="msg-author">Nota interna · {autor?.nombre ?? 'Usuario eliminado'}</div>
        {n.texto}
        <div className="msg-time">{hora}</div>
      </div>
    </div>
  );
}

/** WhatsApp acepta fotos de hasta 5 MB: si pesa más, se achica en el navegador (JPG) hasta que entre. */
async function achicarFoto(archivo: File, maxBytes: number): Promise<File | null> {
  const imagen = await createImageBitmap(archivo);
  let lado = 2560;
  for (let intento = 0; intento < 5; intento++) {
    const escala = Math.min(1, lado / Math.max(imagen.width, imagen.height));
    const lienzo = document.createElement('canvas');
    lienzo.width = Math.round(imagen.width * escala);
    lienzo.height = Math.round(imagen.height * escala);
    const ctx = lienzo.getContext('2d');
    if (!ctx) return null;
    ctx.fillStyle = '#fff'; // fondo blanco para los PNG con transparencia
    ctx.fillRect(0, 0, lienzo.width, lienzo.height);
    ctx.drawImage(imagen, 0, 0, lienzo.width, lienzo.height);
    const blob = await new Promise<Blob | null>((r) => lienzo.toBlob(r, 'image/jpeg', 0.85));
    if (blob && blob.size <= maxBytes) return new File([blob], archivo.name.replace(/\.[^.]+$/, '') + '.jpg', { type: 'image/jpeg' });
    lado = Math.round(lado * 0.75);
  }
  return null;
}

/** Sube el archivo a la carpeta privada del lead (crm/<lead>/) y lo manda por WhatsApp con el texto como pie. */
async function subirYEnviarArchivo(leadId: number, original: File, pie: string): Promise<Resultado> {
  const tipo = tipoAdjunto(original.type);
  if (!tipo) return { ok: false, error: 'Ese tipo de archivo no se puede mandar por WhatsApp. Usá una foto (JPG o PNG) o un documento (PDF, Word, Excel, PowerPoint).' };
  const maxBytes = ADJUNTOS[tipo].maxMb * 1048576;
  let archivo = original;
  if (archivo.size > maxBytes && tipo === 'imagen') {
    const chica = await achicarFoto(archivo, maxBytes);
    if (!chica) return { ok: false, error: 'No se pudo achicar la foto para mandarla por WhatsApp.' };
    archivo = chica;
  }
  if (archivo.size > maxBytes) return { ok: false, error: `El archivo pesa más de ${ADJUNTOS[tipo].maxMb} MB, el máximo que acepta WhatsApp para documentos.` };
  const nombre = archivo.name.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^\w.-]+/g, '_').slice(-80) || 'archivo';
  const ruta = `crm/${leadId}/${Date.now()}-${nombre}`;
  const { error: e } = await crearClienteNavegador().storage.from('mensajes').upload(ruta, archivo, { contentType: archivo.type });
  if (e) return { ok: false, error: `No se pudo subir el archivo: ${e.message}` };
  return enviarArchivo(leadId, ruta, archivo.type, pie);
}

/**
 * Archivo de un mensaje. Los que sube el bot están en la carpeta privada "mensajes" de Supabase (media_url guarda la ruta):
 * se abren con un enlace temporal, y Supabase solo lo da si el usuario puede ver ese mensaje.
 */
function ArchivoMensaje({ m }: { m: Mensaje }) {
  const ruta = m.media_url;
  const enCarpeta = !!ruta && !/^https?:\/\//.test(ruta);
  const [enlace, setEnlace] = useState<string | null>(enCarpeta ? null : ruta);
  useEffect(() => {
    if (!enCarpeta || !ruta) return;
    let vigente = true;
    crearClienteNavegador()
      .storage.from('mensajes')
      .createSignedUrl(ruta, 3600)
      .then(({ data }) => {
        if (vigente) setEnlace(data?.signedUrl ?? null);
      });
    return () => {
      vigente = false;
    };
  }, [ruta, enCarpeta]);

  // Nombre del archivo: lo último de la ruta, sin el número que se le agrega al subirlo ("1734-cotizacion.pdf").
  const ultimo = (ruta ?? '').split('?')[0].split('/').pop() ?? '';
  let nombre = ultimo;
  try { nombre = decodeURIComponent(ultimo); } catch { /* nombre con caracteres raros: se muestra tal cual */ }
  nombre = nombre.replace(/^\d+-/, '') || 'Archivo';
  if (m.tipo === 'imagen') {
    if (!enlace) return <div className="msg-media">Cargando imagen…</div>;
    return (
      <a href={enlace} target="_blank" rel="noreferrer">
        {/* eslint-disable-next-line @next/next/no-img-element -- enlace temporal de Supabase, no pasa por next/image */}
        <img src={enlace} alt={nombre} className="msg-img" />
      </a>
    );
  }
  if (m.tipo === 'audio') return enlace ? <audio controls src={enlace} className="msg-audio" /> : <div className="msg-media">Cargando audio…</div>;
  return (
    <a className="msg-archivo" href={enlace ?? undefined} target="_blank" rel="noreferrer" aria-disabled={!enlace}>
      <span className="msg-archivo-icono">{Iconos.clip}</span>
      <span className="msg-archivo-nombre">{nombre}</span>
      <span className="msg-archivo-abrir">{enlace ? 'Abrir' : '…'}</span>
    </a>
  );
}

/** Un mensaje, con el avatar de quien lo escribió: foto/iniciales del vendedor o el ícono del bot. */
function Burbuja({ m, autor }: { m: Mensaje; autor?: Miembro }) {
  const saliente = m.direccion === 'saliente';
  const hora = horaBandeja(m.creado_en) === horaLocal(m.creado_en) ? horaLocal(m.creado_en) : `${horaBandeja(m.creado_en)} · ${horaLocal(m.creado_en)}`;
  const estado = m.autor_tipo === 'vendedor' && (m.estado_envio === 'pendiente' || m.estado_envio === 'enviando') ? ' · enviando…'
    : m.estado_envio === 'fallido' ? ' · no se pudo enviar' : '';
  return (
    <div className={`msg-row ${saliente ? 'msg-row-out' : 'msg-row-in'}`}>
      {m.autor_tipo === 'bot' && <div className="avatar avatar-mini avatar-bot" title="Bot">{Iconos.bot}</div>}
      {m.autor_tipo === 'vendedor' && <Avatar mini nombre={autor?.nombre ?? '?'} foto={autor?.foto_url} />}
      <div className={`msg ${saliente ? 'msg-out' : 'msg-in'}${m.autor_tipo === 'bot' ? ' msg-bot' : ''}`}>
        {m.autor_tipo === 'vendedor' && autor && <div className="msg-author">{autor.nombre}</div>}
        {m.tipo !== 'texto' && m.tipo !== 'plantilla' && <ArchivoMensaje m={m} />}
        {m.contenido}
        <div className="msg-time">{hora}{m.tipo === 'plantilla' ? ' · plantilla' : ''}{estado}</div>
      </div>
    </div>
  );
}

/**
 * Botón 😊 del cuadro de escribir: abre el selector completo de emojis (los mismos que WhatsApp: caras, gestos,
 * tonos de piel, animales, comida, banderas…), con buscador y "usados recientemente", en castellano.
 * Se carga recién al abrirlo, para que la bandeja no tarde más en abrir.
 */
function SelectorEmoji({ onElegir }: { onElegir: (emoji: string) => void }) {
  const [abierto, setAbierto] = useState(false);
  const caja = useRef<HTMLDivElement>(null);
  const lugar = useRef<HTMLDivElement>(null);
  const elegir = useRef(onElegir);
  useEffect(() => { elegir.current = onElegir; });

  useEffect(() => {
    if (!abierto) return;
    const afuera = (e: MouseEvent) => { if (caja.current && !caja.current.contains(e.target as Node)) setAbierto(false); };
    const escape = (e: KeyboardEvent) => { if (e.key === 'Escape') setAbierto(false); };
    document.addEventListener('mousedown', afuera);
    document.addEventListener('keydown', escape);

    let vigente = true;
    let selector: HTMLElement | null = null;
    Promise.all([import('emoji-mart'), import('@emoji-mart/data'), import('@emoji-mart/data/i18n/es.json')]).then(([{ Picker }, datos, es]) => {
      if (!vigente || !lugar.current) return;
      selector = new Picker({
        data: datos.default, i18n: es.default, locale: 'es', set: 'native', theme: 'light',
        previewPosition: 'none', skinTonePosition: 'search', navPosition: 'top', perLine: 9, maxFrequentRows: 2,
        onEmojiSelect: (e: { native: string }) => elegir.current(e.native),
      }) as unknown as HTMLElement;
      lugar.current.appendChild(selector);
    });
    return () => {
      vigente = false;
      selector?.remove();
      document.removeEventListener('mousedown', afuera);
      document.removeEventListener('keydown', escape);
    };
  }, [abierto]);

  return (
    <div className="emoji-selector" ref={caja}>
      <button type="button" className="composer-icono" title="Emojis" aria-label="Emojis" aria-expanded={abierto} onClick={() => setAbierto(!abierto)}>
        <span aria-hidden>😊</span>
      </button>
      {abierto && <div className="emoji-panel" ref={lugar}><span className="emoji-cargando">Cargando emojis…</span></div>}
    </div>
  );
}
