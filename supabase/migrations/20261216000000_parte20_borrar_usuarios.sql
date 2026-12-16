-- Parte 20: borrar usuarios definitivamente desde el panel.
-- Al borrar un usuario, lo que estaba a su nombre (ventas, leads, asignaciones, agendamientos,
-- notas, historial, mensajes) queda guardado sin vendedor. Sus leads abiertos pasan a asignación
-- manual, igual que cuando un vendedor dado de baja recibe un mensaje.
-- Lo propio del usuario (alertas, notificaciones, horarios, sucursales a cargo) se borra con él.
--
-- Resultado esperado: "Success. No rows returned".

-- 1. Cada referencia a usuarios que hoy impide borrar pasa a quedar vacía al borrarlo.
--    (Se buscan en la base misma, así no queda ninguna afuera.)
do $$
declare r record;
begin
  for r in
    select c.conname, c.conrelid::regclass as tabla, a.attname as columna, a.attnotnull as obligatoria
      from pg_constraint c
      join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
     where c.contype = 'f'
       and c.confrelid = 'public.usuarios'::regclass
       and array_length(c.conkey, 1) = 1
       and c.confdeltype in ('a', 'r')
  loop
    if r.obligatoria then
      execute format('alter table %s alter column %I drop not null', r.tabla, r.columna);
    end if;
    execute format('alter table %s drop constraint %I', r.tabla, r.conname);
    execute format('alter table %s add constraint %I foreign key (%I) references public.usuarios (id) on delete set null',
                   r.tabla, r.conname, r.columna);
  end loop;
end $$;

-- 2. Un mensaje de vendedor se sigue guardando siempre con su autor, pero si después se borra
--    ese vendedor, el mensaje queda sin autor (antes la regla lo impedía en todo momento).
alter table public.mensajes drop constraint if exists mensajes_check;

create or replace function public.exigir_autor_mensaje_vendedor()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.autor_tipo = 'vendedor' and new.autor_usuario_id is null then
    raise exception 'Un mensaje de vendedor necesita su autor (autor_usuario_id).' using errcode = '23514';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_exigir_autor_mensaje_vendedor on public.mensajes;
create trigger trg_exigir_autor_mensaje_vendedor
  before insert on public.mensajes
  for each row execute function public.exigir_autor_mensaje_vendedor();

-- 3. Un agendamiento que queda sin vendedor no tiene a quién avisarle: su alerta se borra.
create or replace function public.sincronizar_alerta_turno()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.vendedor_id is null then
    delete from public.alertas where turno_id = new.id;
  elsif (new.tipo = 'test_drive' and new.estado = 'aprobado') or (new.tipo <> 'test_drive' and new.estado = 'pendiente') then
    insert into public.alertas as a (usuario_id, lead_id, fecha_hora, mensaje, turno_id)
    values (new.vendedor_id, new.lead_id, new.fecha_hora, public.texto_alerta_turno(new), new.id)
    on conflict (turno_id) where turno_id is not null do update
      set usuario_id = excluded.usuario_id, lead_id = excluded.lead_id,
          fecha_hora = excluded.fecha_hora, mensaje = excluded.mensaje,
          leida      = case when a.fecha_hora is distinct from excluded.fecha_hora then false else a.leida end;
  elsif new.estado = 'hecho' then
    update public.alertas set leida = true where turno_id = new.id;
  else
    delete from public.alertas where turno_id = new.id;
  end if;
  return new;
end;
$$;

-- 4. Borrado del usuario (lo llama el CRM, solo para administradores, antes de borrar su acceso).
create or replace function public.eliminar_usuario(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_nombre text;
begin
  select nombre into v_nombre from public.usuarios where id = p_id for update;
  if not found then
    raise exception 'No se encontró el usuario.';
  end if;

  insert into public.lead_historial (lead_id, tipo, descripcion)
  select id, 'sistema', 'Su vendedor (' || v_nombre || ') fue eliminado: queda para asignación manual'
    from public.leads
   where vendedor_id = p_id and estado not in ('cerrado', 'no_contactar');

  update public.leads
     set estado = 'asignacion_manual', vendedor_id = null
   where vendedor_id = p_id and estado not in ('cerrado', 'no_contactar');

  delete from public.usuarios where id = p_id;
end;
$$;

revoke all on function public.eliminar_usuario(bigint) from public, anon, authenticated;
grant execute on function public.eliminar_usuario(bigint) to service_role;
