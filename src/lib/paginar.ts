/** Filas por pedido. Supabase devuelve como máximo 1000 filas por consulta (max-rows del proyecto). */
const PAGINA = 1000;

type Respuesta = { data: unknown; error: { message: string } | null };
interface Paginable {
  range(desde: number, hasta: number): PromiseLike<Respuesta>;
}

/**
 * Trae TODAS las filas de una consulta, de a páginas, para que ninguna lista ni cuenta quede cortada en 1000.
 * `armar` tiene que crear la consulta de nuevo en cada llamada (la consulta de Supabase se modifica al usarla)
 * y ordenarla terminando en una columna única (por ejemplo `id`), para que las páginas no se pisen ni salteen filas.
 * Termina cuando llega una página incompleta (la última), sin pedir una página vacía de más: PAGINA tiene que ser
 * igual al máximo de filas del proyecto (Supabase: API Settings → Max rows, 1000 por defecto).
 * Si la base devuelve un error, lo lanza: es mejor mostrar el error que números incompletos.
 */
export async function todasLasFilas<T>(armar: () => Paginable): Promise<T[]> {
  const filas: T[] = [];
  for (;;) {
    const { data, error } = await armar().range(filas.length, filas.length + PAGINA - 1);
    if (error) throw new Error(error.message);
    const pagina = (data ?? []) as T[];
    filas.push(...pagina);
    if (pagina.length < PAGINA) return filas;
  }
}

/** Parte una lista en grupos (para filtros `.in(...)` con muchos ids, que no entran en una sola URL). */
export function enGrupos<T>(lista: T[], tamano = 300): T[][] {
  const grupos: T[][] = [];
  for (let i = 0; i < lista.length; i += tamano) grupos.push(lista.slice(i, i + tamano));
  return grupos;
}
