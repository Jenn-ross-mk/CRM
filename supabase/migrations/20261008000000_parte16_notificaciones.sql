-- =============================================================
-- Parte 16 — Notificaciones del CRM
-- =============================================================
-- Qué hace:
--   1. Tabla notificaciones: cada usuario ve y marca como leídas solo las suyas. Llegan al momento
--      (Supabase Realtime), sin recargar la página.
--   2. Lead asignado: cada vez que se le asigna un lead a un vendedor (el bot, la cola, una reasignación
--      o una asignación a mano), el vendedor recibe "Te asignaron un lead nuevo". Si se lo asignó él mismo
--      (por ejemplo, al cargar un lead a mano), no.
--   3. Lead no atendido: si pasan 30 minutos desde la asignación y el vendedor todavía no le escribió al
--      cliente, reciben una alerta los supervisores de la sucursal del lead (si la sucursal no tiene
--      supervisores, los administradores). Una sola alerta por asignación. Lo revisa
--      alertar_leads_no_atendidos(), que se programa en la Parte 16b para correr cada 5 minutos.
--
-- Resultado esperado: "Success. No rows returned".

create table public.notificaciones (
  id          bigint generated always as identity primary key,
  usuario_id  bigint not null references public.usuarios(id) on delete cascade,
  lead_id     bigint references public.leads(id) on delete cascade,
  tipo        text not null check (tipo in ('lead_asignado', 'lead_no_atendido')),
  mensaje     text not null,
  origen_id   bigint references public.notificaciones(id) on delete cascade,
  leida       boolean not null default false,
  creado_en   timestamptz not null default now()
);
create index notificaciones_usuario_idx on public.notificaciones (usuario_id, creado_en desc);
create index notificaciones_asignado_idx on public.notificaciones (creado_en) where tipo = 'lead_asignado';
create unique index notificaciones_una_alerta on public.notificaciones (origen_id, usuario_id) where origen_id is not null;

alter table public.notificaciones enable row level security;
revoke all on public.notificaciones from anon, authenticated;
grant select on public.notificaciones to authenticated;
grant update (leida) on public.notificaciones to authenticated;
create policy notificaciones_lectura on public.notificaciones for select to authenticated
  using (usuario_id = public.mi_usuario_id());
create policy notificaciones_leida on public.notificaciones for update to authenticated
  using (usuario_id = public.mi_usuario_id()) with check (usuario_id = public.mi_usuario_id());

-- Que lleguen al momento al CRM abierto.
alter publication supabase_realtime add table public.notificaciones;

-- Quién hizo cada asignación (vacío = el sistema: el bot o la cola).
alter table public.asignaciones add column asignado_por bigint references public.usuarios(id) default public.mi_usuario_id();

-- Nombre para mostrar de un lead: el que dio el cliente, si no el de su perfil.
create or replace function public.nombre_lead(p_lead_id bigint)
returns text language sql stable security definer set search_path = public as $$
  select coalesce(nullif(trim(l.nombre_cliente), ''), nullif(trim(c.nombre_perfil), ''), 'Cliente sin nombre')
  from public.leads l join public.contactos c on c.id = l.contacto_id where l.id = p_lead_id
$$;

-- 2. Lead asignado.
create or replace function public.notificar_asignacion()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.motivo = 'automatica' or new.asignado_por is distinct from new.vendedor_id then
    insert into public.notificaciones (usuario_id, lead_id, tipo, mensaje)
    values (new.vendedor_id, new.lead_id, 'lead_asignado', 'Te asignaron un lead nuevo: ' || public.nombre_lead(new.lead_id));
  end if;
  return new;
end;
$$;

create trigger trg_notificar_asignacion
  after insert on public.asignaciones
  for each row execute function public.notificar_asignacion();

-- 3. Lead no atendido a los 30 minutos. Devuelve cuántas alertas creó.
create or replace function public.alertar_leads_no_atendidos()
returns integer language plpgsql security definer set search_path = public as $$
declare v_cant integer;
begin
  with pendientes as (
    select n.id as origen_id, n.lead_id, n.usuario_id as vendedor_id, l.sucursal_id
    from public.notificaciones n
    join public.leads l on l.id = n.lead_id
    where n.tipo = 'lead_asignado'
      and n.creado_en <= now() - interval '30 minutes'
      and n.creado_en > now() - interval '1 day'
      and l.vendedor_id = n.usuario_id
      and l.estado not in ('cerrado', 'perdido', 'no_contactar')
      and not exists (select 1 from public.mensajes m
                      where m.lead_id = n.lead_id and m.autor_tipo = 'vendedor' and m.creado_en >= n.creado_en)
      and not exists (select 1 from public.notificaciones a where a.origen_id = n.id)
  ),
  destinos as (
    select p.origen_id, p.lead_id, p.vendedor_id, u.id as usuario_id
    from pendientes p
    join public.usuarios u on u.activo and u.rol = 'supervisor'
      and (u.sucursal_id = p.sucursal_id
           or exists (select 1 from public.supervisor_sucursales s where s.usuario_id = u.id and s.sucursal_id = p.sucursal_id))
    union
    select p.origen_id, p.lead_id, p.vendedor_id, u.id
    from pendientes p
    join public.usuarios u on u.activo and u.rol = 'admin'
    where not exists (
      select 1 from public.usuarios s
      where s.activo and s.rol = 'supervisor'
        and (s.sucursal_id = p.sucursal_id
             or exists (select 1 from public.supervisor_sucursales ss where ss.usuario_id = s.id and ss.sucursal_id = p.sucursal_id)))
  )
  insert into public.notificaciones (usuario_id, lead_id, tipo, mensaje, origen_id)
  select d.usuario_id, d.lead_id, 'lead_no_atendido',
         public.nombre_lead(d.lead_id) || ': ' || v.nombre || ' no le escribió en 30 minutos desde que se lo asignaron.',
         d.origen_id
  from destinos d join public.usuarios v on v.id = d.vendedor_id
  on conflict do nothing;
  get diagnostics v_cant = row_count;
  return v_cant;
end;
$$;

revoke execute on function public.nombre_lead(bigint) from public, anon, authenticated;
revoke execute on function public.alertar_leads_no_atendidos() from public, anon, authenticated;
