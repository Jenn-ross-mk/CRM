import { Bandeja } from '@/components/bandeja/bandeja';
import { cargarBandeja, type ParamsBandeja } from '@/components/bandeja/cargar';
import { FiltroSelect } from '@/components/filtros';
import { exigirRol } from '@/lib/sesion';

export default async function MensajesPage({ searchParams }: { searchParams: Promise<ParamsBandeja> }) {
  const sesion = await exigirRol(['admin', 'supervisor']);
  const { usuario, misSucursales } = sesion;
  const params = await searchParams;
  const datos = await cargarBandeja('gestion', sesion, params);
  const vendedores = datos.usuarios.filter((u) => u.rol === 'vendedor' && (usuario.rol === 'admin' || (u.sucursal_id !== null && misSucursales.includes(u.sucursal_id))));

  // El selector de vendedor va dentro de la columna de conversaciones (así el chat ocupa toda la pantalla).
  return (
    <div className="page">
      <Bandeja {...datos} filtroVendedor={
        <FiltroSelect param="v" valor={params.v ?? ''} limpiar={['lead', 'f']} className="inbox-etiqueta" aria-label="Vendedor" opciones={[
          { valor: '', etiqueta: 'Vendedor: todos' },
          { valor: String(usuario.id), etiqueta: `${usuario.nombre} (yo)` },
          ...vendedores.map((v) => ({ valor: String(v.id), etiqueta: `${v.nombre}${v.activo ? '' : ' (baja)'}` })),
        ]} />
      } />
    </div>
  );
}
