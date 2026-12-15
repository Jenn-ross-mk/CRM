-- Parte 18: resultado del envío a Meta.
-- El bot guarda cada respuesta de WhatsApp como 'pendiente'; después de mandarla a Meta,
-- n8n marca si salió ('enviado', con el ID que devuelve Meta) o no ('fallido').
-- Solo cambia mensajes salientes del bot o de un vendedor que todavía estén 'pendiente'.

create or replace function public.bot_marcar_envio(
  p_mensaje_id bigint, p_estado text, p_canal_mensaje_id text default null)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if p_estado not in ('enviado', 'fallido') then
    raise exception 'estado inválido: %', p_estado;
  end if;

  update public.mensajes
     set estado_envio = p_estado,
         canal_mensaje_id = coalesce(nullif(trim(p_canal_mensaje_id), ''), canal_mensaje_id)
   where id = p_mensaje_id
     and direccion = 'saliente'
     and estado_envio = 'pendiente';

  return found;
end;
$$;

revoke execute on function public.bot_marcar_envio(bigint, text, text) from public, anon, authenticated;
grant execute on function public.bot_marcar_envio(bigint, text, text) to service_role;
