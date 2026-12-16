-- Prueba de la Parte 18 (bot_marcar_envio)
do $$
declare
  v_lead bigint;
  v_m1 bigint; v_m2 bigint; v_m3 bigint;
  r boolean;
  v_estado text; v_wamid text;
begin
  v_lead := (public.bot_registrar_entrante('whatsapp', 'p18', 'Prueba', '+5492800000000', 'texto', 'hola', null, 'wamid.in.p18', false)->>'lead_id')::bigint;
  v_m1 := public.bot_registrar_saliente(v_lead, 'texto', 'respuesta 1', null, null, 'pendiente');
  v_m2 := public.bot_registrar_saliente(v_lead, 'texto', 'respuesta 2', null, null, 'pendiente');
  v_m3 := public.bot_registrar_saliente(v_lead, 'texto', 'respuesta chat', null, null, 'enviado');

  r := public.bot_marcar_envio(v_m1, 'enviado', 'wamid.out.1');
  select estado_envio, canal_mensaje_id into v_estado, v_wamid from public.mensajes where id = v_m1;
  if r and v_estado = 'enviado' and v_wamid = 'wamid.out.1' then raise notice 'OK 1 enviado con ID de Meta'; else raise notice 'FALLA 1 % % %', r, v_estado, v_wamid; end if;

  r := public.bot_marcar_envio(v_m2, 'fallido', '');
  select estado_envio, canal_mensaje_id into v_estado, v_wamid from public.mensajes where id = v_m2;
  if r and v_estado = 'fallido' and v_wamid is null then raise notice 'OK 2 fallido sin ID'; else raise notice 'FALLA 2 % % %', r, v_estado, v_wamid; end if;

  r := public.bot_marcar_envio(v_m1, 'fallido', null);
  select estado_envio into v_estado from public.mensajes where id = v_m1;
  if not r and v_estado = 'enviado' then raise notice 'OK 3 no pisa un mensaje ya marcado'; else raise notice 'FALLA 3 % %', r, v_estado; end if;

  r := public.bot_marcar_envio(v_m3, 'fallido', null);
  if not r then raise notice 'OK 4 no toca mensajes que no estaban pendientes'; else raise notice 'FALLA 4'; end if;

  begin
    perform public.bot_marcar_envio(v_m2, 'leido', null);
    raise notice 'FALLA 5 aceptó un estado inválido';
  exception when others then raise notice 'OK 5 rechaza estados inválidos';
  end;

  r := public.bot_marcar_envio((select id from public.mensajes where canal_mensaje_id = 'wamid.in.p18'), 'enviado', 'x');
  if not r then raise notice 'OK 6 no toca mensajes entrantes'; else raise notice 'FALLA 6'; end if;

  delete from public.leads where id = v_lead;
  delete from public.contactos where canal_id = 'p18';
end $$;
