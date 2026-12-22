-- =====================================================================
-- Parte 29: horario por sector, nuevo reparto y reasignación automática de chats desatendidos
-- ---------------------------------------------------------------------
-- 1. Horario de atención de cada sector en cada sucursal (tabla horarios_sector). Se carga con el horario que
--    informa el bot (Baserow, info_general HORARIOS); Convencional y Plan de ahorro: L a V 9 a 19, S 9 a 13.
--    Si un horario cambia, hay que cambiarlo acá y en Baserow.
-- 2. Reparto (elegir_vendedor): vendedores de la sucursal y el sector del chat, nunca los "Desconectado".
--    Orden: "Activo" en su horario; si no hay, "Activo" fuera de su horario; si no hay, "Ocupado" en su horario.
--    Dentro de cada grupo, el que menos chats recibió hoy (si empatan, el que hace más que no recibe).
--    asignar_vendedor (bot y cola) y bot_elegir_vendedor (modo prueba del bot) usan este mismo reparto.
-- 3. Chats desatendidos (vigilar_desatendidos, cada 5 minutos). Solo para asignaciones del sistema (bot, cola
--    o esta misma reasignación), no para las que hizo una persona. Se cuentan solo los minutos dentro del
--    horario del sector en la sucursal del chat, desde la asignación hasta que el vendedor le escribe al cliente.
--      · 10 minutos: alerta al vendedor ("si no le escribís en 5 minutos, se le pasa a otro vendedor").
--      · 15 minutos (y con la alerta ya enviada): pasa al siguiente vendedor que todavía no tuvo ese chat;
--        aviso a los supervisores de la sucursal (si no hay, a los administradores).
--      · Si ya lo tuvieron todos: queda con el último y se avisa a los supervisores para asignarlo a mano.
--    Reemplaza la alerta anterior de 30 minutos a supervisores (alertar_leads_no_atendidos).
-- =====================================================================

-- ---------------------------------------------------------------
-- 1. Horario por sector y sucursal
-- ---------------------------------------------------------------
create table if not exists public.horarios_sector (
  id          bigint generated always as identity primary key,
  sucursal_id bigint not null references public.sucursales(id) on delete cascade,
  sector      text not null check (sector in ('convencional','plan_ahorro','usados','postventa','repuestos')),
  dia         smallint not null check (dia between 1 and 7),   -- 1 = lunes … 7 = domingo
  desde       time not null,
  hasta       time not null,
  check (hasta > desde)
);
create index if not exists horarios_sector_idx on public.horarios_sector (sucursal_id, sector, dia);

alter table public.horarios_sector enable row level security;
revoke all on public.horarios_sector from anon, authenticated;
grant select on public.horarios_sector to authenticated;
drop policy if exists horarios_sector_lectura on public.horarios_sector;
create policy horarios_sector_lectura on public.horarios_sector for select to authenticated using (true);

-- Carga inicial (solo si la tabla está vacía, para poder volver a ejecutar esta parte sin pisar cambios).
do $$
begin
  if exists (select 1 from public.horarios_sector) then return; end if;
  insert into public.horarios_sector (sucursal_id, sector, dia, desde, hasta)
  select s.id, v.sector, d.dia, v.desde::time, v.hasta::time
  from (values
    -- sucursal, sector, días (1-5 = L a V, 6 = sábado), desde, hasta
    ('comodoro','convencional','1-5','09:00','19:00'), ('comodoro','convencional','6','09:00','13:00'),
    ('comodoro','plan_ahorro', '1-5','09:00','19:00'), ('comodoro','plan_ahorro', '6','09:00','13:00'),
    ('comodoro','usados',      '1-5','10:00','18:00'), ('comodoro','usados',      '6','09:00','13:00'),
    ('comodoro','repuestos',   '1-5','08:30','18:00'), ('comodoro','repuestos',   '6','09:00','13:00'),
    ('comodoro','postventa',   '1-5','08:30','17:30'),

    ('trelew','convencional','1-5','09:00','19:00'), ('trelew','convencional','6','09:00','13:00'),
    ('trelew','plan_ahorro', '1-5','09:00','19:00'), ('trelew','plan_ahorro', '6','09:00','13:00'),
    ('trelew','usados',      '1-5','08:00','19:00'), ('trelew','usados',      '6','09:00','13:00'),
    ('trelew','repuestos',   '1-5','08:00','16:00'), ('trelew','repuestos',   '6','08:00','13:00'),
    ('trelew','postventa',   '1-5','08:00','16:00'), ('trelew','postventa',   '6','08:00','13:00'),

    ('madryn','convencional','1-5','09:00','19:00'), ('madryn','convencional','6','09:00','13:00'),
    ('madryn','plan_ahorro', '1-5','09:00','19:00'), ('madryn','plan_ahorro', '6','09:00','13:00'),
    ('madryn','usados',      '1-5','08:00','19:00'), ('madryn','usados',      '6','09:00','13:00'),
    ('madryn','repuestos',   '1-5','08:00','16:00'), ('madryn','repuestos',   '6','09:00','13:00'),
    ('madryn','postventa',   '1-5','08:00','16:00'), ('madryn','postventa',   '6','09:00','13:00'),

    ('esquel','convencional','1-5','09:00','19:00'), ('esquel','convencional','6','09:00','13:00'),
    ('esquel','plan_ahorro', '1-5','09:00','19:00'), ('esquel','plan_ahorro', '6','09:00','13:00'),
    ('esquel','usados',      '1-5','08:30','12:30'), ('esquel','usados',      '1-5','15:00','19:00'), ('esquel','usados',   '6','09:00','13:00'),
    ('esquel','repuestos',   '1-5','08:30','12:30'), ('esquel','repuestos',   '1-5','15:00','19:00'), ('esquel','repuestos','6','09:00','13:00'),
    ('esquel','postventa',   '1-5','08:30','12:30'), ('esquel','postventa',   '1-5','15:00','19:00'), ('esquel','postventa','6','09:00','13:00')
  ) as v(clave, sector, dias, desde, hasta)
  join public.sucursales s on lower(s.nombre) like '%' || v.clave || '%'
  cross join lateral (select g::smallint as dia from generate_series(
      split_part(v.dias, '-', 1)::int, coalesce(nullif(split_part(v.dias, '-', 2), ''), v.dias)::int) g) d;
end $$;

-- Minutos dentro del horario del sector entre dos momentos. Si ese sector de esa sucursal no tiene horario
-- cargado, cuentan todos los minutos.
create or replace function public.minutos_habiles(p_sucursal bigint, p_sector text, p_desde timestamptz, p_hasta timestamptz)
returns numeric language sql stable security definer set search_path = public as $$
  with r as (select p_desde at time zone 'America/Argentina/Buenos_Aires' as d,
                    p_hasta at time zone 'America/Argentina/Buenos_Aires' as h)
  select case
    when p_hasta <= p_desde then 0
    when not exists (select 1 from public.horarios_sector where sucursal_id = p_sucursal and sector = p_sector)
      then extract(epoch from (p_hasta - p_desde)) / 60
    else coalesce((
      select sum(extract(epoch from (least(f.dia + hs.hasta, r.h) - greatest(f.dia + hs.desde, r.d)))) / 60
      from r
      cross join lateral generate_series(r.d::date, r.h::date, interval '1 day') as f0(t)
      cross join lateral (select f0.t::date as dia) f
      join public.horarios_sector hs on hs.sucursal_id = p_sucursal and hs.sector = p_sector
                                    and hs.dia = extract(isodow from f.dia)
      where least(f.dia + hs.hasta, r.h) > greatest(f.dia + hs.desde, r.d)), 0)
  end
$$;
revoke execute on function public.minutos_habiles(bigint, text, timestamptz, timestamptz) from public, anon, authenticated;

-- ---------------------------------------------------------------
-- 2. Reparto
-- ---------------------------------------------------------------
create or replace function public.elegir_vendedor(p_sucursal bigint, p_sector text, p_excluir bigint[] default '{}')
returns bigint language sql stable security definer set search_path = public as $$
  with ahora as (select now() at time zone 'America/Argentina/Buenos_Aires' as t),
  candidatos as (
    select u.id, u.estado,
           exists (select 1 from public.horarios_vendedor h, ahora
                   where h.usuario_id = u.id and h.fecha = ahora.t::date
                     and ahora.t::time >= h.hora_desde and ahora.t::time < h.hora_hasta) as en_horario
    from public.usuarios u
    where u.rol = 'vendedor' and u.activo and u.estado in ('activo', 'ocupado')
      and u.sucursal_id = p_sucursal and u.sector = p_sector
      and not (u.id = any (coalesce(p_excluir, '{}')))
  )
  select c.id
  from candidatos c, ahora
  where c.estado = 'activo' or c.en_horario
  order by
    case when c.estado = 'activo' and c.en_horario then 0 when c.estado = 'activo' then 1 else 2 end,
    (select count(*) from public.asignaciones a
      where a.vendedor_id = c.id
        and (a.asignado_en at time zone 'America/Argentina/Buenos_Aires')::date = ahora.t::date) asc,
    (select max(a.asignado_en) from public.asignaciones a where a.vendedor_id = c.id) asc nulls first,
    c.id asc
  limit 1
$$;
revoke execute on function public.elegir_vendedor(bigint, text, bigint[]) from public, anon, authenticated;

create or replace function public.asignar_vendedor(p_lead_id bigint) returns bigint
language plpgsql as $$
declare
  v_sucursal  bigint;
  v_sector    text;
  v_vendedor  bigint;
begin
  select sucursal_id, sector into v_sucursal, v_sector from leads where id = p_lead_id;
  if not found then raise exception 'No existe el lead %', p_lead_id; end if;
  if v_sucursal is null or v_sector is null then
    raise exception 'El lead % no tiene sucursal o sector cargado', p_lead_id;
  end if;

  perform pg_advisory_xact_lock(hashtext(v_sucursal::text || '-' || v_sector));

  v_vendedor := public.elegir_vendedor(v_sucursal, v_sector);

  if v_vendedor is null then
    update leads set estado = 'en_cola' where id = p_lead_id and estado is distinct from 'en_cola';
    return null;
  end if;

  update leads set vendedor_id = v_vendedor, estado = 'derivado', derivado_en = now() where id = p_lead_id;
  insert into asignaciones (lead_id, vendedor_id, motivo, asignado_por) values (p_lead_id, v_vendedor, 'automatica', null);
  insert into lead_historial (lead_id, tipo, descripcion)
  select p_lead_id, 'asignacion', 'Asignado automáticamente a ' || nombre from usuarios where id = v_vendedor;
  return v_vendedor;
end;
$$;
revoke execute on function public.asignar_vendedor(bigint) from public, anon, authenticated;

create or replace function public.bot_elegir_vendedor(p_sucursal bigint, p_sector text)
returns bigint language sql stable security definer set search_path = public as $$
  select public.elegir_vendedor(p_sucursal, p_sector)
$$;
revoke execute on function public.bot_elegir_vendedor(bigint, text) from public, anon, authenticated;

-- ---------------------------------------------------------------
-- 3. Chats desatendidos
-- ---------------------------------------------------------------
alter table public.notificaciones drop constraint if exists notificaciones_tipo_check;
alter table public.notificaciones add constraint notificaciones_tipo_check
  check (tipo in ('lead_asignado', 'lead_no_atendido', 'cliente_escribio',
                  'lead_por_reasignar', 'lead_reasignado', 'lead_sin_vendedor'));

-- Para no repetir avisos: cuándo se avisó al vendedor y cuándo se avisó que no quedaba nadie a quien pasarlo.
alter table public.asignaciones add column if not exists aviso_desatendido_en timestamptz;
alter table public.asignaciones add column if not exists sin_reemplazo_en timestamptz;

-- Supervisores de la sucursal; si no tiene, los administradores.
create or replace function public.responsables_sucursal(p_sucursal bigint)
returns setof bigint language sql stable security definer set search_path = public as $$
  with sup as (
    select u.id from public.usuarios u
    where u.activo and u.rol = 'supervisor'
      and (u.sucursal_id = p_sucursal
           or exists (select 1 from public.supervisor_sucursales s where s.usuario_id = u.id and s.sucursal_id = p_sucursal)))
  select id from sup
  union
  select u.id from public.usuarios u where u.activo and u.rol = 'admin' and not exists (select 1 from sup)
$$;
revoke execute on function public.responsables_sucursal(bigint) from public, anon, authenticated;

create or replace function public.vigilar_desatendidos()
returns integer language plpgsql security definer set search_path = public as $$
declare
  r        record;
  v_min    numeric;
  v_nuevo  bigint;
  v_lead   record;
  v_viejo  text;
  v_nom    text;
  v_cli    text;
  v_cant   integer := 0;
begin
  for r in
    select l.id as lead_id, l.sucursal_id, l.sector, a.id as asig_id, a.vendedor_id, a.asignado_en,
           a.aviso_desatendido_en, a.sin_reemplazo_en
    from public.leads l
    cross join lateral (select * from public.asignaciones a where a.lead_id = l.id
                        order by a.asignado_en desc, a.id desc limit 1) a
    where l.estado = 'derivado' and l.vendedor_id = a.vendedor_id
      and a.asignado_por is null
      and a.asignado_en > now() - interval '3 days'
      and a.sin_reemplazo_en is null
      and l.sucursal_id is not null and l.sector is not null
      and not exists (select 1 from public.mensajes m
                      where m.lead_id = l.id and m.autor_tipo = 'vendedor' and m.creado_en >= a.asignado_en)
    order by a.asignado_en
  loop
    v_min := public.minutos_habiles(r.sucursal_id, r.sector, r.asignado_en, now());
    if v_min < 10 then continue; end if;

    perform pg_advisory_xact_lock(hashtext(r.sucursal_id::text || '-' || r.sector));
    -- Volver a mirar con el chat bloqueado: el vendedor pudo escribir o alguien pudo reasignarlo recién.
    select * into v_lead from public.leads where id = r.lead_id for update;
    if v_lead.estado <> 'derivado' or v_lead.vendedor_id is distinct from r.vendedor_id
       or exists (select 1 from public.asignaciones a where a.lead_id = r.lead_id and a.id > r.asig_id)
       or exists (select 1 from public.mensajes m where m.lead_id = r.lead_id and m.autor_tipo = 'vendedor'
                  and m.creado_en >= r.asignado_en) then
      continue;
    end if;

    v_cli := public.nombre_lead(r.lead_id);
    select nombre into v_viejo from public.usuarios where id = r.vendedor_id;

    -- Primero siempre la alerta al vendedor; la reasignación recién en una revisión posterior.
    if r.aviso_desatendido_en is null then
      insert into public.notificaciones (usuario_id, lead_id, tipo, mensaje)
      values (r.vendedor_id, r.lead_id, 'lead_por_reasignar',
              v_cli || ': si no le escribís en 5 minutos, se le pasa a otro vendedor.');
      update public.asignaciones set aviso_desatendido_en = now() where id = r.asig_id;
      v_cant := v_cant + 1;
      continue;
    end if;
    if v_min < 15 then continue; end if;

    v_nuevo := public.elegir_vendedor(r.sucursal_id, r.sector,
                 array(select distinct a.vendedor_id from public.asignaciones a where a.lead_id = r.lead_id));

    if v_nuevo is null then
      update public.asignaciones set sin_reemplazo_en = now() where id = r.asig_id;
      insert into public.notificaciones (usuario_id, lead_id, tipo, mensaje)
      select x, r.lead_id, 'lead_sin_vendedor',
             v_cli || ': ' || v_viejo || ' no le escribió en 15 minutos y no queda otro vendedor disponible. Asignalo a mano.'
      from public.responsables_sucursal(r.sucursal_id) x;
      insert into public.lead_historial (lead_id, tipo, descripcion)
      values (r.lead_id, 'sistema', v_viejo || ' no le escribió en 15 minutos y no quedó otro vendedor disponible. Se avisó al supervisor.');
    else
      select nombre into v_nom from public.usuarios where id = v_nuevo;
      update public.leads set vendedor_id = v_nuevo where id = r.lead_id;
      insert into public.asignaciones (lead_id, vendedor_id, motivo, asignado_por)
      values (r.lead_id, v_nuevo, 'reasignacion', null);
      insert into public.lead_historial (lead_id, tipo, descripcion)
      values (r.lead_id, 'asignacion',
              'Reasignado automáticamente a ' || v_nom || ': ' || v_viejo || ' no le escribió en 15 minutos');
      insert into public.notificaciones (usuario_id, lead_id, tipo, mensaje)
      select x, r.lead_id, 'lead_reasignado',
             v_cli || ': pasó de ' || v_viejo || ' a ' || v_nom || ' porque no le escribió en 15 minutos.'
      from public.responsables_sucursal(r.sucursal_id) x;
    end if;
    v_cant := v_cant + 1;
  end loop;
  return v_cant;
end;
$$;
revoke execute on function public.vigilar_desatendidos() from public, anon, authenticated;

-- La alerta de 30 minutos a supervisores queda reemplazada por esta revisión.
select cron.unschedule('alertar-leads-no-atendidos') where exists (select 1 from cron.job where jobname = 'alertar-leads-no-atendidos');
select cron.schedule('vigilar-desatendidos', '*/5 * * * *', 'select public.vigilar_desatendidos()');
