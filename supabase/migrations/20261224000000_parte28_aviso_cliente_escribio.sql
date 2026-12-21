-- =====================================================================
-- Parte 28: aviso en la campanita cuando un cliente vuelve a escribir
-- ---------------------------------------------------------------------
-- Antes: cuando un cliente asignado volvía a escribir, el vendedor solo veía el punto de "no leído" en la bandeja.
-- Ahora: le llega a la campanita "<cliente> te escribió". Un solo aviso por conversación: se avisa con el primer
-- mensaje del cliente después de que el vendedor leyó el chat. Si el cliente manda varios mensajes seguidos
-- (el chat ya está sin leer), no se repite. Sin vendedor asignado no se avisa.
--
-- Se hace en la misma función que marca el chat como no leído (al_guardar_mensaje, Parte 7): ahí se sabe si
-- el chat estaba leído justo antes de este mensaje. El resto de la función queda igual.
-- =====================================================================

alter table public.notificaciones drop constraint if exists notificaciones_tipo_check;
alter table public.notificaciones add constraint notificaciones_tipo_check
  check (tipo in ('lead_asignado', 'lead_no_atendido', 'cliente_escribio'));

create or replace function public.al_guardar_mensaje()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_leido    boolean;
  v_vendedor bigint;
begin
  -- Cómo estaba el chat antes de este mensaje (la fila queda bloqueada: dos mensajes simultáneos no avisan dos veces).
  if new.direccion = 'entrante' and new.autor_tipo = 'cliente' then
    select leido, vendedor_id into v_leido, v_vendedor from public.leads where id = new.lead_id for update;
  end if;

  update public.leads
     set ultimo_mensaje_en  = greatest(ultimo_mensaje_en, new.creado_en),
         leido              = case when new.direccion = 'entrante' then false else leido end,
         modo               = case when new.autor_tipo = 'vendedor' then 'humano' else modo end,
         ultima_interaccion = case when new.autor_tipo = 'cliente' then new.creado_en else ultima_interaccion end,
         ultimo_saliente_en = case when new.direccion = 'saliente' and (new.autor_tipo = 'vendedor' or new.tipo = 'plantilla')
                                   then greatest(coalesce(ultimo_saliente_en, new.creado_en), new.creado_en)
                                   else ultimo_saliente_en end
   where id = new.lead_id;

  if v_leido and v_vendedor is not null then
    insert into public.notificaciones (usuario_id, lead_id, tipo, mensaje)
    select v_vendedor, new.lead_id, 'cliente_escribio', public.nombre_lead(new.lead_id) || ' te escribió'
      from public.usuarios u where u.id = v_vendedor and u.activo;
  end if;
  return new;
end;
$$;
