-- Prueba de la Parte 22 (adjuntos desde el CRM). Se deshace al final (rollback).
\set ON_ERROR_STOP 1
begin;
create or replace function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('prueba.uid', true), '')::uuid $$;
grant usage on schema auth, storage to authenticated;
grant execute on function auth.uid() to authenticated;
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' and tablename <> 'notificaciones' loop
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;
grant usage on all sequences in schema public to authenticated;
grant select, insert on storage.objects to authenticated;
create temp table r (n int, ok boolean, detalle text);
grant all on r to authenticated;
create temp table ids (propio bigint, ajeno bigint);
grant select on ids to authenticated;

do $$
declare s bigint; v bigint; c1 bigint; c2 bigint; l1 bigint; l2 bigint;
begin
  insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000011', 'v@p22');
  insert into public.sucursales (nombre) values ('S22') returning id into s;
  insert into public.usuarios (nombre, email, rol, sucursal_id, sector, auth_id)
  values ('Vend 22', 'v@p22', 'vendedor', s, 'convencional', '00000000-0000-0000-0000-000000000011')
  on conflict (email) do update set rol = excluded.rol, sucursal_id = excluded.sucursal_id, auth_id = excluded.auth_id
  returning id into v;
  insert into public.contactos (canal, canal_id) values ('whatsapp', '5492804555555') returning id into c1;
  insert into public.contactos (canal, canal_id) values ('whatsapp', '5492804666666') returning id into c2;
  insert into public.leads (contacto_id, estado, modo, sucursal_id, vendedor_id) values (c1, 'derivado', 'humano', s, v) returning id into l1;
  insert into public.leads (contacto_id, estado, modo) values (c2, 'derivado', 'humano') returning id into l2;
  insert into ids values (l1, l2);
end $$;

set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000011';
do $$ declare p bigint; a bigint; begin
  select propio, ajeno into p, a from ids;
  begin
    insert into storage.objects (bucket_id, name) values ('mensajes', 'crm/' || p || '/1-foto.jpg');
    insert into r values (1, true, 'sube a la carpeta de su lead');
  exception when others then insert into r values (1, false, 'no pudo subir a su lead: ' || sqlerrm); end;
  begin
    insert into storage.objects (bucket_id, name) values ('mensajes', 'crm/' || a || '/1-foto.jpg');
    insert into r values (2, false, 'subió a la carpeta de un lead ajeno');
  exception when others then insert into r values (2, true, 'lead ajeno: rechazado'); end;
  begin
    insert into storage.objects (bucket_id, name) values ('mensajes', '4/archivo-del-bot.png');
    insert into r values (3, false, 'subió fuera de crm/');
  exception when others then insert into r values (3, true, 'fuera de crm/: rechazado'); end;
  begin
    insert into public.mensajes (lead_id, direccion, autor_tipo, autor_usuario_id, tipo, contenido, media_url, estado_envio)
    values (p, 'saliente', 'vendedor', public.mi_usuario_id(), 'imagen', 'mirá', '4/archivo-del-bot.png', 'pendiente');
    insert into r values (4, false, 'pudo apuntar a un archivo de otra conversación');
  exception when others then insert into r values (4, true, 'apuntar a un archivo ajeno: rechazado'); end;
  insert into public.mensajes (lead_id, direccion, autor_tipo, autor_usuario_id, tipo, contenido, media_url, estado_envio)
  values (p, 'saliente', 'vendedor', public.mi_usuario_id(), 'imagen', 'mirá', 'crm/' || p || '/1-foto.jpg', 'pendiente');
  insert into r values (5, true, 'mensaje con su archivo guardado');
end $$;
reset role;

create temp table tomados as select * from public.crm_tomar_envios();
insert into r select 6, exists (select 1 from tomados t, ids where t.tipo = 'imagen' and t.media_url = 'crm/' || ids.propio || '/1-foto.jpg' and t.para = '542804555555' and t.contenido = 'mirá'),
  'n8n recibe tipo, archivo, texto y número';

select n, case when ok then 'OK' else 'FALLA' end as resultado, detalle from r order by n;
rollback;
