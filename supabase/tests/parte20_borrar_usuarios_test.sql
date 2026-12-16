-- Prueba de la Parte 20 (eliminar_usuario)
do $$
declare
  v_suc bigint; v_vend bigint; v_otro bigint; v_contacto bigint;
  v_abierto bigint; v_cerrado bigint; v_turno bigint; v_venta bigint;
  n int; v_estado text; v_vid bigint;
begin
  insert into public.sucursales (nombre) values ('Sucursal P20') returning id into v_suc;
  insert into public.usuarios (nombre, email, rol, sucursal_id, sector) values ('Vendedor P20', 'v20@prueba', 'vendedor', v_suc, 'convencional') returning id into v_vend;
  insert into public.usuarios (nombre, email, rol, sucursal_id, sector) values ('Otro P20', 'o20@prueba', 'vendedor', v_suc, 'convencional') returning id into v_otro;
  insert into public.contactos (canal, canal_id) values ('whatsapp', 'p20') returning id into v_contacto;

  insert into public.leads (contacto_id, vendedor_id, estado, sucursal_id) values (v_contacto, v_vend, 'derivado', v_suc) returning id into v_abierto;
  insert into public.leads (contacto_id, vendedor_id, estado, sucursal_id, cerrado_por) values (v_contacto, v_vend, 'cerrado', v_suc, v_vend) returning id into v_cerrado;
  insert into public.asignaciones (lead_id, vendedor_id, motivo, asignado_por) values (v_abierto, v_vend, 'manual', v_otro);
  insert into public.notas (lead_id, usuario_id, texto) values (v_abierto, v_vend, 'nota');
  insert into public.mensajes (lead_id, direccion, autor_tipo, autor_usuario_id, contenido) values (v_abierto, 'saliente', 'vendedor', v_vend, 'hola');
  insert into public.ventas (vendedor_id, sucursal_id, cliente_nombre, vehiculo, sector) values (v_vend, v_suc, 'Cliente', 'Onix', 'convencional') returning id into v_venta;
  insert into public.turnos (tipo, lead_id, vendedor_id, sucursal_id, cliente_nombre, fecha_hora, estado)
  values ('llamada', v_abierto, v_vend, v_suc, 'Cliente', now() + interval '1 day', 'pendiente') returning id into v_turno;
  insert into public.horarios_vendedor (usuario_id, fecha, hora_desde, hora_hasta) values (v_vend, current_date, '09:00', '13:00');

  select count(*) into n from public.alertas where turno_id = v_turno;
  if n = 1 then raise notice 'OK 0 el agendamiento creó su alerta'; else raise notice 'FALLA 0 %', n; end if;

  perform public.eliminar_usuario(v_vend);

  if not exists (select 1 from public.usuarios where id = v_vend) then raise notice 'OK 1 usuario borrado'; else raise notice 'FALLA 1'; end if;

  select estado, vendedor_id into v_estado, v_vid from public.leads where id = v_abierto;
  if v_estado = 'asignacion_manual' and v_vid is null then raise notice 'OK 2 lead abierto a asignación manual'; else raise notice 'FALLA 2 % %', v_estado, v_vid; end if;

  select estado, vendedor_id into v_estado, v_vid from public.leads where id = v_cerrado;
  if v_estado = 'cerrado' and v_vid is null and (select cerrado_por from public.leads where id = v_cerrado) is null then raise notice 'OK 3 lead cerrado sigue cerrado, sin vendedor'; else raise notice 'FALLA 3 % %', v_estado, v_vid; end if;

  if exists (select 1 from public.ventas where id = v_venta and vendedor_id is null) then raise notice 'OK 4 la venta queda, sin vendedor'; else raise notice 'FALLA 4'; end if;
  if exists (select 1 from public.turnos where id = v_turno and vendedor_id is null) then raise notice 'OK 5 el agendamiento queda, sin vendedor'; else raise notice 'FALLA 5'; end if;
  if not exists (select 1 from public.alertas where turno_id = v_turno) then raise notice 'OK 6 su alerta se borró'; else raise notice 'FALLA 6'; end if;
  if exists (select 1 from public.notas where lead_id = v_abierto and usuario_id is null)
     and exists (select 1 from public.mensajes where lead_id = v_abierto and autor_usuario_id is null)
     and exists (select 1 from public.asignaciones where lead_id = v_abierto and vendedor_id is null and asignado_por = v_otro)
  then raise notice 'OK 7 notas, mensajes y asignaciones quedan sin vendedor'; else raise notice 'FALLA 7'; end if;
  if not exists (select 1 from public.horarios_vendedor where usuario_id = v_vend) then raise notice 'OK 8 sus horarios se borraron'; else raise notice 'FALLA 8'; end if;
  if exists (select 1 from public.lead_historial where lead_id = v_abierto and descripcion like '%Vendedor P20%eliminado%') then raise notice 'OK 9 queda registrado en el historial'; else raise notice 'FALLA 9'; end if;
  if exists (select 1 from public.usuarios where id = v_otro) then raise notice 'OK 10 los demás usuarios no se tocan'; else raise notice 'FALLA 10'; end if;

  begin
    insert into public.mensajes (lead_id, direccion, autor_tipo, contenido) values (v_abierto, 'saliente', 'vendedor', 'sin autor');
    raise notice 'FALLA 12';
  exception when check_violation then raise notice 'OK 12 un mensaje nuevo de vendedor sigue exigiendo autor';
  end;

  begin
    perform public.eliminar_usuario(v_vend);
    raise notice 'FALLA 11';
  exception when others then raise notice 'OK 11 usuario inexistente: %', sqlerrm;
  end;

  raise exception 'prueba terminada: se deshacen los datos de prueba';
exception when raise_exception then
  if sqlerrm <> 'prueba terminada: se deshacen los datos de prueba' then raise; end if;
end $$;
