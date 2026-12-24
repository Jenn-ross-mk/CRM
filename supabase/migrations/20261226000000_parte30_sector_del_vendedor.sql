-- =====================================================================
-- Parte 30: un chat sin sector o sin sucursal toma los del vendedor que lo atiende
-- ---------------------------------------------------------------------
-- Antes: el sector y la sucursal del chat solo los cargaba el bot al derivar. Si un chat quedaba a cargo de un
-- vendedor por otro camino (lo tomó al escribirle al cliente, o se lo asignó un supervisor), quedaba
-- "Sin sector" y "Sucursal —".
-- Ahora: cada vez que un chat queda a cargo de un vendedor (rol vendedor), si le falta el sector o la sucursal,
-- se le cargan los de ese vendedor. Lo que el chat ya tiene no se toca. Con administradores o supervisores no
-- cambia nada (no tienen sector).
-- También se completan los chats que ya quedaron así.
-- =====================================================================

create or replace function public.completar_sector_del_vendedor()
returns trigger language plpgsql security definer set search_path = public as $$
declare v record;
begin
  if new.vendedor_id is not null and (new.sector is null or new.sucursal_id is null) then
    select sector, sucursal_id into v from public.usuarios where id = new.vendedor_id and rol = 'vendedor';
    if found then
      new.sector      := coalesce(new.sector, v.sector);
      new.sucursal_id := coalesce(new.sucursal_id, v.sucursal_id);
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public.completar_sector_del_vendedor() from public, anon, authenticated;

drop trigger if exists trg_completar_sector_del_vendedor on public.leads;
create trigger trg_completar_sector_del_vendedor
before insert or update of vendedor_id on public.leads
for each row execute function public.completar_sector_del_vendedor();

-- Chats abiertos que ya tienen vendedor y les falta el sector o la sucursal.
update public.leads l
   set sector      = coalesce(l.sector, u.sector),
       sucursal_id = coalesce(l.sucursal_id, u.sucursal_id)
  from public.usuarios u
 where u.id = l.vendedor_id and u.rol = 'vendedor'
   and (l.sector is null or l.sucursal_id is null)
   and l.estado <> 'cerrado';
