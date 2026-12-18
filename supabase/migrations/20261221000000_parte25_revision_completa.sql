-- =============================================================
-- Parte 25 — Arreglos de la revisión completa (CRM + bot)
--
-- 1. Seguimiento automático del bot: la base devuelve a qué número mandarlo (n8n lo envía y marca si salió).
--    Un mensaje del bot que quedó "pendiente" más de un día pasa a "no se pudo enviar".
-- 2. Un número nuevo que escribe por WhatsApp sigue en la conversación que ya tenía ese teléfono
--    (cliente cargado a mano o al que se le mandó la plantilla), en lugar de crear otra.
-- 3. Al dar de baja a un vendedor, sus conversaciones abiertas pasan a "Sin asignar".
-- 10. El bot no manda su respuesta si mientras la armaba una persona tomó el chat.
--
-- Resultado esperado: "Success. No rows returned".
-- =============================================================

-- ---------- 1. Seguimiento del bot ----------
-- Igual que antes, y además devuelve "para" (el número de WhatsApp) y el texto, para que n8n lo envíe. En el chat de prueba no se manda nada:
-- queda como enviado (igual que las respuestas del bot en la prueba). Si el contacto no tiene un número de
-- WhatsApp válido, queda como "no se pudo enviar".
create or replace function public.bot_enviar_seguimiento(p_lead_id bigint, p_seguimiento integer, p_texto text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_texto   text := nullif(trim(p_texto), '');
  v_sesion  text;
  v_prueba  boolean;
  v_para    text;
  v_mensaje bigint;
begin
  if v_texto is null then
    return jsonb_build_object('enviar', false, 'motivo', 'texto vacío');
  end if;

  -- Bloquea el lead para que dos ejecuciones al mismo tiempo no manden el mismo seguimiento.
  perform 1 from public.leads where id = p_lead_id for update;

  if not public.bot_toca_seguimiento(p_lead_id)
     or (select seguimiento_n + 1 from public.leads where id = p_lead_id) is distinct from p_seguimiento then
    return jsonb_build_object('enviar', false, 'motivo', 'ya no corresponde');
  end if;

  select c.canal || ':' || c.canal_id, c.es_prueba,
         case when c.canal = 'whatsapp' then public.numero_whatsapp(c.canal_id) end
    into v_sesion, v_prueba, v_para
    from public.leads l join public.contactos c on c.id = l.contacto_id
   where l.id = p_lead_id;

  v_mensaje := public.bot_registrar_saliente(p_lead_id, 'texto', v_texto, null, null,
                 case when v_prueba then 'enviado' when v_para is null then 'fallido' else 'pendiente' end);

  update public.leads set seguimiento_n = p_seguimiento where id = p_lead_id;
  insert into public.lead_historial (lead_id, tipo, descripcion)
  values (p_lead_id, 'seguimiento', 'El bot envió el seguimiento ' || p_seguimiento);

  -- Memoria de la IA, con el mismo formato que guarda n8n (Postgres Chat Memory).
  insert into public.n8n_chat_histories (session_id, message)
  values (v_sesion, jsonb_build_object(
    'type', 'ai', 'content', v_texto, 'tool_calls', '[]'::jsonb, 'invalid_tool_calls', '[]'::jsonb,
    'additional_kwargs', '{}'::jsonb, 'response_metadata', '{}'::jsonb));

  return jsonb_build_object('enviar', not v_prueba and v_para is not null, 'mensaje_id', v_mensaje, 'para', v_para, 'texto', v_texto);
end;
$$;
revoke execute on function public.bot_enviar_seguimiento(bigint, integer, text) from public, anon, authenticated;

-- Los mensajes del CRM y del bot que no salieron en un día pasan a "no se pudo enviar" (antes solo los del CRM:
-- uno del bot podía quedar "pendiente" para siempre si n8n se cortaba a mitad del envío).
create or replace function public.crm_tomar_envios(p_mensaje_id bigint default null)
returns table (mensaje_id bigint, tipo text, contenido text, media_url text, para text)
language plpgsql security definer set search_path = public as $$
begin
  update public.mensajes m set estado_envio = 'fallido'
   where m.direccion = 'saliente'
     and ((m.autor_tipo in ('vendedor', 'bot') and m.estado_envio = 'pendiente' and m.creado_en < now() - interval '1 day')
       or (m.autor_tipo = 'vendedor' and m.estado_envio = 'enviando' and m.envio_tomado_en < now() - interval '15 minutes'));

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

-- ---------- 2. WhatsApp: seguir la conversación que ya tenía ese teléfono ----------
-- Antes: un número que escribía por primera vez por WhatsApp siempre creaba una conversación nueva, aunque ese
-- cliente ya estuviera en el CRM (cargado a mano con su teléfono, o con la plantilla enviada desde el CRM).
-- Ahora, si ese contacto de WhatsApp todavía no tiene conversación, se busca por teléfono y se sigue la última
-- que tenga ese cliente: pasa a este contacto de WhatsApp (así las respuestas del CRM le llegan a este número).
-- Si estaba cerrada, se reabre como siempre que el cliente vuelve a escribir.
create or replace function public.bot_registrar_entrante(
  p_canal text, p_canal_id text, p_nombre text, p_telefono text,
  p_tipo text, p_contenido text, p_media_url text, p_canal_mensaje_id text,
  p_es_prueba boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_contacto bigint;
  v_lead bigint;
  v_nuevo boolean := false;
  v_mensaje bigint;
  v_tipo text := case when p_tipo in ('texto', 'imagen', 'audio', 'documento') then p_tipo else 'texto' end;
begin
  if p_canal_mensaje_id is not null then
    select lead_id into v_lead from public.mensajes where canal_mensaje_id = p_canal_mensaje_id;
    if found then
      return jsonb_build_object('duplicado', true, 'lead_id', v_lead);
    end if;
  end if;

  -- El alta o actualización del contacto bloquea su fila: dos mensajes simultáneos del mismo número esperan
  -- uno al otro y terminan en la misma conversación.
  insert into public.contactos (canal, canal_id, nombre_perfil, telefono, es_prueba)
  values (p_canal, p_canal_id, nullif(trim(p_nombre), ''), nullif(trim(p_telefono), ''), p_es_prueba)
  on conflict (canal, canal_id) do update
    set nombre_perfil = coalesce(excluded.nombre_perfil, contactos.nombre_perfil),
        telefono      = coalesce(contactos.telefono, excluded.telefono)
  returning id into v_contacto;

  select id into v_lead from public.leads where contacto_id = v_contacto order by creado_en desc, id desc limit 1;

  if v_lead is null and p_canal = 'whatsapp' and not p_es_prueba then
    select t.lead_id into v_lead from public.leads_por_telefono(p_canal_id) t limit 1;
    if v_lead is not null then
      perform 1 from public.leads where id = v_lead for update;
      update public.leads set contacto_id = v_contacto where id = v_lead;
      insert into public.lead_historial (lead_id, tipo, descripcion)
      values (v_lead, 'sistema', 'El cliente escribió por WhatsApp: la conversación sigue en este chat');
    end if;
  end if;

  if v_lead is null then
    insert into public.leads (contacto_id, modo, estado, leido)
    values (v_contacto, 'bot', 'en_conversacion', false)
    returning id into v_lead;
    v_nuevo := true;
    insert into public.lead_historial (lead_id, tipo, descripcion)
    values (v_lead, 'sistema', 'Lead creado por el bot (' || p_canal || ')');
  end if;

  begin
    insert into public.mensajes (lead_id, direccion, autor_tipo, tipo, contenido, media_url, canal_mensaje_id)
    values (v_lead, 'entrante', 'cliente', v_tipo, p_contenido, p_media_url, p_canal_mensaje_id)
    returning id into v_mensaje;
  exception when unique_violation then
    return jsonb_build_object('duplicado', true, 'lead_id', v_lead);
  end;

  return public.bot_datos_lead(v_lead)
    || jsonb_build_object('duplicado', false, 'nuevo', v_nuevo, 'mensaje_id', v_mensaje);
end;
$$;
revoke execute on function public.bot_registrar_entrante(text, text, text, text, text, text, text, text, boolean) from public, anon, authenticated;

-- ---------- 3. Baja de un vendedor ----------
-- Lo mismo que ya pasa al eliminarlo (Parte 20): sus conversaciones abiertas quedan para asignación manual.
-- Es un disparador, así funciona venga la baja de donde venga.
create or replace function public.al_dar_de_baja_usuario()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.lead_historial (lead_id, tipo, descripcion)
  select id, 'sistema', 'Su vendedor (' || new.nombre || ') fue dado de baja: queda para asignación manual'
    from public.leads
   where vendedor_id = new.id and estado not in ('cerrado', 'no_contactar');

  update public.leads
     set estado = 'asignacion_manual', vendedor_id = null
   where vendedor_id = new.id and estado not in ('cerrado', 'no_contactar');
  return null;
end;
$$;
revoke execute on function public.al_dar_de_baja_usuario() from public, anon, authenticated;

drop trigger if exists al_dar_de_baja_usuario on public.usuarios;
create trigger al_dar_de_baja_usuario
after update of activo on public.usuarios
for each row when (old.activo and not new.activo)
execute function public.al_dar_de_baja_usuario();

-- ---------- 10. Respuesta del bot cuando una persona tomó el chat ----------
-- Guarda una respuesta del bot solo si el chat sigue siendo del bot. Devuelve null (y no guarda nada) si,
-- desde el mensaje del cliente que se está respondiendo, una persona tomó el chat: un vendedor escribió,
-- alguien lo asignó, le puso la etiqueta "humano" o lo cerró. Si el que lo pasó a un vendedor fue el propio
-- bot (derivación), la respuesta sí se guarda: es el mensaje en que le avisa al cliente.
create or replace function public.bot_registrar_respuesta(
  p_lead_id bigint, p_desde_mensaje bigint, p_tipo text, p_contenido text, p_media_url text,
  p_estado_envio text default 'pendiente')
returns bigint language plpgsql security definer set search_path = public as $$
declare
  v_modo   text;
  v_estado text;
  v_desde  timestamptz;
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

  return public.bot_registrar_saliente(p_lead_id, p_tipo, p_contenido, p_media_url, null, p_estado_envio);
end;
$$;
revoke execute on function public.bot_registrar_respuesta(bigint, bigint, text, text, text, text) from public, anon, authenticated;
grant execute on function public.bot_registrar_respuesta(bigint, bigint, text, text, text, text) to service_role;
