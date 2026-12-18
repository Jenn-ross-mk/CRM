-- Prueba de la Parte 24. Se corre entera dentro de una transacción y al final se deshace (rollback).
-- Simula usuarios logueados con auth.uid() leyendo la variable prueba.uid.
\set ON_ERROR_STOP 1
begin;
create or replace function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('prueba.uid', true), '')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;
-- Lo que Supabase ya da por defecto a los usuarios logueados (la base local no lo trae).
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' and tablename <> 'notificaciones' loop
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;
grant usage on all sequences in schema public to authenticated;

create temp table r (n int, ok boolean, detalle text);
grant all on r to authenticated;

-- Datos: sucursal A (vendedores 1 y 2, supervisor), sucursal B (vendedor B) y un administrador.
do $$
declare a bigint; b bigint;
begin
  insert into public.sucursales (nombre) values ('A24') returning id into a;
  insert into public.sucursales (nombre) values ('B24') returning id into b;
  insert into auth.users (id, email) values
    ('00000000-0000-0000-0000-000000000241', 'v1@p24'), ('00000000-0000-0000-0000-000000000242', 'v2@p24'),
    ('00000000-0000-0000-0000-000000000243', 's@p24'),  ('00000000-0000-0000-0000-000000000244', 'vb@p24'),
    ('00000000-0000-0000-0000-000000000245', 'ad@p24');
  insert into public.usuarios (nombre, email, rol, sucursal_id, sector, auth_id, telefono) values
    ('Vend Uno', 'v1@p24', 'vendedor', a, 'convencional', '00000000-0000-0000-0000-000000000241', '111'),
    ('Vend Dos', 'v2@p24', 'vendedor', a, 'convencional', '00000000-0000-0000-0000-000000000242', '222'),
    ('Super A',  's@p24',  'supervisor', a, null,         '00000000-0000-0000-0000-000000000243', null),
    ('Vend B',   'vb@p24', 'vendedor', b, 'convencional', '00000000-0000-0000-0000-000000000244', null),
    ('Admin 24', 'ad@p24', 'admin', null, null,           '00000000-0000-0000-0000-000000000245', null);
  insert into public.contactos (canal, canal_id, nombre_perfil) values ('whatsapp', '5492804111111', 'Cliente A');
  insert into public.contactos (canal, canal_id, nombre_perfil) values ('instagram', '17841402804111111', 'Insta');
  insert into public.leads (contacto_id, estado, modo, sucursal_id, sector, vendedor_id)
  select c.id, 'derivado', 'humano', a, 'convencional', (select id from public.usuarios where email = 'v1@p24')
    from public.contactos c where c.canal_id = '5492804111111';
  insert into public.ventas (cliente_nombre, vehiculo, vendedor_id, sucursal_id, sector, monto) values
    ('Cliente vA', 'Onix', (select id from public.usuarios where email = 'v1@p24'), a, 'convencional', 100),
    ('Cliente vB', 'Tracker', (select id from public.usuarios where email = 'vb@p24'), b, 'convencional', 200);
end $$;
select id as lead from public.leads l where contacto_id = (select id from public.contactos where canal_id = '5492804111111') \gset
select id as v1 from public.usuarios where email = 'v1@p24' \gset
select id as v2 from public.usuarios where email = 'v2@p24' \gset
select id as vb from public.usuarios where email = 'vb@p24' \gset
select id as suca from public.sucursales where nombre = 'A24' \gset
select id as sucb from public.sucursales where nombre = 'B24' \gset

select set_config('prueba.lead', :'lead', false), set_config('prueba.v2', :'v2', false), set_config('prueba.vb', :'vb', false);

-- 1. La bandeja dice quién escribió el último mensaje.
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000241';
insert into public.mensajes (lead_id, direccion, autor_tipo, autor_usuario_id, tipo, contenido, estado_envio)
values (:lead, 'saliente', 'vendedor', :v1, 'texto', 'Hola', 'pendiente');
insert into r select 1, (select ultimo_autor_usuario_id from public.bandeja where id = :lead) = :v1, 'bandeja: autor del último mensaje';

-- 2. Un vendedor no puede reasignar.
do $$ begin
  perform public.reasignar_lead(current_setting('prueba.lead')::bigint, current_setting('prueba.v2')::bigint);
  insert into r values (2, false, 'un vendedor pudo reasignar');
exception when others then insert into r values (2, true, 'vendedor no reasigna: ' || sqlerrm);
end $$;
reset role;

-- 3. El supervisor de A no puede asignar a un vendedor de B; a uno de A sí, y queda todo registrado junto.
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000243';
do $$ begin
  perform public.reasignar_lead(current_setting('prueba.lead')::bigint, current_setting('prueba.vb')::bigint);
  insert into r values (3, false, 'el supervisor asignó a otra sucursal');
exception when others then insert into r values (3, true, 'supervisor no asigna fuera de sus sucursales: ' || sqlerrm);
end $$;
select public.reasignar_lead(:lead, :v2) as destino \gset
reset role;
insert into r select 4, :'destino' = 'Vend Dos'
  and (select vendedor_id from public.leads where id = :lead) = :v2
  and exists (select 1 from public.asignaciones where lead_id = :lead and vendedor_id = :v2 and motivo = 'reasignacion')
  and exists (select 1 from public.lead_historial where lead_id = :lead and tipo = 'asignacion' and descripcion = 'Reasignado a Vend Dos por Super A'),
  'reasignación con registro en asignaciones e historial';

-- 4. Datos de una venta: dos agregados seguidos quedan los dos; un vendedor no puede.
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000245';
select public.agregar_dato_venta((select id from public.ventas where cliente_nombre = 'Cliente vA'), 'Color', 'Rojo');
select public.agregar_dato_venta((select id from public.ventas where cliente_nombre = 'Cliente vA'), 'Patente', 'AB123CD');
reset role;
insert into r select 5, (select datos_extra from public.ventas where cliente_nombre = 'Cliente vA')
  = '[{"k":"Color","v":"Rojo"},{"k":"Patente","v":"AB123CD"}]'::jsonb, 'datos de venta: se suman sin pisarse';
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000241';
do $$ begin
  perform public.agregar_dato_venta((select id from public.ventas where cliente_nombre = 'Cliente vA'), 'X', 'Y');
  insert into r values (6, false, 'un vendedor modificó la venta');
exception when others then insert into r values (6, true, 'vendedor no modifica la venta: ' || sqlerrm);
end $$;
reset role;

-- 5. Permisos de lectura.
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000241';
insert into r select 7, (select count(*) from public.ventas) = 1 and (select count(*) from public.usuarios) = 1
  and (select count(*) from public.equipo) = 5,
  'vendedor: ve sus ventas y su ficha; el equipo completo sin email ni teléfono';
insert into r select 8, (select sum(ventas) from public.ranking_ventas(null, null)) = 2, 'ranking cuenta las ventas de todas las sucursales';
reset role;
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000243';
insert into r select 9, (select count(*) from public.ventas) = 1 and (select cliente_nombre from public.ventas) = 'Cliente vA', 'supervisor: solo las ventas de su sucursal';
reset role;
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000245';
insert into r select 10, (select count(*) from public.ventas) = 2 and (select count(*) from public.usuarios) >= 5, 'admin: ve todo';
reset role;
insert into r select 11, not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'equipo' and column_name in ('email', 'telefono', 'auth_id')),
  'la vista equipo no tiene email, teléfono ni acceso';

-- 6. Test drive: el mismo vehículo no se superpone; uno rechazado no ocupa; otro vendedor ve el horario sin datos del cliente.
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000241';
insert into public.turnos (tipo, vehiculo, cliente_nombre, cliente_telefono, fecha_hora, sucursal_id, vendedor_id, estado)
values ('test_drive', 'Onix', 'Cliente secreto', '2804999999', '2030-01-10 10:00-03', :suca, :v1, 'pendiente');
reset role;
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000242';
select set_config('prueba.suca', :'suca', false), set_config('prueba.v2', :'v2', false);
do $$ begin
  insert into public.turnos (tipo, vehiculo, cliente_nombre, fecha_hora, sucursal_id, vendedor_id, estado)
  values ('test_drive', 'onix', 'Otro', '2030-01-10 10:00-03', current_setting('prueba.suca')::bigint, current_setting('prueba.v2')::bigint, 'pendiente');
  insert into r values (12, false, 'se superpusieron dos turnos');
exception when others then insert into r values (12, true, 'sin superposición: ' || sqlerrm);
end $$;
insert into r select 13, (select count(*) from public.turnos where tipo = 'test_drive') = 0
  and (select count(*) from public.test_drives_ocupados('2030-01-01')) = 1,
  'otro vendedor no ve el turno ajeno, pero sí el horario ocupado';
reset role;
update public.turnos set estado = 'rechazado' where cliente_nombre = 'Cliente secreto';
insert into public.turnos (tipo, vehiculo, cliente_nombre, fecha_hora, sucursal_id, vendedor_id, estado)
values ('test_drive', 'Onix', 'Nuevo', '2030-01-10 10:00-03', :suca, :v2, 'pendiente');
do $$ begin
  update public.turnos set estado = 'pendiente' where cliente_nombre = 'Cliente secreto';
  insert into r values (14, false, 'se reactivó un turno sobre uno ocupado');
exception when others then insert into r values (14, true, 'rechazado libera el horario y no se puede volver a superponer');
end $$;

-- 7. Chat cerrado: no se le escribe; la nota interna sí; el cliente sí puede escribir (se reabre solo).
update public.leads set estado = 'cerrado', motivo_cierre = 'falta_dinero', cerrado_en = now() where id = :lead;
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000242';
select set_config('prueba.lead', :'lead', false), set_config('prueba.v2', :'v2', false);
do $$ begin
  insert into public.mensajes (lead_id, direccion, autor_tipo, autor_usuario_id, tipo, contenido, estado_envio)
  values (current_setting('prueba.lead')::bigint, 'saliente', 'vendedor', current_setting('prueba.v2')::bigint, 'texto', 'Hola?', 'pendiente');
  insert into r values (15, false, 'se escribió en un chat cerrado');
exception when others then insert into r values (15, true, 'chat cerrado no recibe mensajes del vendedor: ' || sqlerrm);
end $$;
insert into public.notas (lead_id, usuario_id, texto) values (:lead, :v2, 'Nota en cerrado');
reset role;
insert into public.mensajes (lead_id, direccion, autor_tipo, tipo, contenido) values (:lead, 'entrante', 'cliente', 'texto', 'Volví');
insert into r select 16, exists (select 1 from public.notas where texto = 'Nota en cerrado') and (select estado from public.leads where id = :lead) <> 'cerrado',
  'nota interna permitida y el cliente reabre el chat';

-- 8. Siempre queda un administrador activo.
do $$ begin
  update public.usuarios set rol = 'supervisor' where rol = 'admin';
  insert into r values (17, false, 'quedó el sistema sin administradores');
exception when others then insert into r values (17, true, 'no se puede sacar el último admin: ' || sqlerrm);
end $$;
do $$ begin
  update public.usuarios set activo = false where rol = 'admin';
  insert into r values (18, false, 'se dio de baja al último admin');
exception when others then insert into r values (18, true, 'no se puede dar de baja al último admin');
end $$;
insert into public.usuarios (nombre, email, rol) values ('Admin Dos', 'ad2@p24', 'admin');
update public.usuarios set rol = 'supervisor' where email = 'ad@p24';
insert into r select 19, (select rol from public.usuarios where email = 'ad@p24') = 'supervisor', 'con otro admin activo, sí se puede cambiar el rol';

-- 9. Teléfonos escritos de distintas formas son el mismo; Instagram no se confunde con un teléfono.
insert into r select 20,
  public.telefono_normalizado('+54 9 280 411-1111') = '2804111111'
  and public.telefono_normalizado('0280 15 4111111') = '2804111111'
  and public.telefono_normalizado('2804111111') = '2804111111'
  and public.telefono_normalizado('5492804111111') = '2804111111'
  and public.telefono_normalizado('011 15 4444-5555') = '1144445555',
  'teléfono normalizado';
insert into r select 21, (select count(*) from public.leads_por_telefono('0280 15 4111111')) = 1
  and (select count(*) from public.leads_por_telefono('123')) = 0,
  'encuentra el lead de WhatsApp aunque el número se escriba distinto';
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000241';
do $$ begin
  perform public.leads_por_telefono('2804111111');
  insert into r values (22, false, 'un usuario pudo buscar leads por teléfono');
exception when insufficient_privilege then insert into r values (22, true, 'búsqueda por teléfono solo desde el servidor');
end $$;
reset role;

-- 10. El supervisor borra una venta cargada a mano de su sucursal; la de otra sucursal no.
insert into public.ventas (cliente_nombre, vehiculo, vendedor_id, sucursal_id, sector) values ('Manual A', 'Spin', :v1, :suca, 'convencional'), ('Manual B', 'Spin', :vb, :sucb, 'convencional');
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000243';
delete from public.ventas where cliente_nombre in ('Manual A', 'Manual B');
reset role;
insert into r select 23, not exists (select 1 from public.ventas where cliente_nombre = 'Manual A') and exists (select 1 from public.ventas where cliente_nombre = 'Manual B'),
  'supervisor borra ventas manuales solo de su sucursal';

-- 11. Horarios superpuestos del mismo vendedor el mismo día: no; uno a continuación del otro, sí.
insert into public.horarios_vendedor (usuario_id, fecha, hora_desde, hora_hasta) values (:v1, '2030-02-01', '09:00', '13:00');
insert into public.horarios_vendedor (usuario_id, fecha, hora_desde, hora_hasta) values (:v1, '2030-02-01', '13:00', '18:00');
do $$ begin
  insert into public.horarios_vendedor (usuario_id, fecha, hora_desde, hora_hasta)
  select id, '2030-02-01', '12:00', '14:00' from public.usuarios where email = 'v1@p24';
  insert into r values (24, false, 'se cargó un horario superpuesto');
exception when others then insert into r values (24, true, 'horario superpuesto rechazado: ' || sqlerrm);
end $$;

select n, case when ok then 'OK' else 'FALLA' end as resultado, detalle from r order by n;
rollback;
