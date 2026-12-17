-- Parte 22: el vendedor puede adjuntar archivos (fotos y documentos) desde el chat del CRM,
-- y las notas internas aparecen al momento en el chat de los demás usuarios.
--   1. Desde el CRM se pueden subir archivos a la carpeta privada "mensajes", solo dentro de
--      crm/<id del lead>/ y solo de un lead que el usuario puede ver.
--   2. Un mensaje del vendedor solo puede apuntar a un archivo de esa carpeta de su lead
--      (así nadie puede "pedir prestado" un archivo de otra conversación).
--   3. crm_tomar_envios() también devuelve el archivo, para que n8n lo mande por WhatsApp.
--   4. Las notas internas llegan al momento al CRM abierto (Supabase Realtime), como los mensajes.
--
-- Resultado esperado: "Success. No rows returned".

-- 1. Subir archivos desde el CRM.
drop policy if exists "mensajes: subir archivos desde el CRM" on storage.objects;
create policy "mensajes: subir archivos desde el CRM"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'mensajes'
  and (storage.foldername(name))[1] = 'crm'
  and (storage.foldername(name))[2] ~ '^\d+$'
  and public.puede_ver_lead(((storage.foldername(name))[2])::bigint)
);

-- 2. El archivo de un mensaje del vendedor tiene que ser de la carpeta de su lead.
drop policy if exists mensajes_alta on public.mensajes;
create policy mensajes_alta on public.mensajes for insert to authenticated with check (
  public.puede_ver_lead(lead_id)
  and direccion = 'saliente'
  and autor_tipo = 'vendedor'
  and autor_usuario_id = public.mi_usuario_id()
  and (media_url is null or media_url like 'crm/' || lead_id || '/%')
);

-- 3. Igual que en la Parte 21, ahora con el archivo (media_url).
drop function if exists public.crm_tomar_envios(bigint);
create function public.crm_tomar_envios(p_mensaje_id bigint default null)
returns table (mensaje_id bigint, tipo text, contenido text, media_url text, para text)
language plpgsql security definer set search_path = public as $$
begin
  update public.mensajes m set estado_envio = 'fallido'
   where m.autor_tipo = 'vendedor'
     and ((m.estado_envio = 'pendiente' and m.creado_en < now() - interval '1 day')
       or (m.estado_envio = 'enviando' and m.envio_tomado_en < now() - interval '15 minutes'));

  return query
  with elegidos as (
    select m.id
      from public.mensajes m
     where m.autor_tipo = 'vendedor' and m.direccion = 'saliente' and m.estado_envio = 'pendiente'
       and (p_mensaje_id is null or m.id = p_mensaje_id)
     order by m.id
     limit 50
     for update skip locked
  ), destino as (
    select e.id,
           public.numero_whatsapp(case when c.canal = 'whatsapp' then c.canal_id else coalesce(c.telefono, c.canal_id) end) as para
      from elegidos e
      join public.mensajes m on m.id = e.id
      join public.leads l on l.id = m.lead_id
      join public.contactos c on c.id = l.contacto_id
  ), marcados as (
    update public.mensajes m
       set estado_envio = case when d.para is null then 'fallido' else 'enviando' end,
           envio_tomado_en = now()
      from destino d
     where m.id = d.id
    returning m.id, m.tipo, m.contenido, m.media_url, d.para
  )
  select k.id, k.tipo, k.contenido, k.media_url, k.para
    from marcados k
   where k.para is not null
   order by k.id;
end;
$$;
revoke execute on function public.crm_tomar_envios(bigint) from public, anon, authenticated;
grant execute on function public.crm_tomar_envios(bigint) to service_role;

-- 4. Notas internas en vivo (si ya estaban agregadas, no hace nada).
do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'notas') then
    alter publication supabase_realtime add table public.notas;
  end if;
end $$;
