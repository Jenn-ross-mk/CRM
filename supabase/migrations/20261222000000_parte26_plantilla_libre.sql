-- =====================================================================
-- Parte 26: plantilla "Mensaje libre" (mensaje_libre_akar)
-- ---------------------------------------------------------------------
-- WhatsApp, pasadas 24 horas del último mensaje del cliente, solo deja escribirle con una plantilla aprobada
-- en Meta. Además de la de seguimiento (seguimiento_akar, sin variables) se agrega una con dos variables:
--
--   Hola {{1}}, ¿cómo estás?
--
--   {{2}}
--
--   Cualquier duda, escribime por acá y lo vemos.
--
-- {{1}} es el nombre del cliente y {{2}} el mensaje que escribe el vendedor.
--
-- 1. mensajes guarda qué plantilla de Meta es (plantilla) y sus variables (plantilla_variables).
--    Sin plantilla, un mensaje de tipo 'plantilla' es el de seguimiento (como hasta ahora).
-- 2. La base arma el texto del mensaje a partir de las variables: lo que se ve en el chat es siempre
--    exactamente lo que le llega al cliente. También controla las reglas de WhatsApp para las variables.
-- 3. crm_tomar_envios le pasa a n8n la plantilla y sus variables.
-- =====================================================================

-- ---------- 1. Columnas ----------
alter table public.mensajes add column if not exists plantilla text;
alter table public.mensajes add column if not exists plantilla_variables text[];

alter table public.mensajes drop constraint if exists mensajes_plantilla_check;
alter table public.mensajes add constraint mensajes_plantilla_check check (
  (plantilla is null and plantilla_variables is null)
  or (tipo = 'plantilla' and plantilla = 'mensaje_libre_akar')
);

-- ---------- 2. Texto armado por la base ----------
-- WhatsApp no acepta en una variable saltos de línea, tabulaciones ni más de 4 espacios seguidos: se reemplazan
-- por un espacio (el CRM ya lo hace antes de guardar; esto lo asegura). Las variables no pueden quedar vacías.
create or replace function public.armar_plantilla_libre()
returns trigger language plpgsql set search_path = public as $$
declare
  v_nombre text;
  v_mensaje text;
begin
  if new.plantilla is distinct from 'mensaje_libre_akar' then
    return new;
  end if;
  if coalesce(array_length(new.plantilla_variables, 1), 0) <> 2 then
    raise exception 'La plantilla "Mensaje libre" lleva el nombre del cliente y el mensaje.';
  end if;
  v_nombre  := btrim(regexp_replace(new.plantilla_variables[1], '\s+', ' ', 'g'));
  v_mensaje := btrim(regexp_replace(new.plantilla_variables[2], '\s+', ' ', 'g'));
  if v_nombre = '' or v_mensaje = '' then
    raise exception 'Completá el nombre del cliente y el mensaje.';
  end if;
  if char_length(v_nombre) > 60 then
    raise exception 'El nombre del cliente puede tener hasta 60 letras.';
  end if;
  if char_length(v_mensaje) > 800 then
    raise exception 'El mensaje puede tener hasta 800 letras.';
  end if;
  new.plantilla_variables := array[v_nombre, v_mensaje];
  new.contenido := 'Hola ' || v_nombre || ', ¿cómo estás?' || E'\n\n' || v_mensaje || E'\n\n'
                   || 'Cualquier duda, escribime por acá y lo vemos.';
  return new;
end;
$$;

drop trigger if exists trg_mensajes_plantilla_libre on public.mensajes;
create trigger trg_mensajes_plantilla_libre before insert or update of plantilla, plantilla_variables on public.mensajes
  for each row execute function public.armar_plantilla_libre();

-- ---------- 3. Envío: n8n recibe la plantilla y sus variables ----------
-- Igual que en la Parte 25, con dos columnas más (por eso se borra y se vuelve a crear).
drop function if exists public.crm_tomar_envios(bigint);
create function public.crm_tomar_envios(p_mensaje_id bigint default null)
returns table (mensaje_id bigint, tipo text, contenido text, media_url text, para text, plantilla text, plantilla_variables text[])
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
    returning m.id, m.tipo, m.contenido, m.media_url, d.para, m.plantilla, m.plantilla_variables
  )
  select k.id, k.tipo, k.contenido, k.media_url, k.para, k.plantilla, k.plantilla_variables
    from marcados k
   where k.para is not null
   order by k.id;
end;
$$;
revoke execute on function public.crm_tomar_envios(bigint) from public, anon, authenticated;
grant execute on function public.crm_tomar_envios(bigint) to service_role;
