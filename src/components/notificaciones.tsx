'use client';

import type { RealtimeChannel } from '@supabase/supabase-js';
import Link from 'next/link';
import { useEffect, useRef, useState } from 'react';
import { marcarNotificacionesLeidas } from '@/app/acciones/notificaciones';
import { horaBandeja } from '@/lib/fechas';
import { crearClienteNavegador } from '@/lib/supabase/client';
import type { Notificacion } from '@/lib/tipos';
import { Iconos } from './iconos';

/** Avisos que piden actuar ya (se ven en rojo): chat sin atender, por pasarse al supervisor o sin vendedor disponible. */
export const esAlerta = (n: Pick<Notificacion, 'tipo'>) =>
  n.tipo === 'lead_no_atendido' || n.tipo === 'lead_por_reasignar' || n.tipo === 'lead_sin_vendedor';

/**
 * Campana de notificaciones de la barra superior. Las nuevas llegan al momento (Supabase Realtime):
 * suman al número rojo y aparecen unos segundos abajo a la derecha.
 */
export function Notificaciones({ usuarioId, iniciales, rutaChat }: {
  usuarioId: number; iniciales: Notificacion[]; rutaChat: string;
}) {
  const [recibidas, setRecibidas] = useState<Notificacion[]>([]);
  const [leidas, setLeidas] = useState<Set<number>>(() => new Set());
  const [abierto, setAbierto] = useState(false);
  const [emergente, setEmergente] = useState<Notificacion | null>(null);
  const caja = useRef<HTMLDivElement>(null);

  // Las que llegaron por Realtime más las que vinieron del servidor, sin repetir, de la más nueva a la más vieja.
  const vistas = new Set<number>();
  const lista = [...recibidas, ...iniciales]
    .filter((n) => !vistas.has(n.id) && vistas.add(n.id))
    .sort((a, b) => b.creado_en.localeCompare(a.creado_en))
    .map((n) => ({ ...n, leida: n.leida || leidas.has(n.id) }));
  const sinLeer = lista.filter((n) => !n.leida);

  // Suscripción a las notificaciones nuevas del usuario.
  useEffect(() => {
    const supabase = crearClienteNavegador();
    let canal: RealtimeChannel | null = null;
    let vigente = true;
    supabase.auth.getSession().then(({ data }) => {
      if (!vigente) return;
      if (data.session) supabase.realtime.setAuth(data.session.access_token);
      canal = supabase
        .channel(`notificaciones-${usuarioId}`)
        .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'notificaciones', filter: `usuario_id=eq.${usuarioId}` },
          (cambio) => {
            const n = cambio.new as Notificacion;
            setRecibidas((previas) => [n, ...previas]);
            // "Te escribió" de la conversación que está abierta en pantalla: ya la está viendo, no hace falta avisar.
            const viendoEseChat = n.tipo === 'cliente_escribio' && document.visibilityState === 'visible'
              && new URLSearchParams(window.location.search).get('lead') === String(n.lead_id);
            if (viendoEseChat) {
              setLeidas((previas) => new Set([...previas, n.id]));
              marcarNotificacionesLeidas([n.id]);
            } else {
              setEmergente(n);
            }
          })
        .subscribe();
    });
    return () => {
      vigente = false;
      if (canal) supabase.removeChannel(canal);
    };
  }, [usuarioId]);

  // El aviso emergente se va solo a los 10 segundos.
  useEffect(() => {
    if (!emergente) return;
    const t = setTimeout(() => setEmergente(null), 10000);
    return () => clearTimeout(t);
  }, [emergente]);

  // Cerrar el panel al hacer clic afuera o con Escape.
  useEffect(() => {
    if (!abierto) return;
    const fuera = (e: MouseEvent) => { if (!caja.current?.contains(e.target as Node)) setAbierto(false); };
    const tecla = (e: KeyboardEvent) => { if (e.key === 'Escape') setAbierto(false); };
    document.addEventListener('mousedown', fuera);
    document.addEventListener('keydown', tecla);
    return () => {
      document.removeEventListener('mousedown', fuera);
      document.removeEventListener('keydown', tecla);
    };
  }, [abierto]);

  const marcar = (ids?: number[]) => {
    const objetivo = ids ?? sinLeer.map((n) => n.id);
    if (!objetivo.length) return;
    setLeidas((previas) => new Set([...previas, ...objetivo]));
    marcarNotificacionesLeidas(ids);
  };

  const abrirChat = (n: Notificacion) => {
    marcar([n.id]);
    setAbierto(false);
    setEmergente(null);
  };

  return (
    <div className="notif" ref={caja}>
      <button className="notif-boton" onClick={() => setAbierto((a) => !a)} title="Notificaciones"
        aria-label={sinLeer.length ? `Notificaciones: ${sinLeer.length} sin leer` : 'Notificaciones'} aria-expanded={abierto}>
        {Iconos.campana}
        {sinLeer.length > 0 && <span className="notif-badge">{sinLeer.length > 99 ? '99+' : sinLeer.length}</span>}
      </button>

      {abierto && (
        <div className="notif-panel" role="dialog" aria-label="Notificaciones">
          <div className="notif-head">
            <strong>Notificaciones</strong>
            {sinLeer.length > 0 && <button className="btn-link" onClick={() => marcar()}>Marcar todas como leídas</button>}
          </div>
          {lista.length === 0 ? (
            <p className="notif-vacio">No tenés notificaciones.</p>
          ) : (
            <div className="notif-lista">
              {lista.map((n) => (
                <div key={n.id} className={`notif-item${n.leida ? '' : ' sin-leer'}${esAlerta(n) ? ' alerta' : ''}`}>
                  <span className="notif-punto" aria-hidden />
                  <div className="notif-cuerpo">
                    <span className="notif-texto">{n.mensaje}</span>
                    <span className="notif-hora">{horaBandeja(n.creado_en)}</span>
                  </div>
                  {n.lead_id ? (
                    <Link className="btn-link" href={`${rutaChat}?lead=${n.lead_id}`} onClick={() => abrirChat(n)}>Ver chat</Link>
                  ) : !n.leida && <button className="btn-link" onClick={() => marcar([n.id])}>Leída</button>}
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      {emergente && !abierto && (
        <div className={`notif-emergente${esAlerta(emergente) ? ' alerta' : ''}`} role="status">
          <span className="notif-emergente-icono">{Iconos.campana}</span>
          <span className="notif-texto">{emergente.mensaje}</span>
          {emergente.lead_id && (
            <Link className="alert-btn" href={`${rutaChat}?lead=${emergente.lead_id}`} onClick={() => abrirChat(emergente)}>Ver chat</Link>
          )}
          <button className="notif-cerrar" onClick={() => setEmergente(null)} aria-label="Cerrar">×</button>
        </div>
      )}
    </div>
  );
}
