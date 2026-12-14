-- Pruebas de la Parte 16 (notificaciones). Corren dentro de una transacción y al final se deshace todo.
begin;
create function pg_temp.ok(cond boolean, msg text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALLA: %', msg; end if; raise notice 'OK  %', msg; end $$;

-- Usuarios: vendedora y supervisor en Trelew, vendedor en Esquel (sin supervisor), y un admin.
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000000001', 'vend@x'), ('00000000-0000-0000-0000-000000000002', 'sup@x');
insert into usuarios (nombre, email, rol, sucursal_id, sector, auth_id) values
  ('Ana Vendedora', 'vend@x', 'vendedor', (select id from sucursales where nombre = 'Trelew'), 'convencional', '00000000-0000-0000-0000-000000000001'),
  ('Sergio Supervisor', 'sup@x', 'supervisor', (select id from sucursales where nombre = 'Trelew'), null, '00000000-0000-0000-0000-000000000002'),
  ('Esteban Esquel', 'esq@x', 'vendedor', (select id from sucursales where nombre = 'Esquel'), 'convencional', null),
  ('Adela Admin', 'adm@x', 'admin', null, null, null);

create temp table v as select
  (select id from usuarios where email = 'vend@x') as ana,
  (select id from usuarios where email = 'sup@x') as sup,
  (select id from usuarios where email = 'esq@x') as esq,
  (select id from usuarios where email = 'adm@x') as adm,
  (bot_registrar_entrante('whatsapp', '5492800000161', 'amo a mis hijos', null, 'texto', 'Hola', null, 'p16.1')->>'lead_id')::bigint as l1,
  (bot_registrar_entrante('whatsapp', '5492800000162', 'Perfil', null, 'texto', 'Hola', null, 'p16.2')->>'lead_id')::bigint as l2,
  (bot_registrar_entrante('whatsapp', '5492800000163', 'Perfil', null, 'texto', 'Hola', null, 'p16.3')->>'lead_id')::bigint as l3;
update leads set sucursal_id = (select id from sucursales where nombre = 'Trelew'), nombre_cliente = 'Carla' where id = (select l1 from v);
update leads set sucursal_id = (select id from sucursales where nombre = 'Trelew') where id = (select l2 from v);
update leads set sucursal_id = (select id from sucursales where nombre = 'Esquel') where id = (select l3 from v);

-- Asignación automática (el bot o la cola): avisa al vendedor.
update leads set vendedor_id = (select ana from v), estado = 'derivado' where id = (select l1 from v);
insert into asignaciones (lead_id, vendedor_id, motivo) select l1, ana, 'automatica' from v;
select pg_temp.ok((select count(*) = 1 and min(mensaje) = 'Te asignaron un lead nuevo: Carla' from notificaciones where usuario_id = (select ana from v)),
  'asignación automática: le avisa a la vendedora con el nombre que dio el cliente');

-- Sin nombre dado: usa el del perfil.
update leads set vendedor_id = (select ana from v), estado = 'derivado' where id = (select l2 from v);
insert into asignaciones (lead_id, vendedor_id, motivo, asignado_por) select l2, ana, 'manual', sup from v;
select pg_temp.ok(exists (select 1 from notificaciones where lead_id = (select l2 from v) and mensaje = 'Te asignaron un lead nuevo: Perfil'),
  'asignación a mano del supervisor: también avisa');

-- Se lo asigna él mismo (lead cargado a mano): no avisa.
insert into asignaciones (lead_id, vendedor_id, motivo, asignado_por) select l3, esq, 'manual', esq from v;
select pg_temp.ok(not exists (select 1 from notificaciones where usuario_id = (select esq from v)), 'si se lo asignó él mismo, no hay aviso');

-- Antes de los 30 minutos no hay alerta.
select pg_temp.ok(alertar_leads_no_atendidos() = 0, 'antes de 30 minutos no hay alerta');

-- A los 30 minutos sin escribirle: alerta al supervisor de la sucursal (no al admin, no a la vendedora).
update notificaciones set creado_en = now() - interval '31 minutes' where tipo = 'lead_asignado';
update mensajes set creado_en = now() - interval '40 minutes' where lead_id in (select l1 from v union select l2 from v);
-- La vendedora le escribió al lead 2 después de la asignación.
insert into mensajes (lead_id, direccion, autor_tipo, autor_usuario_id, contenido, creado_en)
select l2, 'saliente', 'vendedor', ana, 'Hola, soy Ana', now() - interval '20 minutes' from v;

select pg_temp.ok(alertar_leads_no_atendidos() = 1, 'crea una sola alerta');
select pg_temp.ok((select usuario_id = (select sup from v) and lead_id = (select l1 from v)
                     and mensaje = 'Carla: Ana Vendedora no le escribió en 30 minutos desde que se lo asignaron.'
                   from notificaciones where tipo = 'lead_no_atendido'), 'al supervisor de Trelew, por el lead que no se atendió');
select pg_temp.ok(alertar_leads_no_atendidos() = 0, 'no repite la alerta');

-- Sucursal sin supervisor: la alerta va a los administradores.
update leads set vendedor_id = (select esq from v), estado = 'derivado' where id = (select l3 from v);
insert into asignaciones (lead_id, vendedor_id, motivo) select l3, esq, 'automatica' from v;
update notificaciones set creado_en = now() - interval '31 minutes' where lead_id = (select l3 from v) and tipo = 'lead_asignado';
select pg_temp.ok(alertar_leads_no_atendidos() = 1, 'sucursal sin supervisor: crea una alerta');
select pg_temp.ok(exists (select 1 from notificaciones where tipo = 'lead_no_atendido' and usuario_id = (select adm from v)), 'y le llega al admin');

-- Lead reasignado a otro vendedor: la asignación vieja ya no alerta.
delete from notificaciones where tipo = 'lead_no_atendido';
update notificaciones set creado_en = now() - interval '31 minutes' where tipo = 'lead_asignado';
update leads set vendedor_id = (select esq from v) where id = (select l1 from v);
select alertar_leads_no_atendidos();
select pg_temp.ok(not exists (select 1 from notificaciones where tipo = 'lead_no_atendido' and lead_id = (select l1 from v)),
  'si el lead ya es de otro vendedor, la asignación vieja no alerta');

-- Seguridad: cada uno ve solo las suyas y solo puede marcarlas como leídas.
grant usage on schema public to authenticated, anon;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', true);
set local role authenticated;
select pg_temp.ok((select count(*) from notificaciones) = (select count(*) from notificaciones where usuario_id = mi_usuario_id()) and (select count(*) from notificaciones) > 0,
  'la vendedora ve solo sus notificaciones');
update notificaciones set leida = true;
do $$ begin
  update public.notificaciones set mensaje = 'cambiado';
  raise exception 'FALLA  pudo cambiar el texto de una notificación';
exception when insufficient_privilege then raise notice 'OK  no puede cambiar el texto';
end $$;
do $$ begin
  insert into public.notificaciones (usuario_id, tipo, mensaje) values (public.mi_usuario_id(), 'lead_asignado', 'falsa');
  raise exception 'FALLA  pudo crear una notificación';
exception when insufficient_privilege then raise notice 'OK  no puede crear notificaciones';
end $$;
reset role;
select pg_temp.ok((select bool_and(leida) from notificaciones where usuario_id = (select ana from v)), 'puede marcarlas como leídas');
select pg_temp.ok((select bool_and(not leida) from notificaciones where usuario_id <> (select ana from v)), 'y no toca las de otros');

rollback;
