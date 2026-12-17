-- Prueba de la Parte 21. Se corre entera dentro de una transacción y al final se deshace (rollback).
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
grant select on public.bandeja to authenticated;
grant usage on all sequences in schema public to authenticated;

create temp table r (n int, ok boolean, detalle text);
grant all on r to authenticated;

-- Datos: sucursal A con dos vendedores (convencional) en horario todo el día, un supervisor de A y otra sucursal B.
do $$
declare a bigint; b bigint; hoy date := (now() at time zone 'America/Argentina/Buenos_Aires')::date;
begin
  insert into public.sucursales (nombre) values ('A21') returning id into a;
  insert into public.sucursales (nombre) values ('B21') returning id into b;
  insert into auth.users (id, email) values
    ('00000000-0000-0000-0000-000000000001', 'v1@p21'), ('00000000-0000-0000-0000-000000000002', 'v2@p21'),
    ('00000000-0000-0000-0000-000000000003', 's@p21'),  ('00000000-0000-0000-0000-000000000004', 'vb@p21');
  insert into public.usuarios (nombre, email, rol, sucursal_id, sector, auth_id, estado)
  select v.nombre, v.email, v.rol, case v.suc when 'a' then a else b end, v.sector, v.auth_id::uuid, v.estado
    from (values
    ('Vend Uno', 'v1@p21', 'vendedor', 'a', 'convencional', '00000000-0000-0000-0000-000000000001', 'desconectado'),
    ('Vend Dos', 'v2@p21', 'vendedor', 'a', 'convencional', '00000000-0000-0000-0000-000000000002', 'desconectado'),
    ('Super A',  's@p21',  'supervisor', 'a', null,         '00000000-0000-0000-0000-000000000003', 'desconectado'),
    ('Vend B',   'vb@p21', 'vendedor', 'b', 'convencional', '00000000-0000-0000-0000-000000000004', 'activo')
    ) as v(nombre, email, rol, suc, sector, auth_id, estado)
  on conflict (email) do update set nombre = excluded.nombre, rol = excluded.rol, sucursal_id = excluded.sucursal_id,
    sector = excluded.sector, auth_id = excluded.auth_id, estado = excluded.estado;
  insert into public.horarios_vendedor (usuario_id, fecha, hora_desde, hora_hasta)
  select id, hoy, '00:00', '23:59:59' from public.usuarios where email in ('v1@p21', 'v2@p21', 'vb@p21');
  insert into public.contactos (canal, canal_id, nombre_perfil) values ('whatsapp', '5492804111111', 'Juan Perez');
  insert into public.contactos (canal, canal_id, telefono) values ('telefono', 't21', '0280 4222222');
  insert into public.contactos (canal, canal_id, telefono) values ('presencial', 'p21', '123');
  -- Lead en cola con datos completos y otro sin sucursal.
  insert into public.leads (contacto_id, estado, modo, sucursal_id, sector)
  select id, 'en_cola', 'humano', a, 'convencional' from public.contactos where canal_id = '5492804111111';
  insert into public.leads (contacto_id, estado, modo, sector)
  select id, 'en_cola', 'humano', 'convencional' from public.contactos where canal_id = 't21';
end $$;

-- 1. Con los dos vendedores desconectados, la cola no asigna; el lead sin sucursal pasa a asignación manual.
select public.procesar_cola() as asignados \gset
insert into r select 1, :asignados = 0
  and (select estado from public.leads l join public.contactos c on c.id = l.contacto_id where c.canal_id = '5492804111111') = 'en_cola',
  'desconectados no reciben (asignados=' || :asignados || ')';
insert into r select 2, (select estado from public.leads l join public.contactos c on c.id = l.contacto_id where c.canal_id = 't21') = 'asignacion_manual'
  and exists (select 1 from public.lead_historial h join public.leads l on l.id = h.lead_id join public.contactos c on c.id = l.contacto_id
              where c.canal_id = 't21' and h.descripcion like 'No se pudo asignar desde la cola%'),
  'lead sin sucursal no frena la cola y pasa a asignación manual';

-- 2. Vend Dos se pone "Ocupado": recibe el lead en el momento (no hay nadie Activo).
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000002';
select public.cambiar_mi_estado('ocupado');
reset role;
insert into r select 3, (select u.nombre from public.leads l join public.contactos c on c.id = l.contacto_id join public.usuarios u on u.id = l.vendedor_id
                         where c.canal_id = '5492804111111') = 'Vend Dos'
  and exists (select 1 from public.notificaciones n join public.usuarios u on u.id = n.usuario_id where u.email = 'v2@p21' and n.tipo = 'lead_asignado'),
  'al pasar a Ocupado recibe lo que estaba en cola, con notificación';

-- 3. Con uno Activo y otro Ocupado, el lead nuevo va al Activo aunque el Ocupado tenga menos asignaciones... y el Ocupado ya tiene 1.
update public.usuarios set estado = 'activo' where email = 'v1@p21';
insert into public.asignaciones (lead_id, vendedor_id, motivo)
select l.id, u.id, 'manual' from public.leads l, public.usuarios u where u.email = 'v1@p21' limit 2;
insert into public.contactos (canal, canal_id) values ('whatsapp', '5492804333333');
insert into public.leads (contacto_id, estado, modo, sucursal_id, sector)
select c.id, 'en_cola', 'humano', s.id, 'convencional' from public.contactos c, public.sucursales s where c.canal_id = '5492804333333' and s.nombre = 'A21';
select public.procesar_cola() \gset
insert into r select 4, (select u.nombre from public.leads l join public.contactos c on c.id = l.contacto_id join public.usuarios u on u.id = l.vendedor_id
                         where c.canal_id = '5492804333333') = 'Vend Uno',
  'el Activo tiene prioridad sobre el Ocupado';
insert into r select 5, public.bot_elegir_vendedor((select id from public.sucursales where nombre = 'A21'), 'convencional') = (select id from public.usuarios where email = 'v1@p21'),
  'el modo prueba del bot elige igual';

-- 4. Un desconectado no puede recibir aunque esté en horario; un estado inválido se rechaza.
update public.usuarios set estado = 'desconectado' where email in ('v1@p21', 'v2@p21');
insert into r select 6, public.bot_elegir_vendedor((select id from public.sucursales where nombre = 'A21'), 'convencional') is null, 'todos desconectados: nadie';
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000001';
do $$ begin
  perform public.cambiar_mi_estado('cualquiera');
  insert into r values (7, false, 'aceptó un estado inválido');
exception when others then insert into r values (7, true, 'estado inválido rechazado: ' || sqlerrm);
end $$;
reset role;

-- 5. Etapa y venta: el supervisor lleva el lead de Vend Dos a Ganado y lo vuelve atrás; la venta se borra.
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000003';
select public.cambiar_etapa_lead((select l.id from public.leads l join public.contactos c on c.id = l.contacto_id where c.canal_id = '5492804111111'), 6) as res \gset
reset role;
insert into r select 8, :'res' = 'venta' and exists (select 1 from public.ventas v join public.leads l on l.id = v.lead_id join public.contactos c on c.id = l.contacto_id
                                                     where c.canal_id = '5492804111111' and v.cliente_nombre = 'Juan Perez'),
  'supervisor lleva a Ganado: se registra la venta';
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000003';
select public.cambiar_etapa_lead((select l.id from public.leads l join public.contactos c on c.id = l.contacto_id where c.canal_id = '5492804111111'), 4) as res \gset
reset role;
insert into r select 9, :'res' = 'ok' and not exists (select 1 from public.ventas v join public.leads l on l.id = v.lead_id join public.contactos c on c.id = l.contacto_id
                                                    where c.canal_id = '5492804111111'),
  'supervisor lo vuelve atrás: la venta se borra (antes quedaba)';

-- 6. Un vendedor de otra sucursal no puede cambiar la etapa; la etapa queda como estaba.
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000004';
do $$ begin
  perform public.cambiar_etapa_lead((select l.id from public.leads l join public.contactos c on c.id = l.contacto_id where c.canal_id = '5492804111111'), 6);
  insert into r values (10, false, 'otro vendedor pudo cambiar la etapa');
exception when others then insert into r values (10, true, 'otro vendedor rechazado: ' || sqlerrm);
end $$;
reset role;
insert into r select 11, (select e.orden from public.leads l join public.contactos c on c.id = l.contacto_id join public.etapas_pipeline e on e.id = l.etapa_id
                          where c.canal_id = '5492804111111') = 4, 'la etapa no cambió';

-- 7. Si la venta no se puede borrar, la etapa tampoco cambia (todo o nada).
--    Vend Uno (dueño del lead 3333) lo lleva a Ganado; la venta se pasa a Vend B, así Vend Uno no la puede borrar.
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000001';
select public.cambiar_etapa_lead((select l.id from public.leads l join public.contactos c on c.id = l.contacto_id where c.canal_id = '5492804333333'), 6) as res \gset
reset role;
update public.ventas set vendedor_id = (select id from public.usuarios where email = 'vb@p21')
 where lead_id = (select l.id from public.leads l join public.contactos c on c.id = l.contacto_id where c.canal_id = '5492804333333');
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000001';
do $$ begin
  perform public.cambiar_etapa_lead((select l.id from public.leads l join public.contactos c on c.id = l.contacto_id where c.canal_id = '5492804333333'), 2);
  insert into r values (12, false, 'no avisó que no puede borrar la venta');
exception when others then insert into r values (12, true, 'avisa: ' || sqlerrm);
end $$;
reset role;
insert into r select 13, (select e.orden from public.leads l join public.contactos c on c.id = l.contacto_id join public.etapas_pipeline e on e.id = l.etapa_id
                          where c.canal_id = '5492804333333') = 6, 'la etapa quedó en Ganado (no quedó a medias)';

-- 8. Envío de mensajes del vendedor.
insert into public.mensajes (lead_id, direccion, autor_tipo, autor_usuario_id, tipo, contenido, estado_envio)
select l.id, 'saliente', 'vendedor', u.id, 'texto', 'hola desde el CRM', 'pendiente'
  from public.leads l join public.contactos c on c.id = l.contacto_id, public.usuarios u where c.canal_id = '5492804111111' and u.email = 'v2@p21';
insert into public.mensajes (lead_id, direccion, autor_tipo, autor_usuario_id, tipo, contenido, estado_envio)
select l.id, 'saliente', 'vendedor', u.id, 'plantilla', 'plantilla', 'pendiente'
  from public.leads l join public.contactos c on c.id = l.contacto_id, public.usuarios u where c.canal_id = 't21' and u.email = 'v2@p21';
insert into public.contactos (canal, canal_id, telefono) values ('presencial', 'p21b', '123');
insert into public.leads (contacto_id, estado, modo) select id, 'derivado', 'humano' from public.contactos where canal_id = 'p21b';
insert into public.mensajes (lead_id, direccion, autor_tipo, autor_usuario_id, tipo, contenido, estado_envio)
select l.id, 'saliente', 'vendedor', u.id, 'plantilla', 'plantilla', 'pendiente'
  from public.leads l join public.contactos c on c.id = l.contacto_id, public.usuarios u where c.canal_id = 'p21b' and u.email = 'v2@p21';

create temp table tomados as select * from public.crm_tomar_envios();
insert into r select 14, (select count(*) from tomados) = 2
  and exists (select 1 from tomados where tipo = 'texto' and para = '542804111111')
  and exists (select 1 from tomados where tipo = 'plantilla' and para = '542804222222'),
  'toma texto y plantilla con el número bien armado: ' || (select string_agg(tipo || '→' || para, ', ') from tomados);
insert into r select 15, (select estado_envio from public.mensajes m join public.leads l on l.id = m.lead_id join public.contactos c on c.id = l.contacto_id where c.canal_id = 'p21b') = 'fallido',
  'sin número válido: queda "no se pudo enviar"';
insert into r select 16, (select count(*) from public.crm_tomar_envios()) = 0, 'una segunda llamada no vuelve a tomar los mismos (no se mandan dos veces)';
select public.bot_marcar_envio((select mensaje_id from tomados where tipo = 'texto'), 'enviado', 'wamid.prueba21') as marcado \gset
insert into r select 17, :'marcado'::boolean and (select estado_envio from public.mensajes where canal_mensaje_id = 'wamid.prueba21') = 'enviado', 'marca enviado';
-- Uno que quedó "enviando" más de 15 minutos pasa a fallido.
update public.mensajes set envio_tomado_en = now() - interval '20 minutes' where id = (select mensaje_id from tomados where tipo = 'plantilla');
select count(*) from public.crm_tomar_envios() \gset
insert into r select 18, (select estado_envio from public.mensajes where id = (select mensaje_id from tomados where tipo = 'plantilla')) = 'fallido',
  'enviando trabado más de 15 minutos: fallido';
insert into r select 19, public.numero_whatsapp('549 280 411-1111') = '542804111111' and public.numero_whatsapp('2804111111') = '542804111111'
  and public.numero_whatsapp('542804111111') = '542804111111' and public.numero_whatsapp('280 15 4111111') is null, 'normaliza números';

-- 9. Permisos: un usuario logueado no puede tomar envíos ni procesar la cola a mano.
set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000001';
do $$ begin
  perform public.crm_tomar_envios();
  insert into r values (20, false, 'un usuario pudo tomar envíos');
exception when insufficient_privilege then insert into r values (20, true, 'crm_tomar_envios cerrado a usuarios');
end $$;
do $$ begin
  perform public.procesar_cola();
  insert into r values (21, false, 'un usuario pudo procesar la cola');
exception when insufficient_privilege then insert into r values (21, true, 'procesar_cola cerrado a usuarios');
end $$;
reset role;

select n, case when ok then 'OK' else 'FALLA' end as resultado, detalle from r order by n;
rollback;
