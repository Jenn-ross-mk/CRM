-- =====================================================================
-- Parte 27: quien le escribe al cliente en un chat sin vendedor, se queda con el chat
-- ---------------------------------------------------------------------
-- Antes: si una persona (administrador o supervisor) le escribía desde el CRM a un cliente que atendía el bot,
-- el bot dejaba de responder pero el chat quedaba sin vendedor y en "Hablando con el bot". Cuando el cliente
-- contestaba, no le llegaba a nadie.
-- Ahora: al guardarse el mensaje, si el chat no tiene vendedor, queda asignado a quien escribió (pasa a
-- "Derivado" si estaba con el bot, en cola o para asignación manual). Se registra en las asignaciones y en el
-- historial. No genera notificación: la persona es la que tomó el chat.
-- También se corrigen los chats que ya quedaron así: se asignan a la última persona que le escribió al cliente.
-- =====================================================================

create or replace function public.tomar_chat_al_escribir()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_lead bigint;
begin
  update public.leads
     set vendedor_id = new.autor_usuario_id,
         estado      = case when estado in ('en_conversacion', 'en_cola', 'asignacion_manual') then 'derivado' else estado end,
         derivado_en = case when estado in ('en_conversacion', 'en_cola', 'asignacion_manual') then now() else derivado_en end
   where id = new.lead_id and vendedor_id is null and estado <> 'cerrado'
  returning id into v_lead;

  if v_lead is not null then
    insert into public.asignaciones (lead_id, vendedor_id, motivo, asignado_por)
    values (v_lead, new.autor_usuario_id, 'manual', new.autor_usuario_id);
    insert into public.lead_historial (lead_id, tipo, descripcion, usuario_id)
    select v_lead, 'asignacion', u.nombre || ' tomó el chat al escribirle al cliente', u.id
      from public.usuarios u where u.id = new.autor_usuario_id;
  end if;
  return null;
end;
$$;
revoke execute on function public.tomar_chat_al_escribir() from public, anon, authenticated;

drop trigger if exists trg_tomar_chat_al_escribir on public.mensajes;
create trigger trg_tomar_chat_al_escribir
after insert on public.mensajes
for each row when (new.autor_tipo = 'vendedor' and new.direccion = 'saliente' and new.autor_usuario_id is not null)
execute function public.tomar_chat_al_escribir();

-- Chats que ya quedaron sin vendedor después de que una persona le escribió al cliente.
with ultimos as (
  select distinct on (m.lead_id) m.lead_id, m.autor_usuario_id
    from public.mensajes m
    join public.leads l on l.id = m.lead_id
    join public.usuarios u on u.id = m.autor_usuario_id and u.activo
   where m.autor_tipo = 'vendedor' and m.direccion = 'saliente'
     and l.vendedor_id is null and l.estado <> 'cerrado'
   order by m.lead_id, m.creado_en desc, m.id desc
), tomados as (
  update public.leads l
     set vendedor_id = u.autor_usuario_id,
         estado      = case when l.estado in ('en_conversacion', 'en_cola', 'asignacion_manual') then 'derivado' else l.estado end,
         derivado_en = case when l.estado in ('en_conversacion', 'en_cola', 'asignacion_manual') then now() else l.derivado_en end
    from ultimos u
   where l.id = u.lead_id
  returning l.id, u.autor_usuario_id
), asignados as (
  insert into public.asignaciones (lead_id, vendedor_id, motivo, asignado_por)
  select id, autor_usuario_id, 'manual', autor_usuario_id from tomados
)
insert into public.lead_historial (lead_id, tipo, descripcion, usuario_id)
select t.id, 'asignacion', u.nombre || ' tomó el chat al escribirle al cliente', u.id
  from tomados t join public.usuarios u on u.id = t.autor_usuario_id;
