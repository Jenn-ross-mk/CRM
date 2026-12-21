-- =====================================================================
-- Parte 29: reasignación automática de los leads no atendidos a los 30 minutos
-- ---------------------------------------------------------------------
-- Antes: si el vendedor no atendía un lead en 30 minutos, solo les llegaba un aviso a los supervisores
-- (o a los administradores) y el lead seguía con el mismo vendedor hasta que alguien lo reasignara a mano.
-- Ahora: además del aviso, el lead pasa solo a otro vendedor de la misma sucursal y sector, elegido con
-- las mismas reglas que la asignación automática (en horario, no desconectado, primero los Activos y,
-- entre ellos, el que menos leads recibió en el día). No vuelve a un vendedor que ya lo tuvo.
-- Si no hay otro vendedor disponible, el lead se queda con el que lo tenía y el aviso lo dice.
--
-- Cuenta como atendido que el vendedor le haya escrito al cliente o que haya dejado una nota interna en el lead
-- (por ejemplo, después de llamarlo por teléfono) desde que se lo asignaron.
-- Solo se reasignan los leads que tiene un vendedor: los que un supervisor o administrador se asignó a sí mismo no.
-- El nuevo vendedor recibe el aviso "Te asignaron un lead nuevo" y tiene a su vez 30 minutos para atenderlo.
-- Corre en la misma tarea programada de la Parte 16b, cada 5 minutos.
-- =====================================================================

-- El vendedor que recibiría el lead, sin contar a los de p_excluir. Mismo orden que asignar_vendedor (Parte 21).
create or replace function public.elegir_otro_vendedor(p_sucursal bigint, p_sector text, p_excluir bigint[])
returns bigint language sql stable security definer set search_path = public as $$
  with ahora as (select now() at time zone 'America/Argentina/Buenos_Aires' as t)
  select u.id
  from public.usuarios u, ahora
  where u.rol = 'vendedor' and u.activo and u.estado <> 'desconectado'
    and u.sucursal_id = p_sucursal and u.sector = p_sector
    and u.id <> all (coalesce(p_excluir, '{}'))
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
revoke execute on function public.elegir_otro_vendedor(bigint, text, bigint[]) from public, anon, authenticated;

-- Lead no atendido a los 30 minutos: se reasigna y se avisa. Devuelve cuántos avisos creó.
create or replace function public.alertar_leads_no_atendidos()
returns integer language plpgsql security definer set search_path = public as $$
declare
  r        record;
  v_nuevo  bigint;
  v_nombre text;
  v_texto  text;
  v_cant   integer := 0;
  v_filas  integer;
begin
  for r in
    select n.id as origen_id, n.lead_id, n.usuario_id as vendedor_id, v.nombre as vendedor,
           l.sucursal_id, l.sector
    from public.notificaciones n
    join public.leads l on l.id = n.lead_id
    join public.usuarios v on v.id = n.usuario_id
    where n.tipo = 'lead_asignado'
      and n.creado_en <= now() - interval '30 minutes'
      and n.creado_en > now() - interval '1 day'
      and l.vendedor_id = n.usuario_id
      and l.estado not in ('cerrado', 'perdido', 'no_contactar')
      and not exists (select 1 from public.mensajes m
                      where m.lead_id = n.lead_id and m.autor_tipo = 'vendedor' and m.creado_en >= n.creado_en)
      and not exists (select 1 from public.notas t
                      where t.lead_id = n.lead_id and t.usuario_id = n.usuario_id and t.creado_en >= n.creado_en)
      and not exists (select 1 from public.notificaciones a where a.origen_id = n.id)
    order by n.creado_en
  loop
    v_nuevo := null;

    -- Reasignación: solo si lo tiene un vendedor y el lead tiene sucursal y sector.
    perform 1 from public.leads where id = r.lead_id and vendedor_id = r.vendedor_id for update;
    if found and r.sucursal_id is not null and r.sector is not null
       and exists (select 1 from public.usuarios where id = r.vendedor_id and rol = 'vendedor') then
      perform pg_advisory_xact_lock(hashtext(r.sucursal_id::text || '-' || r.sector));
      v_nuevo := public.elegir_otro_vendedor(
        r.sucursal_id, r.sector,
        array(select a.vendedor_id from public.asignaciones a where a.lead_id = r.lead_id) || r.vendedor_id);

      if v_nuevo is not null then
        select nombre into v_nombre from public.usuarios where id = v_nuevo;
        update public.leads set vendedor_id = v_nuevo where id = r.lead_id;
        -- asignado_por queda vacío: el disparador de la Parte 16 le avisa al nuevo vendedor.
        insert into public.asignaciones (lead_id, vendedor_id, motivo, asignado_por)
        values (r.lead_id, v_nuevo, 'reasignacion', null);
        insert into public.lead_historial (lead_id, tipo, descripcion)
        values (r.lead_id, 'asignacion',
                'Reasignado automáticamente a ' || v_nombre || ': ' || r.vendedor || ' no lo atendió en 30 minutos');
      end if;
    end if;

    v_texto := public.nombre_lead(r.lead_id) || ': ' || r.vendedor || ' no lo atendió en 30 minutos desde que se lo asignaron. '
               || case when v_nuevo is not null then 'Se reasignó automáticamente a ' || v_nombre || '.'
                       else 'No había otro vendedor disponible: sigue asignado a ' || r.vendedor || '.' end;

    -- Aviso a los supervisores de la sucursal; si no hay ninguno, a los administradores.
    insert into public.notificaciones (usuario_id, lead_id, tipo, mensaje, origen_id)
    select u.id, r.lead_id, 'lead_no_atendido', v_texto, r.origen_id
    from public.usuarios u
    where u.activo
      and ((u.rol = 'supervisor'
            and (u.sucursal_id = r.sucursal_id
                 or exists (select 1 from public.supervisor_sucursales s where s.usuario_id = u.id and s.sucursal_id = r.sucursal_id)))
        or (u.rol = 'admin'
            and not exists (
              select 1 from public.usuarios s
              where s.activo and s.rol = 'supervisor'
                and (s.sucursal_id = r.sucursal_id
                     or exists (select 1 from public.supervisor_sucursales ss where ss.usuario_id = s.id and ss.sucursal_id = r.sucursal_id)))))
    on conflict do nothing;
    get diagnostics v_filas = row_count;
    v_cant := v_cant + v_filas;
  end loop;
  return v_cant;
end;
$$;
revoke execute on function public.alertar_leads_no_atendidos() from public, anon, authenticated;
