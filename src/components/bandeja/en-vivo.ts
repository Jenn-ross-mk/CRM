'use client';

import type { RealtimeChannel } from '@supabase/supabase-js';
import { useRouter } from 'next/navigation';
import { useEffect } from 'react';
import { crearClienteNavegador } from '@/lib/supabase/client';

/**
 * Mantiene la bandeja al día sin recargar: cuando entra o sale un mensaje, se agrega una nota interna o cambia un lead
 * (asignación, estado, ficha), vuelve a pedir los datos al servidor (Supabase Realtime + router.refresh).
 * Solo llegan los cambios de los leads que el usuario puede ver (RLS). Varios cambios seguidos
 * se juntan en una sola actualización.
 */
export function useBandejaEnVivo() {
  const router = useRouter();

  useEffect(() => {
    const supabase = crearClienteNavegador();
    let canal: RealtimeChannel | null = null;
    let vigente = true;
    let espera: ReturnType<typeof setTimeout> | null = null;

    const actualizar = () => {
      if (espera) clearTimeout(espera);
      espera = setTimeout(() => router.refresh(), 400);
    };

    supabase.auth.getSession().then(({ data }) => {
      if (!vigente) return;
      if (data.session) supabase.realtime.setAuth(data.session.access_token);
      canal = supabase
        .channel('bandeja-en-vivo')
        .on('postgres_changes', { event: '*', schema: 'public', table: 'mensajes' }, actualizar)
        .on('postgres_changes', { event: '*', schema: 'public', table: 'leads' }, actualizar)
        .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'notas' }, actualizar)
        .subscribe();
    });

    return () => {
      vigente = false;
      if (espera) clearTimeout(espera);
      if (canal) supabase.removeChannel(canal);
    };
  }, [router]);
}
