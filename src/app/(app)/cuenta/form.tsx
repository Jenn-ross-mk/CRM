'use client';

import { useRef } from 'react';
import { cambiarMiPassword } from '@/app/acciones/auth';
import { Toast, useAccion } from '@/components/ui';

/** Cambio de la contraseña propia, estando logueado (no hace falta el email de recuperación). */
export function FormMiPassword() {
  const form = useRef<HTMLFormElement>(null);
  const accion = useAccion();
  return (
    <form ref={form} action={(fd) => accion.ejecutar(() => cambiarMiPassword(fd), (r) => r.ok && form.current?.reset())}>
      <div className="fld" style={{ marginBottom: 9 }}>
        <label htmlFor="password">Contraseña nueva</label>
        <input id="password" name="password" type="password" minLength={8} placeholder="Mínimo 8 caracteres" autoComplete="new-password" required />
      </div>
      <div className="fld">
        <label htmlFor="confirmar">Repetir contraseña nueva</label>
        <input id="confirmar" name="confirmar" type="password" minLength={8} autoComplete="new-password" required />
      </div>
      <button className="alert-btn" style={{ width: '100%', marginTop: 12, padding: '9px 12px' }} disabled={accion.pendiente}>
        {accion.pendiente ? 'Guardando…' : 'Cambiar contraseña'}
      </button>
      <Toast resultado={accion.resultado} />
    </form>
  );
}
