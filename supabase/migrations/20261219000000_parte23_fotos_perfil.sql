-- Parte 23: cada usuario puede subir su propia foto de perfil desde "Mi cuenta".
--   1. Carpeta pública "perfiles" para las fotos (se ven en el menú, el chat, la lista de usuarios y el podio).
--      Solo fotos (JPG, PNG o WEBP) de hasta 2 MB.
--   2. Cada usuario solo puede subir, cambiar o borrar archivos dentro de su propia carpeta: perfiles/<su id>/...
--   3. cambiar_mi_foto(url): guarda la foto del usuario logueado. Solo acepta una foto de su propia carpeta
--      (o vacío, para quitarla). La tabla usuarios la sigue modificando solo el admin.
--
-- Resultado esperado: "Success. No rows returned".

-- 1. Carpeta de fotos.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('perfiles', 'perfiles', true, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- 2. Cada uno, solo en su carpeta.
drop policy if exists "perfiles: subir mi foto" on storage.objects;
create policy "perfiles: subir mi foto"
on storage.objects for insert to authenticated
with check (bucket_id = 'perfiles' and (storage.foldername(name))[1] = public.mi_usuario_id()::text);

drop policy if exists "perfiles: cambiar mi foto" on storage.objects;
create policy "perfiles: cambiar mi foto"
on storage.objects for update to authenticated
using (bucket_id = 'perfiles' and (storage.foldername(name))[1] = public.mi_usuario_id()::text)
with check (bucket_id = 'perfiles' and (storage.foldername(name))[1] = public.mi_usuario_id()::text);

drop policy if exists "perfiles: borrar mi foto" on storage.objects;
create policy "perfiles: borrar mi foto"
on storage.objects for delete to authenticated
using (bucket_id = 'perfiles' and (storage.foldername(name))[1] = public.mi_usuario_id()::text);

-- 3. Guardar la foto propia.
create or replace function public.cambiar_mi_foto(p_url text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_yo bigint := public.mi_usuario_id();
begin
  if v_yo is null then
    raise exception 'No hay un usuario logueado.';
  end if;
  if p_url is not null and p_url !~ ('^https://[a-z0-9]+\.supabase\.co/storage/v1/object/public/perfiles/' || v_yo || '/[A-Za-z0-9._-]+$') then
    raise exception 'La foto tiene que estar en tu carpeta de perfiles.';
  end if;
  update public.usuarios set foto_url = p_url where id = v_yo;
end;
$$;
revoke execute on function public.cambiar_mi_foto(text) from public, anon;
grant execute on function public.cambiar_mi_foto(text) to authenticated;
