'use client';

import { useRef } from 'react';
import { cambiarMiFoto } from '@/app/acciones/auth';
import { Avatar, Toast, useAccion } from '@/components/ui';
import { crearClienteNavegador } from '@/lib/supabase/client';
import type { Resultado } from '@/lib/tipos';

const LADO = 400; // la foto se guarda cuadrada de 400 × 400 px (se ve nítida y pesa poco)

/** Recorta la foto al centro en un cuadrado y la achica a JPG, para que suba rápido y se vea igual en todos lados. */
async function fotoCuadrada(archivo: File): Promise<Blob | null> {
  const imagen = await createImageBitmap(archivo);
  const lado = Math.min(imagen.width, imagen.height);
  const lienzo = document.createElement('canvas');
  lienzo.width = LADO;
  lienzo.height = LADO;
  const ctx = lienzo.getContext('2d');
  if (!ctx) return null;
  ctx.fillStyle = '#FFFFFF';
  ctx.fillRect(0, 0, LADO, LADO);
  ctx.drawImage(imagen, (imagen.width - lado) / 2, (imagen.height - lado) / 2, lado, lado, 0, 0, LADO, LADO);
  imagen.close();
  return new Promise((listo) => lienzo.toBlob(listo, 'image/jpeg', 0.88));
}

async function subirFoto(usuarioId: number, archivo: File): Promise<Resultado> {
  if (!archivo.type.startsWith('image/')) return { ok: false, error: 'Elegí una foto (JPG, PNG o WEBP).' };
  const foto = await fotoCuadrada(archivo).catch(() => null);
  if (!foto) return { ok: false, error: 'No se pudo leer la foto. Probá con otra.' };
  const supabase = crearClienteNavegador();
  const ruta = `${usuarioId}/${Date.now()}.jpg`;
  const { error } = await supabase.storage.from('perfiles').upload(ruta, foto, { contentType: 'image/jpeg' });
  if (error) return { ok: false, error: `No se pudo subir la foto: ${error.message}` };
  return cambiarMiFoto(supabase.storage.from('perfiles').getPublicUrl(ruta).data.publicUrl);
}

/** Foto de perfil propia: se ve en el menú, en el chat, en la lista de usuarios y en el podio de ventas. */
export function FormMiFoto({ usuarioId, nombre, foto }: { usuarioId: number; nombre: string; foto: string | null }) {
  const elegir = useRef<HTMLInputElement>(null);
  const accion = useAccion();
  return (
    <div className="cuenta-foto">
      <div className="cuenta-foto-img"><Avatar nombre={nombre} foto={foto} /></div>
      <div className="cuenta-foto-acciones">
        <button type="button" className="alert-btn" disabled={accion.pendiente} onClick={() => elegir.current?.click()}>
          {accion.pendiente ? 'Guardando…' : foto ? 'Cambiar foto' : 'Subir foto'}
        </button>
        {foto && (
          <button type="button" className="btn-link" disabled={accion.pendiente} onClick={() => accion.ejecutar(() => cambiarMiFoto(null))}>Quitar foto</button>
        )}
        <input ref={elegir} type="file" hidden accept="image/jpeg,image/png,image/webp"
          onChange={(e) => { const a = e.target.files?.[0]; e.target.value = ''; if (a) accion.ejecutar(() => subirFoto(usuarioId, a)); }} />
      </div>
      <Toast resultado={accion.resultado} />
    </div>
  );
}
