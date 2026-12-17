'use server';

import { headers } from 'next/headers';
import { redirect } from 'next/navigation';
import { crearClienteServidor } from '@/lib/supabase/server';
import { rutaInicio } from '@/lib/sesion';
import { refresh } from 'next/cache';
import { contexto, error, ok } from '@/lib/acciones';
import type { Resultado } from '@/lib/tipos';

export async function iniciarSesion(_prev: string | null, formData: FormData): Promise<string | null> {
  const email = String(formData.get('email') ?? '').trim();
  const password = String(formData.get('password') ?? '');
  if (!email || !password) return 'Ingresá tu email y contraseña.';

  const supabase = await crearClienteServidor();
  const { data, error } = await supabase.auth.signInWithPassword({ email, password });
  if (error || !data.user) return 'Email o contraseña incorrectos.';

  const { data: usuario } = await supabase.from('usuarios').select('activo, rol').eq('auth_id', data.user.id).maybeSingle<{ activo: boolean; rol: string }>();
  if (!usuario || !usuario.activo) {
    await supabase.auth.signOut();
    return usuario ? 'Tu usuario está dado de baja. Contactá a un administrador.' : 'Tu cuenta no está vinculada a ningún usuario del CRM. Contactá a un administrador.';
  }
  // El vendedor que entra queda "Activo": empieza a recibir leads (y lo que esperaba en la cola) si está en su horario.
  if (usuario.rol === 'vendedor') await supabase.rpc('cambiar_mi_estado', { p_estado: 'activo' });
  redirect(rutaInicio());
}

export async function cerrarSesion() {
  const supabase = await crearClienteServidor();
  // Al salir deja de recibir leads (solo cambia algo si es vendedor).
  await supabase.rpc('cambiar_mi_estado', { p_estado: 'desconectado' });
  await supabase.auth.signOut();
  redirect('/login');
}

export async function solicitarRecuperacion(email: string): Promise<string> {
  const supabase = await crearClienteServidor();
  const h = await headers();
  const base = process.env.NEXT_PUBLIC_SITE_URL ?? `${h.get('x-forwarded-proto') ?? 'http'}://${h.get('x-forwarded-host') ?? h.get('host')}`;
  if (!email) return 'Escribí tu email arriba y volvé a tocar este enlace.';
  // Supabase responde igual exista o no el email (no revela usuarios); un error es siempre un problema de envío.
  const { error } = await supabase.auth.resetPasswordForEmail(email.trim(), { redirectTo: `${base}/restablecer` });
  if (error) {
    if (error.code === 'over_email_send_rate_limit') return 'Se alcanzó el límite de correos por hora. Probá de nuevo más tarde.';
    if (error.code === 'email_address_not_authorized') return 'El servidor de correo no tiene permitido enviar a este email. Contactá a un administrador.';
    return `No se pudo enviar el correo: ${error.message}`;
  }
  return 'Si el email está registrado, te enviamos un enlace para restablecer la contraseña.';
}

/** Cambia la contraseña del usuario logueado. */
export async function cambiarMiPassword(fd: FormData): Promise<Resultado> {
  const password = String(fd.get('password') ?? '');
  if (password.length < 8) return error('La contraseña debe tener al menos 8 caracteres.');
  if (password !== String(fd.get('confirmar') ?? '')) return error('Las contraseñas no coinciden.');
  const supabase = await crearClienteServidor();
  const { error: e } = await supabase.auth.updateUser({ password });
  if (e) return error(e.code === 'same_password' ? 'La contraseña nueva tiene que ser distinta de la actual.' : e);
  return ok('Contraseña cambiada. La próxima vez entrá con la nueva.');
}

/** Carpeta pública de fotos de perfil: perfiles/<id del usuario>/<archivo>. */
const CARPETA_PERFILES = '/storage/v1/object/public/perfiles/';

/**
 * Guarda (o quita, con null) la foto de perfil del usuario logueado. La foto ya se subió desde el navegador a su carpeta;
 * la base de datos (cambiar_mi_foto) revisa que sea de esa carpeta. La foto anterior se borra para no acumular archivos.
 */
export async function cambiarMiFoto(url: string | null): Promise<Resultado> {
  const { supabase, usuario } = await contexto();
  const { error: e } = await supabase.rpc('cambiar_mi_foto', { p_url: url });
  if (e) return error(e);
  const anterior = usuario.foto_url?.split(CARPETA_PERFILES)[1];
  if (anterior && anterior !== url?.split(CARPETA_PERFILES)[1] && anterior.startsWith(`${usuario.id}/`)) {
    await supabase.storage.from('perfiles').remove([anterior]);
  }
  refresh();
  return ok(url ? 'Foto actualizada.' : 'Foto quitada.');
}
