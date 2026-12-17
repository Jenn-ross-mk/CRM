'use client';

import Link from 'next/link';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { Suspense, useEffect, useState, useTransition } from 'react';
import { cerrarSesion } from '@/app/acciones/auth';
import { cambiarEstado } from '@/app/acciones/equipo';
import type { EstadoUsuario, Notificacion, Usuario } from '@/lib/tipos';
import { iniciales } from '@/lib/util';
import { Iconos } from './iconos';
import { ETIQUETA_ROL, itemsPorRol } from './navegacion';
import { AvisoAlertas, type AlertaAviso } from './aviso-alertas';
import { Notificaciones } from './notificaciones';
import { Avatar } from './ui';

export function Shell({ usuario, sucursal, alertasHoy, notificaciones, children }: {
  usuario: Usuario; sucursal: string | null; alertasHoy: AlertaAviso[]; notificaciones: Notificacion[]; children: React.ReactNode;
}) {
  const pathname = usePathname();
  const items = itemsPorRol(usuario.rol);
  const actual = items.find((i) => pathname.startsWith(i.href));
  const esBandeja = pathname.startsWith('/bandeja');
  const rutaChat = usuario.rol === 'vendedor' ? '/bandeja' : '/gestion/mensajes';

  return (
    <div className="app">
      <nav className="rail">
        <div className="rail-logo">A</div>
        <div className="rail-group">
          {items.map((i) => (
            <Link key={i.href} href={i.href} title={i.titulo} className={`rail-item${actual?.href === i.href ? ' active' : ''}`}>
              {Iconos[i.icono]}
              {i.href === '/agendamientos' && alertasHoy.length > 0 && (
                <span className="rail-badge" aria-label={`${alertasHoy.length} para hoy`}>{alertasHoy.length}</span>
              )}
            </Link>
          ))}
        </div>
        <div className="rail-spacer" />
        <div className="rail-avatar" title={usuario.nombre}>{iniciales(usuario.nombre)}</div>
        <form action={cerrarSesion}>
          <button className="rail-logout" title="Cerrar sesión" style={{ border: 'none', background: 'none' }}>{Iconos.salir}</button>
        </form>
      </nav>

      <div className="main-col">
        <header className="topbar">
          <div className="topbar-left">
            <h1>
              {actual?.titulo ?? 'Akar CRM'} <span className="role-badge">{ETIQUETA_ROL[usuario.rol]}</span>
            </h1>
          </div>
          <div className="topbar-right">
            {sucursal && (
              <span className="filter-chip" title="Tu sucursal">{sucursal}</span>
            )}
            {esBandeja && <Suspense><BuscadorLeads /></Suspense>}
            {usuario.rol === 'vendedor' && <SelectorEstado inicial={usuario.estado} />}
            <Notificaciones usuarioId={usuario.id} iniciales={notificaciones} rutaChat={rutaChat} />
            <Link href="/cuenta" title="Mi cuenta · cambiar contraseña" aria-label="Mi cuenta"><Avatar nombre={usuario.nombre} foto={usuario.foto_url} /></Link>
          </div>
        </header>
        <main className="page-body">{children}</main>
        <AvisoAlertas usuarioId={usuario.id} alertas={alertasHoy} rutaAgenda={usuario.rol === 'vendedor' ? '/agendamientos' : null}
          rutaChat={rutaChat} />
      </div>
    </div>
  );
}

function BuscadorLeads() {
  const router = useRouter();
  const params = useSearchParams();
  const [q, setQ] = useState(params.get('q') ?? '');

  useEffect(() => {
    const t = setTimeout(() => {
      if ((params.get('q') ?? '') === q) return;
      const p = new URLSearchParams(params);
      if (q) p.set('q', q); else p.delete('q');
      p.delete('lead');
      router.replace(`?${p.toString()}`);
    }, 300);
    return () => clearTimeout(t);
  }, [q, params, router]);

  return (
    <label className="search-input">
      {Iconos.buscar}
      <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Buscar lead" aria-label="Buscar lead" />
    </label>
  );
}

function SelectorEstado({ inicial }: { inicial: EstadoUsuario }) {
  const [estado, setEstado] = useState(inicial);
  const [, iniciar] = useTransition();
  const opciones: { valor: EstadoUsuario; etiqueta: string }[] = [
    { valor: 'activo', etiqueta: 'Activo' },
    { valor: 'ocupado', etiqueta: 'Ocupado' },
    { valor: 'desconectado', etiqueta: 'Desconectado' },
  ];
  return (
    <div className="status-toggle" role="radiogroup" aria-label="Estado">
      {opciones.map((o) => (
        <button key={o.valor} role="radio" aria-checked={estado === o.valor} className={`status-opt${estado === o.valor ? ' active' : ''}`}
          onClick={() => {
            const anterior = estado;
            setEstado(o.valor);
            iniciar(async () => {
              const r = await cambiarEstado(o.valor);
              if (!r.ok) { setEstado(anterior); alert(r.error); }
            });
          }}>
          {o.etiqueta}
        </button>
      ))}
    </div>
  );
}
