-- =====================================================================
-- Parte 33: Postventa y Repuestos
-- ---------------------------------------------------------------------
-- Antes: el CRM solo dejaba elegir Convencional, Plan de ahorro o Usados para un usuario o un lead cargado a mano,
-- y cambiaba cualquier otro sector a Convencional. Por eso no había nadie de Postventa ni de Repuestos para
-- recibir los chats que deriva el bot, y algunos chats de esas áreas quedaron con otro sector.
-- Ahora (en el código del CRM): los usuarios y los leads cargados a mano pueden tener Postventa o Repuestos.
-- La base ya aceptaba esos sectores; acá solo se corrigen los chats abiertos que quedaron con otro sector.
--
-- Chats corregidos: los abiertos (no cerrados) cuya última derivación del bot fue por motivo postventa o repuestos
-- y hoy tienen otro sector (o ninguno). Se les pone el sector de esa derivación y queda anotado en su historial.
-- No se cambia a quién están asignados. Los que están en cola los toma la cola (cada 5 minutos) apenas haya
-- alguien de ese sector en Activo u Ocupado en la sucursal.
-- =====================================================================

with ultima as (
  select distinct on (h.lead_id)
         h.lead_id, substring(h.descripcion from 'motivo: ([a-z_]+)\)') as motivo
    from public.lead_historial h
   where h.tipo = 'derivacion' and h.descripcion like 'El bot derivó (motivo: %'
   order by h.lead_id, h.creado_en desc, h.id desc
),
corregir as (
  select l.id, l.sector as antes, u.motivo as ahora
    from public.leads l
    join ultima u on u.lead_id = l.id
   where u.motivo in ('postventa', 'repuestos')
     and l.estado <> 'cerrado'
     and l.sector is distinct from u.motivo
),
cambio as (
  update public.leads l set sector = c.ahora
    from corregir c
   where l.id = c.id
  returning l.id, c.antes, c.ahora
)
insert into public.lead_historial (lead_id, tipo, descripcion)
select id, 'sistema',
       'Sector corregido de ' || coalesce(antes, 'sin sector') || ' a ' || ahora || ' (el bot lo había derivado a ' || ahora || ')'
  from cambio;
