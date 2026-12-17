-- Parte 21: arreglos de las fallas graves de la revisión del 17/12.
--   1. La cola de leads se procesa sola cada 5 minutos (antes nada la ejecutaba y los leads quedaban en cola para siempre).
--   2. El estado del vendedor cuenta para asignar: "Desconectado" no recibe leads; "Ocupado" recibe solo si no hay nadie "Activo".
--      Cuando un vendedor pasa a Activo u Ocupado se procesa la cola en el momento.
--   3. Cambiar la etapa de un lead es una sola operación: si no se puede crear o borrar la venta, la etapa no cambia.
--      El supervisor puede borrar la venta que se generó desde un lead de sus sucursales.
--   4. Envío a WhatsApp de lo que escribe el vendedor desde el CRM (texto y plantilla de seguimiento): n8n toma
--      los mensajes pendientes con crm_tomar_envios() y marca el resultado con bot_marcar_envio().
--
-- Resultado esperado: una fila con un número (el id de la tarea programada).

-- ---------------------------------------------------------------
-- 2. Asignación: en horario y no desconectado; primero los Activos.
-- ---------------------------------------------------------------
create or replace function public.asignar_vendedor(p_lead_id bigint) returns bigint
language plpgsql as $$
declare
  v_sucursal  bigint;
  v_sector    text;
  v_vendedor  bigint;
  v_ahora     timestamp := now() at time zone 'America/Argentina/Buenos_Aires';
begin
  select sucursal_id, sector into v_sucursal, v_sector from leads where id = p_lead_id;
  if not found then raise exception 'No existe el lead %', p_lead_id; end if;
  if v_sucursal is null or v_sector is null then
    raise exception 'El lead % no tiene sucursal o sector cargado', p_lead_id;
  end if;

  perform pg_advisory_xact_lock(hashtext(v_sucursal::text || '-' || v_sector));

  select u.id into v_vendedor
  from usuarios u
  where u.rol = 'vendedor' and u.activo
    and u.estado <> 'desconectado'
    and u.sucursal_id = v_sucursal
    and u.sector = v_sector
    and exists (
      select 1 from horarios_vendedor h
      where h.usuario_id = u.id
        and h.fecha = v_ahora::date
        and v_ahora::time >= h.hora_desde
        and v_ahora::time <  h.hora_hasta)
  order by
    (u.estado = 'ocupado') asc,
    (select count(*) from asignaciones a
      where a.vendedor_id = u.id
        and (a.asignado_en at time zone 'America/Argentina/Buenos_Aires')::date = v_ahora::date) asc,
    (select max(a.asignado_en) from asignaciones a where a.vendedor_id = u.id) asc nulls first,
    u.id asc
  limit 1;

  if v_vendedor is null then
    update leads set estado = 'en_cola' where id = p_lead_id and estado is distinct from 'en_cola';
    return null;
  end if;

  update leads set vendedor_id = v_vendedor, estado = 'derivado', derivado_en = now() where id = p_lead_id;
  insert into asignaciones (lead_id, vendedor_id, motivo) values (p_lead_id, v_vendedor, 'automatica');
  insert into lead_historial (lead_id, tipo, descripcion)
  select p_lead_id, 'asignacion', 'Asignado automáticamente a ' || nombre from usuarios where id = v_vendedor;
  return v_vendedor;
end;
$$;
revoke execute on function public.asignar_vendedor(bigint) from public, anon, authenticated;

-- El vendedor que elegiría asignar_vendedor, sin asignar nada (lo usa el modo prueba del bot).
create or replace function public.bot_elegir_vendedor(p_sucursal bigint, p_sector text)
returns bigint language sql stable security definer set search_path = public as $$
  with ahora as (select now() at time zone 'America/Argentina/Buenos_Aires' as t)
  select u.id
  from public.usuarios u, ahora
  where u.rol = 'vendedor' and u.activo and u.estado <> 'desconectado'
    and u.sucursal_id = p_sucursal and u.sector = p_sector
    and exists (select 1 from public.horarios_vendedor h
                where h.usuario_id = u.id and h.fecha = ahora.t::date
                  and ahora.t::time >= h.hora_desde and ahora.t::time < h.hora_hasta)
  order by
    (u.estado = 'ocupado') asc,
    (select count(*) from public.asignaciones a
      where a.vendedor_id = u.id and (a.asignado_en at time zone 'America/Argentina/Buenos_Aires')::date = ahora.t::date) asc,
    (select max(a.asignado_en) from public.asignaciones a where a.vendedor_id = u.id) asc nulls first,
    u.id asc
  limit 1
$$;

-- ---------------------------------------------------------------
-- 1. Cola: un lead con datos incompletos no frena a los demás.
-- ---------------------------------------------------------------
create or replace function public.procesar_cola() returns integer
language plpgsql security definer set search_path = public as $$
declare r record; asignados integer := 0;
begin
  for r in select id from leads where estado = 'en_cola' order by creado_en loop
    begin
      if asignar_vendedor(r.id) is not null then asignados := asignados + 1; end if;
    exception when others then
      -- Sin sucursal o sector no se puede asignar solo: pasa a asignación manual para que lo vea un administrador.
      update leads set estado = 'asignacion_manual' where id = r.id;
      insert into lead_historial (lead_id, tipo, descripcion)
      values (r.id, 'sistema', 'No se pudo asignar desde la cola: ' || sqlerrm || '. Pasó a asignación manual.');
    end;
  end loop;
  return asignados;
end;
$$;
revoke execute on function public.procesar_cola() from public, anon, authenticated;

-- Al pasar a Activo u Ocupado, el vendedor recibe en el momento lo que estaba esperando en la cola.
create or replace function public.cambiar_mi_estado(p_estado text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_estado not in ('activo', 'ocupado', 'desconectado') then
    raise exception 'Estado inválido: %', p_estado;
  end if;
  update public.usuarios set estado = p_estado where id = public.mi_usuario_id();
  if p_estado <> 'desconectado' and public.mi_rol() = 'vendedor' then
    perform public.procesar_cola();
  end if;
end;
$$;
revoke execute on function public.cambiar_mi_estado(text) from public, anon;
grant execute on function public.cambiar_mi_estado(text) to authenticated;

create extension if not exists pg_cron with schema pg_catalog;

-- ---------------------------------------------------------------
-- 3. Cambio de etapa y venta en una sola operación.
-- ---------------------------------------------------------------
drop policy if exists ventas_baja on public.ventas;
create policy ventas_baja on public.ventas for delete to authenticated using (
  public.es_admin()
  or (vendedor_id = public.mi_usuario_id() and lead_id is not null)
  or (public.mi_rol() = 'supervisor' and lead_id is not null and sucursal_id in (select public.mis_sucursales()))
);

-- Corre con los permisos de quien la llama (security invoker): si algo no se puede hacer, no se guarda nada.
-- Devuelve 'venta' si quedó registrada una venta nueva; si no, 'ok'.
create or replace function public.cambiar_etapa_lead(p_lead_id bigint, p_orden integer)
returns text language plpgsql set search_path = public as $$
declare
  v_lead   record;
  v_etapa  bigint;
  v_final  integer;
begin
  select id, nombre, vehiculo_interes, vendedor_id, sucursal_id, sector, etapa_id
    into v_lead from public.bandeja where id = p_lead_id;
  if not found then raise exception 'No se encontró el lead.'; end if;

  select id into v_etapa from public.etapas_pipeline where sector = v_lead.sector and orden = p_orden;
  if v_etapa is null then
    raise exception 'Este lead no tiene un sector con pipeline (convencional o plan de ahorro).';
  end if;
  select max(orden) into v_final from public.etapas_pipeline where sector = v_lead.sector;

  update public.leads set etapa_id = v_etapa where id = p_lead_id;
  if not found then raise exception 'No tenés permiso para cambiar la etapa de este lead.'; end if;

  if p_orden = v_final then
    if exists (select 1 from public.ventas where lead_id = p_lead_id) then return 'ok'; end if;
    insert into public.ventas (cliente_nombre, vehiculo, vendedor_id, sucursal_id, sector, lead_id)
    values (v_lead.nombre, coalesce(nullif(trim(v_lead.vehiculo_interes), ''), 'A definir'),
            coalesce(v_lead.vendedor_id, public.mi_usuario_id()), v_lead.sucursal_id, v_lead.sector, p_lead_id);
    return 'venta';
  end if;

  delete from public.ventas where lead_id = p_lead_id;
  if exists (select 1 from public.ventas where lead_id = p_lead_id) then
    raise exception 'No tenés permiso para borrar la venta de este lead. Pedíselo a un administrador.';
  end if;
  return 'ok';
end;
$$;
revoke execute on function public.cambiar_etapa_lead(bigint, integer) from public, anon;
grant execute on function public.cambiar_etapa_lead(bigint, integer) to authenticated;

-- ---------------------------------------------------------------
-- 4. Envío a WhatsApp de los mensajes del vendedor.
-- ---------------------------------------------------------------
-- Estado nuevo 'enviando': n8n ya tomó el mensaje (así nunca se manda dos veces).
-- (Se borra el control de estados que haya, se llame como se llame, y se crea el nuevo.)
do $$
declare r record;
begin
  for r in select conname from pg_constraint
            where conrelid = 'public.mensajes'::regclass and contype = 'c'
              and pg_get_constraintdef(oid) like '%estado_envio%'
  loop
    execute format('alter table public.mensajes drop constraint %I', r.conname);
  end loop;
end $$;
alter table public.mensajes add constraint mensajes_estado_envio_check
  check (estado_envio in ('pendiente', 'enviando', 'enviado', 'entregado', 'leido', 'fallido'));
-- Cuándo lo tomó n8n para enviarlo.
alter table public.mensajes add column if not exists envio_tomado_en timestamptz;

-- Número de WhatsApp para enviar: 54 + área + número (10 dígitos), como lo usa el bot. Null si no se puede armar.
create or replace function public.numero_whatsapp(p_numero text)
returns text language sql immutable as $$
  select case
    when d ~ '^549\d{10}$' then '54' || substr(d, 4)
    when d ~ '^54\d{10}$'  then d
    when d ~ '^0?\d{10}$'  then '54' || right(d, 10)
  end
  from (select regexp_replace(coalesce(p_numero, ''), '\D', '', 'g') as d) x
$$;

-- Toma los mensajes del vendedor pendientes de envío (uno en particular o todos) y los pasa a 'enviando'.
-- Los que no se pueden mandar quedan 'fallido' y no se devuelven:
--   · más de un día esperando, o más de 15 minutos 'enviando' (n8n se cortó a mitad del envío);
--   · el cliente no tiene un número de WhatsApp válido.
create or replace function public.crm_tomar_envios(p_mensaje_id bigint default null)
returns table (mensaje_id bigint, tipo text, contenido text, para text)
language plpgsql security definer set search_path = public as $$
begin
  update public.mensajes m set estado_envio = 'fallido'
   where m.autor_tipo = 'vendedor'
     and ((m.estado_envio = 'pendiente' and m.creado_en < now() - interval '1 day')
       or (m.estado_envio = 'enviando' and m.envio_tomado_en < now() - interval '15 minutes'));

  return query
  with elegidos as (
    select m.id
      from public.mensajes m
     where m.autor_tipo = 'vendedor' and m.direccion = 'saliente' and m.estado_envio = 'pendiente'
       and (p_mensaje_id is null or m.id = p_mensaje_id)
     order by m.id
     limit 50
     for update skip locked
  ), destino as (
    select e.id,
           public.numero_whatsapp(case when c.canal = 'whatsapp' then c.canal_id else coalesce(c.telefono, c.canal_id) end) as para
      from elegidos e
      join public.mensajes m on m.id = e.id
      join public.leads l on l.id = m.lead_id
      join public.contactos c on c.id = l.contacto_id
  ), marcados as (
    update public.mensajes m
       set estado_envio = case when d.para is null then 'fallido' else 'enviando' end,
           envio_tomado_en = now()
      from destino d
     where m.id = d.id
    returning m.id, m.tipo, m.contenido, d.para
  )
  select k.id, k.tipo, k.contenido, k.para
    from marcados k
   where k.para is not null
   order by k.id;
end;
$$;
revoke execute on function public.crm_tomar_envios(bigint) from public, anon, authenticated;
grant execute on function public.crm_tomar_envios(bigint) to service_role;

-- Marca el resultado del envío. Acepta mensajes 'pendiente' (los del bot) y 'enviando' (los del vendedor).
create or replace function public.bot_marcar_envio(
  p_mensaje_id bigint, p_estado text, p_canal_mensaje_id text default null)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if p_estado not in ('enviado', 'fallido') then
    raise exception 'estado inválido: %', p_estado;
  end if;

  update public.mensajes
     set estado_envio = p_estado,
         canal_mensaje_id = coalesce(nullif(trim(p_canal_mensaje_id), ''), canal_mensaje_id)
   where id = p_mensaje_id
     and direccion = 'saliente'
     and estado_envio in ('pendiente', 'enviando');

  return found;
end;
$$;
revoke execute on function public.bot_marcar_envio(bigint, text, text) from public, anon, authenticated;
grant execute on function public.bot_marcar_envio(bigint, text, text) to service_role;

-- Los mensajes del vendedor que quedaron esperando (de antes de este arreglo) se dan por no enviados:
-- pasaron más de 24 horas y WhatsApp ya no los aceptaría.
update public.mensajes set estado_envio = 'fallido'
 where autor_tipo = 'vendedor' and estado_envio = 'pendiente' and creado_en < now() - interval '1 day';

-- 1. Revisar la cola cada 5 minutos (reemplaza la tarea si ya existe).
select cron.schedule('procesar-cola-leads', '*/5 * * * *', 'select public.procesar_cola()');
