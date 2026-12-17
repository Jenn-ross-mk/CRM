-- Prueba de la Parte 23 (fotos de perfil). Se deshace al final (rollback).
\set ON_ERROR_STOP 1
begin;
create or replace function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('prueba.uid', true), '')::uuid $$;
grant usage on schema auth, storage to authenticated;
grant execute on function auth.uid() to authenticated;
grant select on public.usuarios to authenticated;
grant select, insert, update, delete on storage.objects to authenticated;
create temp table r (n int, ok boolean, detalle text);
grant all on r to authenticated;
create temp table ids (yo bigint, otro bigint);
grant select on ids to authenticated;

do $$
declare s bigint; a bigint; b bigint;
begin
  insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000023', 'a@p23'), ('00000000-0000-0000-0000-000000000024', 'b@p23');
  insert into public.sucursales (nombre) values ('S23') returning id into s;
  insert into public.usuarios (nombre, email, rol, sucursal_id, sector, auth_id)
  values ('Vend 23', 'a@p23', 'vendedor', s, 'convencional', '00000000-0000-0000-0000-000000000023') returning id into a;
  insert into public.usuarios (nombre, email, rol, sucursal_id, sector, auth_id)
  values ('Otro 23', 'b@p23', 'vendedor', s, 'convencional', '00000000-0000-0000-0000-000000000024') returning id into b;
  insert into ids values (a, b);
end $$;

insert into r select 0, (select public and file_size_limit = 2097152 from storage.buckets where id = 'perfiles'), 'carpeta pública de 2 MB';

set role authenticated; set prueba.uid = '00000000-0000-0000-0000-000000000023';
do $$ declare yo bigint; otro bigint; u text; begin
  select i.yo, i.otro into yo, otro from ids i;
  begin
    insert into storage.objects (bucket_id, name) values ('perfiles', yo || '/1.jpg');
    insert into r values (1, true, 'sube a su carpeta');
  exception when others then insert into r values (1, false, sqlerrm); end;
  begin
    insert into storage.objects (bucket_id, name) values ('perfiles', otro || '/1.jpg');
    insert into r values (2, false, 'subió a la carpeta de otro');
  exception when insufficient_privilege then insert into r values (2, true, 'no sube a la carpeta de otro'); end;
  u := 'https://smoadkhizrrfkokxptex.supabase.co/storage/v1/object/public/perfiles/' || yo || '/1.jpg';
  perform public.cambiar_mi_foto(u);
  insert into r values (3, (select foto_url = u from public.usuarios where id = yo), 'guarda su foto');
  begin
    perform public.cambiar_mi_foto('https://smoadkhizrrfkokxptex.supabase.co/storage/v1/object/public/perfiles/' || otro || '/1.jpg');
    insert into r values (4, false, 'aceptó la foto de otro');
  exception when others then insert into r values (4, true, 'rechaza la foto de otra carpeta'); end;
  begin
    perform public.cambiar_mi_foto('https://malicioso.com/storage/v1/object/public/perfiles/' || yo || '/1.jpg');
    insert into r values (5, false, 'aceptó otro sitio');
  exception when others then insert into r values (5, true, 'rechaza otro sitio'); end;
  insert into r values (6, (select foto_url is null from public.usuarios where id = otro), 'no cambia la foto del otro');
  perform public.cambiar_mi_foto(null);
  insert into r values (7, (select foto_url is null from public.usuarios where id = yo), 'quita su foto');
end $$;
reset role;

select n, case when ok then 'OK' else 'FALLA' end as resultado, detalle from r order by n;
rollback;
