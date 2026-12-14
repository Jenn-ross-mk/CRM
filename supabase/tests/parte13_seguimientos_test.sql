-- Pruebas de la Parte 13 (seguimientos). Corren dentro de una transacción y al final se deshace todo.
-- Dependen de que la hora de Argentina esté entre 7 y 22; fuera de esa franja se saltean.
begin;
create function pg_temp.ok(cond boolean, msg text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALLA: %', msg; end if; raise notice 'OK  %', msg; end $$;

-- Crea un lead que escribió hace "hace" y al que el bot le contestó enseguida.
create function pg_temp.lead(id_canal text, hace interval) returns bigint language plpgsql as $$
declare l bigint;
begin
  l := (bot_registrar_entrante('whatsapp', id_canal, 'Cliente', null, 'texto', 'Hola', null, 'p13.' || id_canal, true)->>'lead_id')::bigint;
  perform bot_registrar_saliente(l, 'texto', '¿Qué vehículo buscás?', null, null);
  update mensajes set creado_en = now() - hace + case when direccion = 'saliente' then interval '1 minute' else interval '0' end where lead_id = l;
  update leads set ultima_interaccion = now() - hace where id = l;
  return l;
end $$;

-- Simula que pasa el tiempo: corre hacia atrás todos los mensajes del lead y su última interacción.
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

  -- Caso normal.
  l := pg_temp.lead('p13-normal', interval '20 minutes');
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'a los 20 min todavía no hay seguimiento');
  perform pg_temp.pasar(l, interval '11 minutes');
  perform pg_temp.ok((select seguimiento from bot_leads_para_seguimiento() where lead_id = l) = 1, 'a los 30 min: seguimiento 1');
  perform pg_temp.ok((select nombre from bot_leads_para_seguimiento() where lead_id = l) = '', 'sin nombre dado en la charla, el nombre va vacío (no el del perfil)');
  update leads set nombre_cliente = 'Carla' where id = l;
  perform pg_temp.ok((select nombre from bot_leads_para_seguimiento() where lead_id = l) = 'Carla', 'con nombre dado en la charla, va ese nombre');

  r := bot_enviar_seguimiento(l, 1, '¿Pudiste pensar qué vehículo te interesa?');
  perform pg_temp.ok((r->>'enviar')::boolean, 'enviar el seguimiento 1 devuelve enviar = true');
  perform pg_temp.ok((select contenido from mensajes where id = (r->>'mensaje_id')::bigint) = '¿Pudiste pensar qué vehículo te interesa?', 'queda en los mensajes del CRM');
  perform pg_temp.ok((select seguimiento_n from leads where id = l) = 1, 'el lead queda con seguimiento 1');
  perform pg_temp.ok(exists (select 1 from lead_historial where lead_id = l and tipo = 'seguimiento'), 'queda en el historial');
  perform pg_temp.ok((select message->>'type' = 'ai' and message->>'content' = '¿Pudiste pensar qué vehículo te interesa?'
                      from n8n_chat_histories where session_id = 'whatsapp:p13-normal' order by id desc limit 1), 'queda en la memoria de la IA');

  r := bot_enviar_seguimiento(l, 1, 'repetido');
  perform pg_temp.ok(not (r->>'enviar')::boolean, 'el mismo seguimiento no se manda dos veces');
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'después del 1, espera');

  perform pg_temp.pasar(l, interval '91 minutes');
  perform pg_temp.ok((select seguimiento from bot_leads_para_seguimiento() where lead_id = l) = 2, 'a las 2 horas: seguimiento 2');
  r := bot_enviar_seguimiento(l, 2, 'Cualquier cosa, acá estoy.');
  perform pg_temp.ok((r->>'enviar')::boolean, 'enviar el seguimiento 2');
  perform pg_temp.pasar(l, interval '8 hours');
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'no hay tercer seguimiento');

  -- Cliente que escribió de noche: a la mañana sale solo el 1, y el 2 espera 90 min desde el 1.
  l := pg_temp.lead('p13-noche', interval '9 hours');
  perform pg_temp.ok((select seguimiento from bot_leads_para_seguimiento() where lead_id = l) = 1, 'a la mañana: seguimiento 1');
  perform bot_enviar_seguimiento(l, 1, 'Buen día, ¿seguís interesado?');
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'el 2 no sale pegado al 1');
  perform pg_temp.ok(not (bot_enviar_seguimiento(l, 2, 'pegado')->>'enviar')::boolean, 'ni aunque se intente mandar');
  perform pg_temp.pasar(l, interval '91 minutes');
  perform pg_temp.ok((select seguimiento from bot_leads_para_seguimiento() where lead_id = l) = 2, 'el 2 sale 90 min después del 1');

  -- Más de 23 horas desde el último mensaje del cliente: Meta no deja mandar texto.
  l := pg_temp.lead('p13-viejo', interval '23 hours 5 minutes');
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'pasadas 23 horas no hay seguimiento');
  perform pg_temp.ok(not (bot_enviar_seguimiento(l, 1, 'x')->>'enviar')::boolean, 'ni aunque se intente mandar');

  -- El último mensaje es del cliente.
  l := pg_temp.lead('p13-cliente', interval '40 minutes');
  perform bot_registrar_entrante('whatsapp', 'p13-cliente', 'Cliente', null, 'texto', 'Sigo acá', null, 'p13.cliente.2', true);
  update mensajes set creado_en = now() - interval '38 minutes' where lead_id = l and canal_mensaje_id = 'p13.cliente.2';
  update leads set ultima_interaccion = now() - interval '38 minutes' where id = l;
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'si el último mensaje es del cliente, no hay seguimiento');

  -- Número de seguimiento equivocado o texto vacío.
  l := pg_temp.lead('p13-otros', interval '40 minutes');
  perform pg_temp.ok(not (bot_enviar_seguimiento(l, 2, 'x')->>'enviar')::boolean, 'no se puede saltar al seguimiento 2');
  perform pg_temp.ok(not (bot_enviar_seguimiento(l, 1, '  ')->>'enviar')::boolean, 'no se manda un texto vacío');
  perform pg_temp.ok((select seguimiento_n from leads where id = l) = 0, 'y no cuenta como enviado');

  -- Con etiqueta "humano" no hay seguimiento.
  insert into lead_etiquetas (lead_id, etiqueta_id) select l, id from etiquetas where lower(nombre) = 'humano';
  perform pg_temp.ok(not exists (select 1 from bot_leads_para_seguimiento() where lead_id = l), 'con etiqueta humano no hay seguimiento');
end $$;

-- n8n no puede llamar a la función vieja.
select pg_temp.ok(not exists (select 1 from pg_proc where proname = 'bot_registrar_seguimiento'), 'bot_registrar_seguimiento ya no existe');

rollback;
