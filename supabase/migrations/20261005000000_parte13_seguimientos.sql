-- =============================================================
-- Parte 13 — Seguimientos del bot: momento correcto y memoria
-- =============================================================
-- Qué corrige:
--   1. El seguimiento 2 se medía solo desde el último mensaje del cliente. Si el seguimiento 1 quedaba
--      esperando por la noche (fuera de 7 a 22 h), a las 7 salían los dos seguidos. Ahora el seguimiento 2
--      además espera 90 minutos desde el último mensaje del bot (el seguimiento 1).
--   2. Meta solo deja mandar texto libre dentro de las 24 horas desde el último mensaje del cliente.
--      Pasadas 23 horas ya no se manda ningún seguimiento.
--   3. El seguimiento no quedaba en la memoria de la IA: si el cliente contestaba "sí", el bot no sabía a qué.
--      bot_enviar_seguimiento guarda en un solo paso: el mensaje en el CRM, el número de seguimiento,
--      el historial y la memoria de la IA. Si el seguimiento ya no corresponde (por ejemplo, el cliente
--      escribió mientras tanto, o se ejecutó dos veces), no guarda nada y devuelve enviar = false.
--   bot_registrar_seguimiento queda reemplazada por bot_enviar_seguimiento.
--
-- Resultado esperado: "Success. No rows returned".

-- Condiciones de un seguimiento para un lead (las usan las dos funciones de abajo, así nunca se contradicen).
create or replace function public.bot_toca_seguimiento(p_lead_id bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from public.leads l
    where l.id = p_lead_id
      and (now() at time zone 'America/Argentina/Buenos_Aires')::time between time '07:00' and time '22:00'
      and l.modo = 'bot' and l.vendedor_id is null and l.estado = 'en_conversacion'
      and l.seguimiento_n < 2
      and l.ultima_interaccion is not null
      and now() - l.ultima_interaccion >= case when l.seguimiento_n = 0 then interval '30 minutes' else interval '2 hours' end
      and now() - l.ultima_interaccion < interval '23 hours'
      and not exists (select 1 from public.mensajes m where m.lead_id = l.id and m.autor_tipo = 'vendedor')
      and not exists (select 1 from public.lead_etiquetas le join public.etiquetas e on e.id = le.etiqueta_id
                      where le.lead_id = l.id and lower(e.nombre) = 'humano')
      and exists (
        select 1 from (
          select m.direccion, m.creado_en from public.mensajes m
          where m.lead_id = l.id order by m.creado_en desc, m.id desc limit 1
        ) ult
        where ult.direccion = 'saliente'
          and (l.seguimiento_n = 0 or now() - ult.creado_en >= interval '90 minutes')
      )
  )
$$;

-- Leads a los que les toca un seguimiento ahora.
create or replace function public.bot_leads_para_seguimiento()
returns table (lead_id bigint, seguimiento integer, canal text, canal_id text, nombre text, es_prueba boolean)
language sql stable security definer set search_path = public as $$
  select l.id, l.seguimiento_n + 1, c.canal, c.canal_id, coalesce(l.nombre_cliente, c.nombre_perfil), c.es_prueba
  from public.leads l
  join public.contactos c on c.id = l.contacto_id
  where l.modo = 'bot' and l.seguimiento_n < 2 and l.ultima_interaccion > now() - interval '23 hours'
    and public.bot_toca_seguimiento(l.id)
  order by l.ultima_interaccion
  limit 50
$$;

-- Guarda el seguimiento antes de mandarlo a Meta. Devuelve enviar = true solo si correspondía.
create or replace function public.bot_enviar_seguimiento(p_lead_id bigint, p_seguimiento integer, p_texto text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_texto text := nullif(trim(p_texto), '');
  v_sesion text;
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

  v_mensaje := public.bot_registrar_saliente(p_lead_id, 'texto', v_texto, null, null, 'pendiente');

  update public.leads set seguimiento_n = p_seguimiento where id = p_lead_id;
  insert into public.lead_historial (lead_id, tipo, descripcion)
  values (p_lead_id, 'seguimiento', 'El bot envió el seguimiento ' || p_seguimiento);

  -- Memoria de la IA, con el mismo formato que guarda n8n (Postgres Chat Memory).
  select c.canal || ':' || c.canal_id into v_sesion
  from public.leads l join public.contactos c on c.id = l.contacto_id where l.id = p_lead_id;
  insert into public.n8n_chat_histories (session_id, message)
  values (v_sesion, jsonb_build_object(
    'type', 'ai', 'content', v_texto, 'tool_calls', '[]'::jsonb, 'invalid_tool_calls', '[]'::jsonb,
    'additional_kwargs', '{}'::jsonb, 'response_metadata', '{}'::jsonb));

  return jsonb_build_object('enviar', true, 'mensaje_id', v_mensaje);
end;
$$;

drop function if exists public.bot_registrar_seguimiento(bigint, integer);

revoke execute on function public.bot_toca_seguimiento(bigint) from public, anon, authenticated;
revoke execute on function public.bot_leads_para_seguimiento() from public, anon, authenticated;
revoke execute on function public.bot_enviar_seguimiento(bigint, integer, text) from public, anon, authenticated;
grant execute on function public.bot_toca_seguimiento(bigint), public.bot_leads_para_seguimiento(),
  public.bot_enviar_seguimiento(bigint, integer, text) to service_role;
