-- Parte 32: el bot contesta una sola vez cuando el cliente manda varios mensajes seguidos.
--
-- Caso real: el cliente manda un audio ("te mando fotos del auto") y la foto 20 segundos después.
-- El bot empezó a contestar el audio y, mientras lo escribía, llegó la foto: el bot contestó las dos cosas
-- por separado, cada una con el saludo.
--
-- Ahora, al guardar la respuesta: si el cliente escribió algo nuevo antes de que saliera la primera parte
-- de esa respuesta, esa respuesta no se manda. La contesta el mensaje nuevo, que junta todo lo pendiente
-- (incluido lo anterior). Además se borra de la memoria del bot esa respuesta que no salió, para que no
-- crea que le dijo algo al cliente.
-- Solo mientras el chat es del bot: si el bot lo derivó en esa respuesta, la respuesta sale igual (es el
-- aviso al cliente y el mensaje nuevo ya no lo contesta el bot).
create or replace function public.bot_registrar_respuesta(
  p_lead_id bigint, p_desde_mensaje bigint, p_tipo text, p_contenido text, p_media_url text,
  p_estado_envio text default 'pendiente')
returns bigint language plpgsql security definer set search_path = public as $$
declare
  v_modo     text;
  v_estado   text;
  v_desde    timestamptz;
  v_primera  bigint;
  v_sesion   text;
  v_anterior bigint;
  v_texto    text;
  v_humano   integer;
begin
  select modo, estado into v_modo, v_estado from public.leads where id = p_lead_id for update;
  if not found then
    return null;
  end if;
  select creado_en into v_desde from public.mensajes where id = p_desde_mensaje and lead_id = p_lead_id;

  if v_estado = 'cerrado' or (v_modo <> 'bot' and (
       exists (select 1 from public.mensajes m
                where m.lead_id = p_lead_id and m.autor_tipo = 'vendedor' and m.id > coalesce(p_desde_mensaje, 0))
    or exists (select 1 from public.lead_historial h
                where h.lead_id = p_lead_id and h.usuario_id is not null and h.creado_en >= coalesce(v_desde, now()))))
  then
    if not exists (select 1 from public.lead_historial h
                    where h.lead_id = p_lead_id and h.creado_en >= coalesce(v_desde, now())
                      and h.descripcion = 'El bot no envió su respuesta: una persona tomó el chat') then
      insert into public.lead_historial (lead_id, tipo, descripcion)
      values (p_lead_id, 'sistema', 'El bot no envió su respuesta: una persona tomó el chat');
    end if;
    return null;
  end if;

  -- ¿El cliente escribió de nuevo antes de que saliera la primera parte de esta respuesta?
  if v_modo = 'bot' and p_desde_mensaje is not null then
    select min(id) into v_primera from public.mensajes
     where lead_id = p_lead_id and direccion = 'saliente' and autor_tipo = 'bot' and id > p_desde_mensaje;
    if exists (select 1 from public.mensajes
                where lead_id = p_lead_id and direccion = 'entrante' and id > p_desde_mensaje
                  and id < coalesce(v_primera, 9223372036854775807)) then
      -- Solo con la primera parte: se saca de la memoria del bot lo que contestó y no salió.
      -- La memoria guarda como "human" exactamente el texto que armó bot_mensajes_pendientes; si no
      -- coincide, no se borra nada.
      if v_primera is null then
        select c.canal || ':' || c.canal_id into v_sesion
          from public.leads l join public.contactos c on c.id = l.contacto_id where l.id = p_lead_id;
        select max(id) into v_anterior from public.mensajes
         where lead_id = p_lead_id and direccion = 'saliente' and id < p_desde_mensaje;
        select string_agg(
                 case m.tipo
                   when 'texto' then coalesce(m.contenido, '')
                   else '[' || case m.tipo when 'imagen' then 'El cliente envió una imagen'
                                           when 'audio' then 'Audio del cliente'
                                           else 'El cliente envió un documento' end
                        || coalesce(': ' || t.texto, '') || ']'
                        || coalesce(' ' || nullif(trim(m.contenido), ''), '')
                 end, E'\n' order by m.id)
          into v_texto
          from public.mensajes m
          left join public.mensaje_transcripciones t on t.mensaje_id = m.id
         where m.lead_id = p_lead_id and m.direccion = 'entrante'
           and m.id > coalesce(v_anterior, 0) and m.id <= p_desde_mensaje;

        select max(id) into v_humano from public.n8n_chat_histories
         where session_id = v_sesion and message->>'type' = 'human' and message->>'content' = coalesce(v_texto, '');
        if v_humano is not null then
          delete from public.n8n_chat_histories
           where session_id = v_sesion
             and (id = v_humano
                  or id = (select min(h.id) from public.n8n_chat_histories h
                            where h.session_id = v_sesion and h.id > v_humano and h.message->>'type' = 'ai'));
        end if;
      end if;
      return null;
    end if;
  end if;

  return public.bot_registrar_saliente(p_lead_id, p_tipo, p_contenido, p_media_url, null, p_estado_envio);
end;
$$;
revoke execute on function public.bot_registrar_respuesta(bigint, bigint, text, text, text, text) from public, anon, authenticated;
grant execute on function public.bot_registrar_respuesta(bigint, bigint, text, text, text, text) to service_role;
