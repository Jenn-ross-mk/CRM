import { obtenerSesion } from '@/lib/sesion';
import { FormMiPassword } from './form';

export default async function CuentaPage() {
  const { usuario } = await obtenerSesion();
  return (
    <div className="dash">
      <div className="dcard" style={{ maxWidth: 420 }}>
        <h3>Mi cuenta</h3>
        <p className="dcard-sub">{usuario.nombre} · {usuario.email}</p>
        <FormMiPassword />
      </div>
    </div>
  );
}
