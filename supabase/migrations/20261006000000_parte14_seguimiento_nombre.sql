-- =============================================================
-- Parte 14 — Seguimientos: solo el nombre que dio el cliente
-- =============================================================
-- Qué corrige:
--   bot_leads_para_seguimiento devolvía el nombre del perfil de WhatsApp/Instagram cuando el cliente no había
--   dado su nombre. Muchos perfiles no tienen un nombre ("amo a mis hijos", un negocio, emojis), y el seguimiento
--   saldría con ese texto. Ahora devuelve solo el nombre que el cliente dio en la charla; si no lo dio, vacío,
--   y el seguimiento sale sin nombre.
--
-- Resultado esperado: "Success. No rows returned".

create or replace function public.bot_leads_para_seguimiento()
returns table (lead_id bigint, seguimiento integer, canal text, canal_id text, nombre text, es_prueba boolean)
language sql stable security definer set search_path = public as $$
  select l.id, l.seguimiento_n + 1, c.canal, c.canal_id, coalesce(nullif(trim(l.nombre_cliente), ''), ''), c.es_prueba
  from public.leads l
  join public.contactos c on c.id = l.contacto_id
  where l.modo = 'bot' and l.seguimiento_n < 2 and l.ultima_interaccion > now() - interval '23 hours'
    and public.bot_toca_seguimiento(l.id)
  order by l.ultima_interaccion
  limit 50
$$;
