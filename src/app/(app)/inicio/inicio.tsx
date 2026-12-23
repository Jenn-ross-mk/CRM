'use client';

import Link from 'next/link';
import { esAlerta } from '@/components/notificaciones';
import type { FilaRanking } from '@/components/ranking';
import { Avatar, Vacio } from '@/components/ui';
import type { AlertaProxima } from '@/lib/datos';
import { ETIQUETA_TIPO_TURNO } from '@/lib/constantes';
import { fechaLocal, fechaTurno, horaBandeja, horaLocal } from '@/lib/fechas';
import type { Notificacion } from '@/lib/tipos';

interface Props {
  mes: string;
  /** Agendamientos y notas sin resolver, de hoy en adelante. */
  agenda: AlertaProxima[];
  /** Últimas notificaciones de la campanita. */
  avisos: Notificacion[];
  rankingConv: FilaRanking[];
  rankingPlan: FilaRanking[];
}

/** Inicio del vendedor: lo suyo (agenda y avisos) y el ranking del mes. */
export function Inicio(props: Props) {
  return (
    <div className="dash">
      <div className="dash-grid">
        <div style={{ display: 'flex', flexDirection: 'column', gap: 18 }}>
          <MiAgenda agenda={props.agenda} />
        </div>
        <div style={{ display: 'flex', flexDirection: 'column', gap: 18 }}>
          <MisAvisos avisos={props.avisos} />
          <Ranking {...props} />
        </div>
      </div>
    </div>
  );
}

function MiAgenda({ agenda }: { agenda: AlertaProxima[] }) {
  const hoy = fechaLocal();
  const deHoy = agenda.filter((a) => fechaLocal(a.fecha_hora) === hoy);
  const proximos = agenda.filter((a) => fechaLocal(a.fecha_hora) > hoy).slice(0, 8);
  const fila = (a: AlertaProxima, conDia: boolean) => {
    const tipo = a.turno?.tipo ?? 'nota';
    const etiqueta = a.turno ? ETIQUETA_TIPO_TURNO[a.turno.tipo] ?? a.turno.tipo : 'Nota';
    return (
      <div key={a.id} className="td-row">
        <span className="inicio-agenda-texto">
          <span className={`tipo-agenda tipo-${tipo}`}>{etiqueta}</span>
          {a.mensaje}{!a.turno && a.lead ? ` · ${a.lead.nombre}` : ''}
        </span>
        <span className="td-slot">{conDia ? `${fechaTurno(fechaLocal(a.fecha_hora))} ` : ''}{horaLocal(a.fecha_hora)}</span>
      </div>
    );
  };
  return (
    <div className="dcard">
      <h3>Mis agendamientos y alertas</h3>
      <p className="dcard-sub">Lo que tenés sin resolver para hoy y los próximos días · <Link href="/agendamientos" className="btn-link" style={{ fontSize: 11 }}>ver agenda</Link></p>
      <p className="inicio-subtitulo">Hoy</p>
      {deHoy.length ? deHoy.map((a) => fila(a, false)) : <Vacio>Nada pendiente para hoy.</Vacio>}
      <p className="inicio-subtitulo">Próximos</p>
      {proximos.length ? proximos.map((a) => fila(a, true)) : <Vacio>Nada agendado para los próximos días.</Vacio>}
    </div>
  );
}

function MisAvisos({ avisos }: { avisos: Notificacion[] }) {
  return (
    <div className="dcard">
      <h3>Mis avisos</h3>
      <p className="dcard-sub">Los últimos de la campanita</p>
      {avisos.length ? avisos.map((n) => (
        <div key={n.id} className="td-row">
          <span className="inicio-aviso">
            <i className={`inicio-punto${esAlerta(n) ? ' alerta' : ''}`} aria-hidden="true" />
            {n.lead_id ? <Link href={`/bandeja?lead=${n.lead_id}`}>{n.mensaje}</Link> : n.mensaje}
          </span>
          <span className="td-slot">{horaBandeja(n.creado_en)}</span>
        </div>
      )) : <Vacio>No tenés avisos.</Vacio>}
    </div>
  );
}

function Ranking({ mes, rankingConv, rankingPlan }: Props) {
  const columna = (titulo: string, filas: FilaRanking[]) => {
    const max = filas[0]?.ventas || 1;
    return (
      <div className="rank-col">
        <div className="rank-col-title">{titulo}</div>
        {filas.map((v, i) => (
          <div key={v.id} className={`rank-row${i === 0 ? ' n1' : ''}`}>
            <div className="rank-num">{i + 1}</div>
            <Avatar mini nombre={v.nombre} foto={v.foto} />
            <div className="rank-info">
              <div className="rank-name">{v.nombre}</div>
              <div className="rank-bar-bg"><div className="rank-bar-fill" style={{ width: `${Math.round((v.ventas / max) * 100)}%` }} /></div>
            </div>
            <div className="rank-count">{v.ventas}</div>
          </div>
        ))}
        {!filas.length && <Vacio>Sin ventas todavía.</Vacio>}
      </div>
    );
  };
  return (
    <div className="dcard">
      <h3>Ranking mensual</h3>
      <p className="dcard-sub">Ventas concretadas · {mes} · <Link href="/ranking" className="btn-link" style={{ fontSize: 11 }}>ver completo</Link></p>
      <div className="rank-cols">{columna('Convencional', rankingConv)}{columna('Plan de ahorro', rankingPlan)}</div>
    </div>
  );
}
