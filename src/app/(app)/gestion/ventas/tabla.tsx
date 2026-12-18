'use client';

import { useState } from 'react';
import { agregarCampoExtra, crearVenta, editarVenta, eliminarVenta } from '@/app/acciones/ventas';
import { alEnviar, SlideOver, Toast, useAccion } from '@/components/ui';
import { ETIQUETA_SECTOR, SECTORES_VENTA, etiquetaSector } from '@/lib/constantes';
import { fechaLarga, fechaLocal } from '@/lib/fechas';
import type { Sucursal, Miembro, Venta } from '@/lib/tipos';

const pesos = (n: number | null) => (n === null ? '—' : n.toLocaleString('es-AR', { style: 'currency', currency: 'ARS', maximumFractionDigits: 0 }));

type Props = { ventas: Venta[]; nombres: Record<number, string>; sucursales: Sucursal[]; vendedores: Miembro[]; modelos: string[] };

export function TablaVentas({ ventas, nombres, sucursales, vendedores, modelos }: Props) {
  const [abiertaId, setAbiertaId] = useState<number | null>(null);
  const [nueva, setNueva] = useState(false);
  const [editandoId, setEditandoId] = useState<number | null>(null);
  const abierta = ventas.find((v) => v.id === abiertaId) ?? null;
  const editando = ventas.find((v) => v.id === editandoId) ?? null;
  const nombreSuc = (id: number | null) => sucursales.find((s) => s.id === id)?.nombre ?? '—';

  return (
    <>
      <div className="pipe-filters" style={{ marginTop: -6 }}>
        <button className="btn-add-vendedor" onClick={() => setNueva(true)}>+ Registrar venta</button>
      </div>
      <div className="dcard">
        <table className="admin-table">
          <thead><tr><th>Cliente</th><th>Vehículo</th><th>Vendedor</th><th>Sucursal</th><th>Sector</th><th>Fecha</th><th /></tr></thead>
          <tbody>
            {ventas.map((v) => (
              <tr key={v.id} className="clickable" onClick={() => setAbiertaId(v.id)}>
                <td className="venta-cliente">{v.cliente_nombre}</td>
                <td>{v.vehiculo}</td>
                <td>{(v.vendedor_id !== null && nombres[v.vendedor_id]) || '—'}</td>
                <td><span className="pill">{nombreSuc(v.sucursal_id)}</span></td>
                <td><span className="pill">{etiquetaSector(v.sector)}</span></td>
                <td>{fechaLarga(v.fecha)}</td>
                <td className="venta-chevron">›</td>
              </tr>
            ))}
            {!ventas.length && <tr><td colSpan={7} className="empty-slots">No hay ventas para estos filtros.</td></tr>}
          </tbody>
        </table>
      </div>

      <SlideOver abierto={!!abierta} titulo="Detalle de la venta" onCerrar={() => setAbiertaId(null)}>
        {abierta && <DetalleVenta venta={abierta} vendedor={(abierta.vendedor_id !== null && nombres[abierta.vendedor_id]) || '—'} sucursal={nombreSuc(abierta.sucursal_id)}
          onEditar={() => { setEditandoId(abierta.id); setAbiertaId(null); }} onBorrada={() => setAbiertaId(null)} />}
      </SlideOver>
      <SlideOver abierto={!!editando} titulo="Modificar venta" onCerrar={() => setEditandoId(null)}>
        {editando && <FormVenta key={editando.id} venta={editando} vendedores={vendedores} sucursales={sucursales} modelos={modelos} onListo={() => setEditandoId(null)} />}
      </SlideOver>
      <SlideOver abierto={nueva} titulo="Registrar venta" onCerrar={() => setNueva(false)}>
        <FormVenta vendedores={vendedores} sucursales={sucursales} modelos={modelos} onListo={() => setNueva(false)} />
      </SlideOver>
    </>
  );
}

function DetalleVenta({ venta, vendedor, sucursal, onEditar, onBorrada }: { venta: Venta; vendedor: string; sucursal: string; onEditar: () => void; onBorrada: () => void }) {
  const [k, setK] = useState('');
  const [v, setV] = useState('');
  const { pendiente, resultado, ejecutar } = useAccion();
  const borrar = useAccion();
  return (
    <>
      <div className="venta-hero">
        <div className="vh-model">{venta.vehiculo}</div>
        <div className="vh-sub">{etiquetaSector(venta.sector)} · {fechaLarga(venta.fecha)}</div>
        <div className="vh-amount">{pesos(venta.monto)}</div>
      </div>
      <div className="detail-block" style={{ padding: '0 0 16px' }}>
        <p className="detail-label">Datos generales</p>
        <div className="field-row"><span className="field-key">Cliente</span><span className="field-val">{venta.cliente_nombre}</span></div>
        <div className="field-row"><span className="field-key">Vendedor</span><span className="field-val">{vendedor}</span></div>
        <div className="field-row"><span className="field-key">Sucursal</span><span className="field-val">{sucursal}</span></div>
        <div className="field-row"><span className="field-key">Fecha</span><span className="field-val">{fechaLarga(venta.fecha)}</span></div>
        <div className="field-row"><span className="field-key">Origen</span><span className="field-val">{venta.lead_id ? 'Lead del CRM' : 'Cargada a mano'}</span></div>
        {venta.lead_id ? (
          <p className="dcard-sub" style={{ margin: '10px 0 0' }}>Para corregirla, cambiá la etapa del lead: si vuelve atrás, la venta se borra sola.</p>
        ) : (
          <div style={{ display: 'flex', gap: 8, marginTop: 12 }}>
            <button type="button" className="alert-btn" onClick={onEditar}>Modificar</button>
            <button type="button" className="btn-danger-outline" disabled={borrar.pendiente} onClick={() => {
              if (confirm(`¿Borrar la venta de ${venta.vehiculo} a ${venta.cliente_nombre}? Deja de contar en el ranking y no se puede deshacer.`)) {
                borrar.ejecutar(() => eliminarVenta(venta.id), (r) => r.ok && onBorrada());
              }
            }}>{borrar.pendiente ? 'Borrando…' : 'Borrar venta'}</button>
          </div>
        )}
        <Toast resultado={borrar.resultado?.ok ? null : borrar.resultado} />
      </div>
      <div className="detail-block" style={{ padding: '16px 0 0', borderTop: '1px solid var(--silver-light)' }}>
        <p className="detail-label">Datos adicionales</p>
        {(venta.datos_extra ?? []).map((f, i) => (
          <div key={i} className="extra-field-row"><span className="field-key">{f.k}</span><span className="field-val">{f.v}</span></div>
        ))}
        <form className="extra-add-form" onSubmit={(e) => { e.preventDefault(); ejecutar(() => agregarCampoExtra(venta.id, { k, v }), (r) => { if (r.ok) { setK(''); setV(''); } }); }}>
          <input placeholder="Campo" value={k} onChange={(e) => setK(e.target.value)} />
          <input placeholder="Valor" value={v} onChange={(e) => setV(e.target.value)} />
          <button className="alert-btn" disabled={pendiente}>+</button>
        </form>
        <Toast resultado={resultado?.ok ? null : resultado} />
      </div>
    </>
  );
}

/** Alta de una venta o, con `venta`, corrección de una cargada a mano. */
function FormVenta({ venta, vendedores, sucursales, modelos, onListo }: { venta?: Venta; vendedores: Miembro[]; sucursales: Sucursal[]; modelos: string[]; onListo: () => void }) {
  const { pendiente, resultado, ejecutar } = useAccion();
  // Si el vendedor de la venta ya no está activo, igual aparece para no cambiarlo sin querer.
  const opciones = venta?.vendedor_id && !vendedores.some((v) => v.id === venta.vendedor_id)
    ? [...vendedores, { id: venta.vendedor_id, nombre: 'Vendedor actual (inactivo)', sector: null } as Miembro]
    : vendedores;
  return (
    <form onSubmit={alEnviar((fd) => ejecutar(() => (venta ? editarVenta(venta.id, fd) : crearVenta(fd)), (r) => r.ok && onListo()))}>
      <div className="detail-block" style={{ padding: '0 0 16px' }}>
        <p className="detail-label">Datos de la venta</p>
        <div className="fld" style={{ marginBottom: 9 }}><label>Cliente</label><input name="cliente" defaultValue={venta?.cliente_nombre} required /></div>
        <div className="fld" style={{ marginBottom: 9 }}><label>Vehículo</label><input name="vehiculo" list="lista-modelos-venta" defaultValue={venta?.vehiculo} required placeholder="Ej: Onix" /><datalist id="lista-modelos-venta">{modelos.map((m) => <option key={m} value={m} />)}</datalist></div>
        <div className="fld" style={{ marginBottom: 9 }}><label>Vendedor</label>
          <select name="vendedor_id" defaultValue={venta?.vendedor_id ?? undefined} required>{opciones.map((v) => <option key={v.id} value={v.id}>{v.nombre}{v.sector ? ` · ${etiquetaSector(v.sector)}` : ''}</option>)}</select>
        </div>
        <div className="form-grid" style={{ marginBottom: 9 }}>
          <div className="fld"><label>Sucursal</label>
            <select name="sucursal_id" defaultValue={venta?.sucursal_id ?? ''}><option value="">La del vendedor</option>{sucursales.map((s) => <option key={s.id} value={s.id}>{s.nombre}</option>)}</select>
          </div>
          <div className="fld"><label>Fecha</label><input type="date" name="fecha" defaultValue={venta?.fecha ?? fechaLocal()} /></div>
        </div>
        <div className="form-grid">
          <div className="fld"><label>Sector</label>
            <select name="sector" defaultValue={venta?.sector ?? ''}><option value="">El del vendedor</option>{SECTORES_VENTA.map((s) => <option key={s} value={s}>{ETIQUETA_SECTOR[s]}</option>)}</select>
          </div>
          <div className="fld"><label>Monto ($)</label><input name="monto" inputMode="decimal" defaultValue={venta?.monto != null ? venta.monto.toLocaleString('es-AR') : ''} placeholder="30.000.000" /></div>
        </div>
        <button className="alert-btn" style={{ width: '100%', marginTop: 12, padding: '10px 12px' }} disabled={pendiente}>{venta ? 'Guardar cambios' : 'Registrar venta'}</button>
        <Toast resultado={resultado?.ok ? null : resultado} />
      </div>
    </form>
  );
}
