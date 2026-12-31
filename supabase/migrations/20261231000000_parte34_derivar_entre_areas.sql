-- Parte 34: los usuarios del equipo pueden derivar a mano sus propias conversaciones a otra persona.
--
-- - Postventa y Repuestos: a cualquier persona de cualquier área (Postventa, Repuestos, Convencional, Plan de ahorro, Usados).
-- - Convencional, Plan de ahorro y Usados: solo a personas de Postventa o Repuestos.
-- - De cualquier sucursal. El chat pasa al sector y a la sucursal de quien lo recibe (así lo ve su supervisor
--   y, si después hay una venta, cuenta en el sector correcto).
-- - Quien deriva deja de ver el chat. Quien lo recibe tiene el aviso "Te asignaron un lead nuevo" (como siempre).
-- - Queda anotado en el historial del chat.
-- El admin y los supervisores siguen reasignando como hasta ahora (reasignar_lead): esto no cambia.

create or replace function public.derivar_lead(p_lead_id bigint, p_destino_id bigint)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_yo      record;
  v_lead    record;
  v_destino record;
  v_nombres constant jsonb := '{"convencional":"Convencional","plan_ahorro":"Plan de ahorro","usados":"Usados","postventa":"Postventa","repuestos":"Repuestos"}';
begin
  select id, nombre, rol, sector into v_yo from public.usuarios where id = public.mi_usuario_id() and activo;
  if not found or v_yo.rol <> 'vendedor' then
    raise exception 'Solo los usuarios de un área pueden derivar sus conversaciones.';
  end if;

  select id, vendedor_id, estado into v_lead from public.leads where id = p_lead_id for update;
  if not found or v_lead.vendedor_id is distinct from v_yo.id then
    raise exception 'Solo podés derivar conversaciones que tengas asignadas.';
  end if;
  if v_lead.estado = 'cerrado' then
    raise exception 'La conversación está cerrada.';
  end if;

  select id, nombre, rol, activo, sector, sucursal_id into v_destino from public.usuarios where id = p_destino_id;
  if not found or not v_destino.activo or v_destino.rol <> 'vendedor' or v_destino.sector is null then
    raise exception 'Ese usuario no está activo o no tiene un área asignada.';
  end if;
  if v_destino.id = v_yo.id then
    raise exception 'La conversación ya es tuya.';
  end if;
  if coalesce(v_yo.sector, '') not in ('postventa', 'repuestos') and v_destino.sector not in ('postventa', 'repuestos') then
    raise exception 'Solo podés derivar a Postventa o a Repuestos.';
  end if;

  update public.leads
     set vendedor_id = v_destino.id,
         sector      = v_destino.sector,
         sucursal_id = coalesce(v_destino.sucursal_id, sucursal_id)
   where id = p_lead_id;

  insert into public.asignaciones (lead_id, vendedor_id, motivo, asignado_por)
  values (p_lead_id, v_destino.id, 'reasignacion', v_yo.id);

  insert into public.lead_historial (lead_id, tipo, descripcion, usuario_id)
  values (p_lead_id, 'asignacion',
          'Derivado por ' || v_yo.nombre || ' (' || coalesce(v_nombres ->> v_yo.sector, 'sin área') || ') a '
            || v_destino.nombre || ' (' || (v_nombres ->> v_destino.sector) || ')',
          v_yo.id);
  return v_destino.nombre;
end;
$$;
revoke execute on function public.derivar_lead(bigint, bigint) from public, anon;
grant execute on function public.derivar_lead(bigint, bigint) to authenticated;
