-- Parte 24: arreglos de la revisión (errores medios).
--   1. Vista bandeja: además de qué tipo de autor escribió el último mensaje, quién fue (para mostrar "Vos:" solo
--      cuando lo escribió uno mismo y el nombre del vendedor cuando fue otro).
--   2. reasignar_lead: asignar o reasignar en una sola operación, con las mismas reglas que la pantalla
--      (usuario activo; el supervisor solo dentro de sus sucursales). Si algo falla, no queda nada a medias.
--   3. agregar_dato_venta: agrega un dato a la venta sin pisar lo que otro haya agregado al mismo tiempo.
--   4. Ventas cargadas a mano: el supervisor también puede borrar las de sus sucursales.
--   5. Test drive: un mismo vehículo no puede tener dos turnos vigentes en la misma sucursal, día y hora
--      (vale para pedir, aprobar y reagendar, aunque dos personas lo hagan al mismo tiempo).
--   6. Chats cerrados: no se les puede escribir (primero hay que reabrirlos). Las notas internas sí.
--   7. Siempre tiene que quedar al menos un administrador activo.
--   8. Permisos de lectura: cada uno ve las ventas y agendamientos que le corresponden (admin: todo; supervisor:
--      sus sucursales; vendedor: lo suyo y lo de sus leads). El email y el teléfono de los usuarios los ve solo el
--      admin (y cada uno los suyos). Para el ranking y los horarios ocupados de test drive hay consultas propias
--      que devuelven solo lo necesario (cantidades y horarios, sin datos de clientes).
--   9. Teléfonos: una función que los lleva a un formato único, para encontrar al mismo cliente aunque se haya
--      escrito el número de otra forma (con 0, con 15, con +54 9…). La usa la carga manual de leads.
--  10. Horarios: un vendedor no puede tener dos horarios superpuestos el mismo día.
--
-- Resultado esperado: "Success. No rows returned".

-- 1. Vista bandeja con el autor del último mensaje.
drop view public.bandeja;

create view public.bandeja with (security_invoker = true) as
select l.*,
       coalesce(nullif(l.nombre_cliente, ''), nullif(c.nombre_perfil, ''), c.telefono, c.canal_id) as nombre,
       c.canal,
       c.canal_id,
       c.nombre_perfil,
       coalesce(c.telefono, case when c.canal = 'whatsapp' then c.canal_id end) as telefono,
       e.orden   as etapa_orden,
       m.contenido  as ultimo_texto,
       m.tipo       as ultimo_tipo,
       m.direccion  as ultima_direccion,
       m.autor_tipo as ultimo_autor_tipo,
       m.autor_usuario_id as ultimo_autor_usuario_id
from public.leads l
join public.contactos c on c.id = l.contacto_id
left join public.etapas_pipeline e on e.id = l.etapa_id
left join lateral (
  select contenido, tipo, direccion, autor_tipo, autor_usuario_id
  from public.mensajes
  where lead_id = l.id
  order by creado_en desc, id desc
  limit 1
) m on true;

revoke all on public.bandeja from anon;
grant select on public.bandeja to authenticated;

-- 2. Asignar o reasignar una conversación (admin o supervisor).
create or replace function public.reasignar_lead(p_lead_id bigint, p_vendedor_id bigint)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_yo      bigint := public.mi_usuario_id();
  v_yo_nom  text;
  v_actual  bigint;
  v_destino record;
begin
  if not public.es_gestion() then
    raise exception 'No tenés permisos para reasignar conversaciones.';
  end if;
  if not public.puede_ver_lead(p_lead_id) then
    raise exception 'No se encontró la conversación.';
  end if;

  select vendedor_id into v_actual from public.leads where id = p_lead_id for update;

  select id, nombre, rol, activo, sucursal_id into v_destino from public.usuarios where id = p_vendedor_id;
  if not found or not v_destino.activo then
    raise exception 'Ese usuario no está activo.';
  end if;
  if v_destino.rol = 'supervisor' and v_destino.id <> v_yo then
    raise exception 'Solo se puede asignar a un vendedor, a un administrador o a vos mismo.';
  end if;
  if not public.es_admin() and v_destino.id <> v_yo
     and (v_destino.sucursal_id is null or v_destino.sucursal_id not in (select public.mis_sucursales())) then
    raise exception 'Solo podés asignar a vendedores de tus sucursales.';
  end if;
  if v_actual = p_vendedor_id then
    raise exception 'La conversación ya está asignada a %.', v_destino.nombre;
  end if;

  update public.leads
     set vendedor_id = p_vendedor_id,
         estado      = case when estado in ('en_conversacion', 'en_cola', 'asignacion_manual') then 'derivado' else estado end,
         derivado_en = coalesce(derivado_en, now())
   where id = p_lead_id;

  insert into public.asignaciones (lead_id, vendedor_id, motivo, asignado_por)
  values (p_lead_id, p_vendedor_id, case when v_actual is null then 'manual' else 'reasignacion' end, v_yo);

  select nombre into v_yo_nom from public.usuarios where id = v_yo;
  insert into public.lead_historial (lead_id, tipo, descripcion, usuario_id)
  values (p_lead_id, 'asignacion',
          case when v_actual is null then 'Asignado' else 'Reasignado' end || ' a ' || v_destino.nombre || ' por ' || v_yo_nom,
          v_yo);
  return v_destino.nombre;
end;
$$;
revoke execute on function public.reasignar_lead(bigint, bigint) from public, anon;
grant execute on function public.reasignar_lead(bigint, bigint) to authenticated;

-- 3. Agregar un dato a una venta en una sola operación (con los permisos de quien la llama).
create or replace function public.agregar_dato_venta(p_venta_id bigint, p_campo text, p_valor text)
returns void language plpgsql set search_path = public as $$
begin
  if coalesce(trim(p_campo), '') = '' or coalesce(trim(p_valor), '') = '' then
    raise exception 'Completá el campo y el valor.';
  end if;
  update public.ventas
     set datos_extra = coalesce(datos_extra, '[]'::jsonb) || jsonb_build_array(jsonb_build_object('k', trim(p_campo), 'v', trim(p_valor)))
   where id = p_venta_id;
  if not found then
    raise exception 'No se encontró la venta o no tenés permiso para modificarla.';
  end if;
end;
$$;
revoke execute on function public.agregar_dato_venta(bigint, text, text) from public, anon;
grant execute on function public.agregar_dato_venta(bigint, text, text) to authenticated;

-- 4. Borrar ventas: admin, todas; supervisor, las de sus sucursales; vendedor, solo las generadas desde sus leads.
drop policy if exists ventas_baja on public.ventas;
create policy ventas_baja on public.ventas for delete to authenticated using (
  public.es_admin()
  or (public.mi_rol() = 'supervisor' and sucursal_id in (select public.mis_sucursales()))
  or (vendedor_id = public.mi_usuario_id() and lead_id is not null)
);

-- 5. Un vehículo, un turno vigente por sucursal, día y hora.
create or replace function public.turnos_sin_superposicion()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.tipo <> 'test_drive' or new.estado not in ('pendiente', 'aprobado') then
    return new;
  end if;
  -- Dos pedidos del mismo turno al mismo tiempo: el segundo espera al primero y después ve que ya está tomado.
  perform pg_advisory_xact_lock(hashtext('test_drive|' || coalesce(new.sucursal_id, 0) || '|' || coalesce(lower(new.vehiculo), '') || '|' || extract(epoch from new.fecha_hora)));
  if exists (
    select 1 from public.turnos t
    where t.id <> new.id and t.tipo = 'test_drive' and t.estado in ('pendiente', 'aprobado')
      and t.sucursal_id is not distinct from new.sucursal_id
      and lower(coalesce(t.vehiculo, '')) = lower(coalesce(new.vehiculo, ''))
      and t.fecha_hora = new.fecha_hora
  ) then
    raise exception 'Ese vehículo ya tiene un test drive en ese horario en la sucursal. Elegí otro horario.';
  end if;
  return new;
end;
$$;

drop trigger if exists turnos_sin_superposicion on public.turnos;
create trigger turnos_sin_superposicion
before insert or update of fecha_hora, vehiculo, sucursal_id, estado, tipo on public.turnos
for each row execute function public.turnos_sin_superposicion();

-- 6. No se le escribe a un chat cerrado.
create or replace function public.mensajes_chat_abierto()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.direccion = 'saliente' and new.autor_tipo = 'vendedor'
     and exists (select 1 from public.leads where id = new.lead_id and estado = 'cerrado') then
    raise exception 'El chat está cerrado. Reabrilo para volver a escribirle al cliente.';
  end if;
  return new;
end;
$$;

drop trigger if exists mensajes_chat_abierto on public.mensajes;
create trigger mensajes_chat_abierto
before insert on public.mensajes
for each row execute function public.mensajes_chat_abierto();

-- 7. Al menos un administrador activo: un cambio que deja sin administradores (de rol, de baja o borrado) no se guarda.
create or replace function public.mantener_un_admin()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from antes where rol = 'admin' and activo)
     and not exists (select 1 from public.usuarios where rol = 'admin' and activo) then
    raise exception 'Tiene que quedar al menos un administrador activo.';
  end if;
  return null;
end;
$$;

drop trigger if exists usuarios_un_admin on public.usuarios;
drop trigger if exists usuarios_un_admin_cambio on public.usuarios;
create trigger usuarios_un_admin_cambio
after update on public.usuarios referencing old table as antes
for each statement execute function public.mantener_un_admin();

drop trigger if exists usuarios_un_admin_baja on public.usuarios;
create trigger usuarios_un_admin_baja
after delete on public.usuarios referencing old table as antes
for each statement execute function public.mantener_un_admin();

-- 8. Permisos de lectura.
drop policy if exists ventas_lectura on public.ventas;
create policy ventas_lectura on public.ventas for select to authenticated using (
  public.es_admin()
  or vendedor_id = public.mi_usuario_id()
  or (public.mi_rol() = 'supervisor' and sucursal_id in (select public.mis_sucursales()))
  or (lead_id is not null and public.puede_ver_lead(lead_id))
);

drop policy if exists turnos_lectura on public.turnos;
create policy turnos_lectura on public.turnos for select to authenticated using (
  public.es_admin()
  or vendedor_id = public.mi_usuario_id()
  or (public.mi_rol() = 'supervisor' and sucursal_id in (select public.mis_sucursales()))
  or (lead_id is not null and public.puede_ver_lead(lead_id))
);

drop policy if exists usuarios_lectura on public.usuarios;
create policy usuarios_lectura on public.usuarios for select to authenticated using (
  public.es_admin() or auth_id = auth.uid()
);

-- El equipo, sin email ni teléfono: nombres, fotos, roles y sucursales para listas, chats y ranking.
-- Lee la tabla con los permisos del dueño de la vista, por eso devuelve solo estas columnas.
drop view if exists public.equipo;
create view public.equipo as
select id, nombre, foto_url, rol, sucursal_id, sector, estado, activo, creado_en
from public.usuarios
where public.mi_usuario_id() is not null;
revoke all on public.equipo from anon;
grant select on public.equipo to authenticated;

-- Ranking: cantidad de ventas por vendedor, sucursal y sector, entre dos fechas (sin datos de clientes ni montos).
create or replace function public.ranking_ventas(p_desde date default null, p_hasta date default null)
returns table (vendedor_id bigint, sucursal_id bigint, sector text, ventas bigint)
language sql stable security definer set search_path = public as $$
  select v.vendedor_id, v.sucursal_id, v.sector, count(*)
  from public.ventas v
  where public.mi_usuario_id() is not null
    and v.vendedor_id is not null
    and (p_desde is null or v.fecha >= p_desde)
    and (p_hasta is null or v.fecha < p_hasta)
  group by v.vendedor_id, v.sucursal_id, v.sector
$$;
revoke execute on function public.ranking_ventas(date, date) from public, anon;
grant execute on function public.ranking_ventas(date, date) to authenticated;

-- Horarios de test drive ya tomados desde un momento (sin datos de clientes): para no pedir uno ocupado.
create or replace function public.test_drives_ocupados(p_desde timestamptz)
returns table (id bigint, sucursal_id bigint, vehiculo text, fecha_hora timestamptz, estado text)
language sql stable security definer set search_path = public as $$
  select t.id, t.sucursal_id, t.vehiculo, t.fecha_hora, t.estado
  from public.turnos t
  where public.mi_usuario_id() is not null
    and t.tipo = 'test_drive' and t.estado <> 'rechazado' and t.fecha_hora >= p_desde
  order by t.fecha_hora, t.id
$$;
revoke execute on function public.test_drives_ocupados(timestamptz) from public, anon;
grant execute on function public.test_drives_ocupados(timestamptz) to authenticated;

-- 9. Teléfono en formato único: los 10 dígitos de característica + número, sin 0, sin 15 y sin +54 9.
create or replace function public.telefono_normalizado(p_telefono text)
returns text language plpgsql immutable set search_path = public as $$
declare
  d text := regexp_replace(coalesce(p_telefono, ''), '\D', '', 'g');
  i int;
begin
  if d like '54%' and length(d) >= 12 then d := substr(d, 3); end if;
  if d like '9%' and length(d) = 11 then d := substr(d, 2); end if;
  if d like '0%' then d := substr(d, 2); end if;
  -- Celular escrito a la antigua: característica (2 a 4 dígitos) + 15 + número.
  if length(d) = 12 then
    for i in 3..5 loop
      if substr(d, i, 2) = '15' then
        d := substr(d, 1, i - 1) || substr(d, i + 2);
        exit;
      end if;
    end loop;
  end if;
  return nullif(right(d, 10), '');
end;
$$;

-- Leads de un cliente buscando por teléfono en todos sus contactos (WhatsApp, teléfono, presencial…). Solo para el servidor.
create or replace function public.leads_por_telefono(p_telefono text)
returns table (lead_id bigint, contacto_id bigint, estado text, creado_en timestamptz)
language sql stable security definer set search_path = public as $$
  select l.id, l.contacto_id, l.estado, l.creado_en
  from public.contactos c
  join public.leads l on l.contacto_id = c.id
  where length(public.telefono_normalizado(p_telefono)) = 10
    and public.telefono_normalizado(p_telefono) in (
      public.telefono_normalizado(c.telefono),
      -- Messenger, Instagram y la web identifican al cliente con un número que no es un teléfono.
      case when c.canal not in ('messenger', 'instagram', 'web', 'marketplace') then public.telefono_normalizado(c.canal_id) end)
  order by l.creado_en desc, l.id desc
$$;
revoke execute on function public.leads_por_telefono(text) from public, anon, authenticated;

-- 10. Horarios: un vendedor no puede tener dos horarios que se superpongan el mismo día (se cargarían repetidos).
create or replace function public.horarios_sin_superposicion()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform pg_advisory_xact_lock(hashtext('horario|' || new.usuario_id || '|' || new.fecha));
  if exists (
    select 1 from public.horarios_vendedor h
    where h.id <> new.id and h.usuario_id = new.usuario_id and h.fecha = new.fecha
      and h.hora_desde < new.hora_hasta and new.hora_desde < h.hora_hasta
  ) then
    raise exception 'El vendedor ya tiene un horario que se superpone el %. Borralo o elegí otro horario.', to_char(new.fecha, 'DD/MM/YYYY');
  end if;
  return new;
end;
$$;

drop trigger if exists horarios_sin_superposicion on public.horarios_vendedor;
create trigger horarios_sin_superposicion
before insert or update of usuario_id, fecha, hora_desde, hora_hasta on public.horarios_vendedor
for each row execute function public.horarios_sin_superposicion();
