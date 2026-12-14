-- Pruebas de los seguimientos (Partes 13, 14 y 15: un solo seguimiento a las 2 horas).
-- Corren dentro de una transacción y al final se deshace todo.
-- Dependen de que la hora de Argentina esté entre 7 y 22; fuera de esa franja se saltean.
begin;
create function pg_temp.ok(cond boolean, msg text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALLA: %', msg; end if; raise notice 'OK  %', msg; end $$;

-- Crea un lead que escribió hace "hace" y al que el bot le contestó un minuto después.
create function pg_temp.lead(id_canal text, hace interval) returns bigint language plpgsql as $$
declare l bigint;
begin
  l := (bot_registrar_entrante('whatsapp', id_canal, 'amo a mis hijos', null, 'texto', 'Hola', null, 'p15.' || id_canal, true)->>'lead_id')::bigint;
  perform bot_registrar_saliente(l, 'texto', '¿Qué vehículo buscás?', null, null);
  update mensajes set creado_en = now() - hace + case when direccion = 'saliente' then interval '1 minute' else interval '0' end where lead_id = l;
  update leads set ultima_interaccion = now() - hace where id = l;
  return l;
end $$;

-- Simula que pasa el tiempo.
create function pg_temp.pasar(l bigint, tiempo interval) returns void language sql as $$
  update mensajes set creado_en = creado_en - tiempo where lead_id = l;
  update leads set ultima_interaccion = ultima_interaccion - tiempo where id = l;
$$;

do $$
declare l bigint; r jsonb;
begin
  if (now() at time zone 'America/Argentina/Buenos_Aires')::time not between time '07:00' and time '22:00' then
    raise notice 'SALTEADO  seguimientos (fuera de la franja 7-22)'; return;
  end if;

  l := pg_temp.lead('p15-normal', interval '40 minutes');
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'a los 40 min no hay seguimiento');
  perform pg_temp.pasar(l, interval '1 hour 15 minutes');
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'a 1 h 55 min todavía no');
  perform pg_temp.pasar(l, interval '6 minutes');
  perform pg_temp.ok((select seguimiento from bot_leads_para_seguimiento() where lead_id = l) = 1, 'a las 2 horas: seguimiento');
  perform pg_temp.ok((select nombre from bot_leads_para_seguimiento() where lead_id = l) = '', 'sin nombre dado en la charla va vacío (no el del perfil)');
  update leads set nombre_cliente = 'Carla' where id = l;
  perform pg_temp.ok((select nombre from bot_leads_para_seguimiento() where lead_id = l) = 'Carla', 'con nombre dado en la charla va ese nombre');

  r := bot_enviar_seguimiento(l, 1, 'Carla, quedo a tu disposición por si querés avanzar.');
  perform pg_temp.ok((r->>'enviar')::boolean, 'enviar devuelve enviar = true');
  perform pg_temp.ok((select contenido from mensajes where id = (r->>'mensaje_id')::bigint) = 'Carla, quedo a tu disposición por si querés avanzar.', 'queda en los mensajes del CRM');
  perform pg_temp.ok((select seguimiento_n from leads where id = l) = 1, 'el lead queda con el seguimiento hecho');
  perform pg_temp.ok(exists (select 1 from lead_historial where lead_id = l and tipo = 'seguimiento'), 'queda en el historial');
  perform pg_temp.ok((select message->>'type' = 'ai' and message->>'content' = 'Carla, quedo a tu disposición por si querés avanzar.'
                      and message->'tool_calls' = '[]'::jsonb
                      from n8n_chat_histories where session_id = 'whatsapp:p15-normal' order by id desc limit 1), 'queda en la memoria de la IA');
  perform pg_temp.ok(not (bot_enviar_seguimiento(l, 1, 'repetido')->>'enviar')::boolean, 'no se manda dos veces');
  perform pg_temp.pasar(l, interval '5 hours');
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'no hay segundo seguimiento');

  l := pg_temp.lead('p15-viejo', interval '23 hours 5 minutes');
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'pasadas 23 horas no hay seguimiento (regla de Meta)');
  perform pg_temp.ok(not (bot_enviar_seguimiento(l, 1, 'x')->>'enviar')::boolean, 'ni aunque se intente mandar');

  l := pg_temp.lead('p15-cliente', interval '3 hours');
  perform bot_registrar_entrante('whatsapp', 'p15-cliente', 'Cliente', null, 'texto', 'Sigo acá', null, 'p15.cliente.2', true);
  update mensajes set creado_en = now() - interval '2 hours 30 minutes' where lead_id = l and canal_mensaje_id = 'p15.cliente.2';
  update leads set ultima_interaccion = now() - interval '2 hours 30 minutes' where id = l;
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'si el último mensaje es del cliente, no hay seguimiento');

  l := pg_temp.lead('p15-otros', interval '3 hours');
  perform pg_temp.ok(not (bot_enviar_seguimiento(l, 2, 'x')->>'enviar')::boolean, 'no existe un seguimiento 2');
  perform pg_temp.ok(not (bot_enviar_seguimiento(l, 1, '  ')->>'enviar')::boolean, 'no se manda un texto vacío');
  perform pg_temp.ok((select seguimiento_n from leads where id = l) = 0, 'y no cuenta como enviado');
  insert into lead_etiquetas (lead_id, etiqueta_id) select l, id from etiquetas where lower(nombre) = 'humano';
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'con etiqueta humano no hay seguimiento');
end $$;

select pg_temp.ok(not exists (select 1 from pg_proc where proname = 'bot_registrar_seguimiento'), 'bot_registrar_seguimiento ya no existe');

rollback;
