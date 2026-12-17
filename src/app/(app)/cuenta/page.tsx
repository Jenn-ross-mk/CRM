import { obtenerSesion } from '@/lib/sesion';
import { FormMiFoto } from './foto';
import { FormMiPassword } from './form';

export default async function CuentaPage() {
  const { usuario } = await obtenerSesion();
  return (
    <div className="dash">
      <div className="dcard" style={{ maxWidth: 420 }}>
        <h3>Mi cuenta</h3>
        <p className="dcard-sub">{usuario.nombre} · {usuario.email}</p>
        <FormMiFoto usuarioId={usuario.id} nombre={usuario.nombre} foto={usuario.foto_url} />
        <FormMiPassword />
      </div>
    </div>
  );
}
