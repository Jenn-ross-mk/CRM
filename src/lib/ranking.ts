import type { Miembro, Sector, Sucursal } from './tipos';

/** Cantidad de ventas de un vendedor en una sucursal y sector (lo que devuelve la función ranking_ventas de la base). */
export interface ConteoVentas {
  vendedor_id: number;
  sucursal_id: number | null;
  sector: Sector;
  ventas: number;
}

/** Ranking por cantidad de ventas. Incluye a todos los vendedores activos del sector (aunque tengan 0). */
export function calcularRanking(conteos: ConteoVentas[], usuarios: Miembro[], sucursales: Sucursal[], sector: Sector, sucursalId?: number | null) {
  const nombreSuc = new Map(sucursales.map((s) => [s.id, s.nombre]));
  const conteo = new Map<number, number>();
  for (const c of conteos) {
    if (c.sector !== sector) continue;
    if (sucursalId && c.sucursal_id !== sucursalId) continue;
    conteo.set(c.vendedor_id, (conteo.get(c.vendedor_id) ?? 0) + Number(c.ventas));
  }
  return usuarios
    .filter((u) => u.rol === 'vendedor' && u.sector === sector && (u.activo || conteo.has(u.id)) && (!sucursalId || u.sucursal_id === sucursalId))
    .map((u) => ({ id: u.id, nombre: u.nombre, sucursal: u.sucursal_id ? nombreSuc.get(u.sucursal_id) ?? '—' : '—', ventas: conteo.get(u.id) ?? 0, foto: u.foto_url }))
    .sort((a, b) => b.ventas - a.ventas || a.nombre.localeCompare(b.nombre));
}
