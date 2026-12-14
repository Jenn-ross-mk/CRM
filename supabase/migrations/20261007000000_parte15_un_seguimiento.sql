-- =============================================================
-- Parte 15 — Un solo seguimiento, a las 2 horas
-- =============================================================
-- Decisión de la usuaria (14/12/2026): para gastar pocas ejecuciones de n8n (una revisión por hora,
-- de 7 a 22 h), el bot manda un solo seguimiento cuando pasan 2 horas sin respuesta del cliente.
-- Se mantiene todo lo demás: solo de 7 a 22 h, nunca pasadas 23 h del último mensaje del cliente,
-- solo si el último mensaje es del bot, y queda en el CRM, el historial y la memoria de la IA.
--
-- Resultado esperado: "Success. No rows returned".

create or replace function public.bot_toca_seguimiento(p_lead_id bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from public.leads l
    where l.id = p_lead_id
      and (now() at time zone 'America/Argentina/Buenos_Aires')::time between time '07:00' and time '22:00'
      and l.modo = 'bot' and l.vendedor_id is null and l.estado = 'en_conversacion'
      and l.seguimiento_n = 0
      and l.ultima_interaccion is not null
      and now() - l.ultima_interaccion >= interval '2 hours'
      and now() - l.ultima_interaccion < interval '23 hours'
      and not exists (select 1 from public.mensajes m where m.lead_id = l.id and m.autor_tipo = 'vendedor')
      and not exists (select 1 from public.lead_etiquetas le join public.etiquetas e on e.id = le.etiqueta_id
                      where le.lead_id = l.id and lower(e.nombre) = 'humano')
      and (select m.direccion from public.mensajes m
           where m.lead_id = l.id order by m.creado_en desc, m.id desc limit 1) = 'saliente'
  )
$$;

create or replace function public.bot_leads_para_seguimiento()
returns table (lead_id bigint, seguimiento integer, canal text, canal_id text, nombre text, es_prueba boolean)
language sql stable security definer set search_path = public as $$
  select l.id, 1, c.canal, c.canal_id, coalesce(nullif(trim(l.nombre_cliente), ''), ''), c.es_prueba
  from public.leads l
  join public.contactos c on c.id = l.contacto_id
  where l.modo = 'bot' and l.seguimiento_n = 0 and l.ultima_interaccion > now() - interval '23 hours'
    and public.bot_toca_seguimiento(l.id)
  order by l.ultima_interaccion
  limit 50
$$;
