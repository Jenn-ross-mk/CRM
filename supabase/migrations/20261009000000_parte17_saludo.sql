-- =============================================================
-- Parte 17 — El saludo lo pone el flujo, no la IA
-- =============================================================
-- La IA a veces se olvidaba del saludo de la primera respuesta. Ahora bot_datos_lead devuelve
-- bot_ya_respondio: false mientras el bot nunca le escribió a ese lead. El nodo "Separar mensajes" de n8n
-- agrega el saludo fijo solo en ese caso, y la IA ya no saluda nunca.
--
-- Resultado esperado: "Success. No rows returned".

create or replace function public.bot_datos_lead(p_lead_id bigint)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'lead_id', l.id, 'contacto_id', c.id, 'canal', c.canal, 'canal_id', c.canal_id, 'es_prueba', c.es_prueba,
    'nombre_perfil', c.nombre_perfil, 'telefono', c.telefono,
    'modo', l.modo, 'estado', l.estado, 'vendedor_id', l.vendedor_id, 'sucursal_id', l.sucursal_id,
    'nombre_cliente', l.nombre_cliente, 'localidad', l.localidad, 'sector', l.sector, 'tipo', l.tipo,
    'clasificacion', l.clasificacion, 'vehiculo_interes', l.vehiculo_interes, 'marca', l.marca,
    'modelo_anio', l.modelo_anio, 'uso', l.uso, 'forma_pago', l.forma_pago,
    'entrega_vehiculo', l.entrega_vehiculo, 'entrega_capital', l.entrega_capital, 'monto_capital', l.monto_capital,
    'urgencia', l.urgencia, 'contexto_conversacion', l.contexto_conversacion,
    'strike_precio', l.strike_precio, 'seguimiento_n', l.seguimiento_n,
    'bot_ya_respondio', exists (select 1 from public.mensajes m where m.lead_id = l.id and m.autor_tipo = 'bot'))
  from public.leads l join public.contactos c on c.id = l.contacto_id
  where l.id = p_lead_id
$$;
