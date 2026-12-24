-- Parte 31: CRM más simple.
--   1. Reparto sin horarios cargados: solo los botones Activo / Ocupado / Desconectado.
--   2. Chat desatendido: alerta al vendedor a los 15 minutos hábiles y, a los 20, pasa al supervisor.
--   3. "Marcar como vendido" en el chat, en lugar de las etapas del pipeline.

-- ---------------------------------------------------------------
-- 1. Reparto
-- ---------------------------------------------------------------
-- Primero los que están en Activo; si no hay ninguno, los que están en Ocupado. Desconectado nunca recibe.
-- Entre ellos, en ronda: el que menos chats recibió hoy, después el que hace más que no recibe uno.
create or replace function public.elegir_vendedor(p_sucursal bigint, p_sector text, p_excluir bigint[] default '{}')
returns bigint language sql stable security definer set search_path = public as $$
  with ahora as (select now() at time zone 'America/Argentina/Buenos_Aires' as t)
  select u.id
  from public.usuarios u, ahora
  where u.rol = 'vendedor' and u.activo and u.estado in ('activo', 'ocupado')
    and u.sucursal_id = p_sucursal and u.sector = p_sector
    and not (u.id = any (coalesce(p_excluir, '{}')))
  order by
    (u.estado = 'ocupado') asc,
    (select count(*) from public.asignaciones a
      where a.vendedor_id = u.id
        and (a.asignado_en at time zone 'America/Argentina/Buenos_Aires')::date = ahora.t::date) asc,
    (select max(a.asignado_en) from public.asignaciones a where a.vendedor_id = u.id) asc nulls first,
    u.id asc
  limit 1
$$;
revoke execute on function public.elegir_vendedor(bigint, text, bigint[]) from public, anon, authenticated;

-- ---------------------------------------------------------------
-- 2. Chats desatendidos: al supervisor
-- ---------------------------------------------------------------
-- Motivo nuevo de asignación: 'desatendido' (el sistema se lo pasó al supervisor).
alter table public.asignaciones drop constraint if exists asignaciones_motivo_check;
alter table public.asignaciones add constraint asignaciones_motivo_check
  check (motivo in ('automatica', 'reasignacion', 'manual', 'desatendido'));

-- Al supervisor no le llega además el "Te asignaron un lead nuevo": ya recibe el aviso con el motivo.
create or replace function public.notificar_asignacion()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.motivo = 'desatendido' then return new; end if;
  if new.motivo = 'automatica' or new.asignado_por is distinct from new.vendedor_id then
    insert into public.notificaciones (usuario_id, lead_id, tipo, mensaje)
    values (new.vendedor_id, new.lead_id, 'lead_asignado', 'Te asignaron un lead nuevo: ' || public.nombre_lead(new.lead_id));
  end if;
  return new;
end;
$$;

-- Revisa cada 5 minutos los chats que el sistema le asignó a un vendedor y que él todavía no contestó.
-- Los minutos se cuentan solo dentro del horario del sector en la sucursal (minutos_habiles).
--   · 15 minutos: alerta al vendedor (una sola vez).
--   · 20 minutos (con la alerta ya enviada): el chat pasa al supervisor de la sucursal que menos chats recibió hoy;
--     si la sucursal no tiene supervisor, a un administrador.
create or replace function public.vigilar_desatendidos()
returns integer language plpgsql security definer set search_path = public as $$
declare
  r        record;
  v_min    numeric;
  v_sup    bigint;
  v_lead   record;
  v_viejo  text;
  v_cli    text;
  v_cant   integer := 0;
begin
  for r in
    select l.id as lead_id, l.sucursal_id, l.sector, a.id as asig_id, a.vendedor_id, a.asignado_en,
           a.aviso_desatendido_en
    from public.leads l
    cross join lateral (select * from public.asignaciones a where a.lead_id = l.id
                        order by a.asignado_en desc, a.id desc limit 1) a
    join public.usuarios v on v.id = a.vendedor_id and v.rol = 'vendedor'
    where l.estado = 'derivado' and l.vendedor_id = a.vendedor_id
      and a.asignado_por is null
      and a.motivo in ('automatica', 'reasignacion')
      and a.asignado_en > now() - interval '3 days'
      and a.sin_reemplazo_en is null
      and l.sucursal_id is not null and l.sector is not null
      and not exists (select 1 from public.mensajes m
                      where m.lead_id = l.id and m.autor_tipo = 'vendedor' and m.creado_en >= a.asignado_en)
    order by a.asignado_en
  loop
    v_min := public.minutos_habiles(r.sucursal_id, r.sector, r.asignado_en, now());
    if v_min < 15 then continue; end if;

    perform pg_advisory_xact_lock(hashtext('desatendido-' || r.sucursal_id::text));
    -- Volver a mirar con el chat bloqueado: el vendedor pudo escribir o alguien pudo reasignarlo recién.
    select * into v_lead from public.leads where id = r.lead_id for update;
    if v_lead.estado <> 'derivado' or v_lead.vendedor_id is distinct from r.vendedor_id
       or exists (select 1 from public.asignaciones a where a.lead_id = r.lead_id and a.id > r.asig_id)
       or exists (select 1 from public.mensajes m where m.lead_id = r.lead_id and m.autor_tipo = 'vendedor'
                  and m.creado_en >= r.asignado_en) then
      continue;
    end if;

    v_cli := public.nombre_lead(r.lead_id);
    select nombre into v_viejo from public.usuarios where id = r.vendedor_id;

    -- Primero siempre la alerta al vendedor; el pase al supervisor recién en una revisión posterior.
    if r.aviso_desatendido_en is null then
      insert into public.notificaciones (usuario_id, lead_id, tipo, mensaje)
      values (r.vendedor_id, r.lead_id, 'lead_por_reasignar',
              v_cli || ': si no le escribís en 5 minutos, pasa al supervisor.');
      update public.asignaciones set aviso_desatendido_en = now() where id = r.asig_id;
      v_cant := v_cant + 1;
      continue;
    end if;
    if v_min < 20 then continue; end if;

    select x into v_sup
    from public.responsables_sucursal(r.sucursal_id) x
    order by (select count(*) from public.asignaciones a
               where a.vendedor_id = x
                 and (a.asignado_en at time zone 'America/Argentina/Buenos_Aires')::date
                     = (now() at time zone 'America/Argentina/Buenos_Aires')::date) asc,
             x asc
    limit 1;

    if v_sup is null then
      -- Sin supervisor ni administrador activo: no se vuelve a intentar.
      update public.asignaciones set sin_reemplazo_en = now() where id = r.asig_id;
      insert into public.lead_historial (lead_id, tipo, descripcion)
      values (r.lead_id, 'sistema', v_viejo || ' no le escribió en 20 minutos y no hay supervisor activo para pasárselo.');
    else
      update public.leads set vendedor_id = v_sup where id = r.lead_id;
      insert into public.asignaciones (lead_id, vendedor_id, motivo, asignado_por)
      values (r.lead_id, v_sup, 'desatendido', null);
      insert into public.lead_historial (lead_id, tipo, descripcion)
      select r.lead_id, 'asignacion',
             'Pasado a ' || nombre || ' (supervisor): ' || v_viejo || ' no le escribió en 20 minutos'
      from public.usuarios where id = v_sup;
      insert into public.notificaciones (usuario_id, lead_id, tipo, mensaje)
      values (v_sup, r.lead_id, 'lead_reasignado',
              v_cli || ': te lo pasaron porque ' || v_viejo || ' no le escribió en 20 minutos.');
      insert into public.notificaciones (usuario_id, lead_id, tipo, mensaje)
      values (r.vendedor_id, r.lead_id, 'lead_reasignado',
              v_cli || ': pasó al supervisor porque no le escribiste en 20 minutos.');
    end if;
    v_cant := v_cant + 1;
  end loop;
  return v_cant;
end;
$$;
revoke execute on function public.vigilar_desatendidos() from public, anon, authenticated;

-- ---------------------------------------------------------------
-- 3. Marcar como vendido
-- ---------------------------------------------------------------
-- El vendedor registra la venta de sus propios leads sin pasar por las etapas del pipeline.
drop policy if exists ventas_alta on public.ventas;
create policy ventas_alta on public.ventas for insert to authenticated with check (
  public.es_admin()
  or (public.mi_rol() = 'supervisor' and sucursal_id in (select public.mis_sucursales()))
  or (
    vendedor_id = public.mi_usuario_id()
    and lead_id is not null
    and exists (select 1 from public.leads l where l.id = lead_id and l.vendedor_id = public.mi_usuario_id())
  )
);

-- Marca (p_vendido = true) o desmarca la venta de un lead, con los permisos de quien la llama.
-- Devuelve 'venta' si la registró, 'ok' en otro caso.
create or replace function public.marcar_vendido(p_lead_id bigint, p_vendido boolean)
returns text language plpgsql set search_path = public as $$
declare
  v_lead record;
begin
  select id, nombre, vehiculo_interes, vendedor_id, sucursal_id, sector
    into v_lead from public.bandeja where id = p_lead_id;
  if not found then raise exception 'No se encontró el lead.'; end if;

  if p_vendido then
    if v_lead.sector is null or v_lead.sector not in ('convencional', 'plan_ahorro', 'usados') then
      raise exception 'Solo se registran ventas de convencional, plan de ahorro o usados.';
    end if;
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
revoke execute on function public.marcar_vendido(bigint, boolean) from public, anon;
grant execute on function public.marcar_vendido(bigint, boolean) to authenticated;

-- Las etapas ya no se cambian desde el CRM.
drop function if exists public.cambiar_etapa_lead(bigint, integer);

-- ---------------------------------------------------------------
-- 4. Sin test drives
-- ---------------------------------------------------------------
-- El CRM ya no crea ni aprueba test drives. Los que siguen vigentes (pendientes de aprobación o aprobados)
-- pasan a ser una visita agendada: quedan en la agenda del vendedor con su alerta. Los ya realizados o
-- rechazados quedan como están, en el historial del cliente.
update public.turnos set tipo = 'visita', estado = 'pendiente'
 where tipo = 'test_drive' and estado in ('pendiente', 'aprobado');
