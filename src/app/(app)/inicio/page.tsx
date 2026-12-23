import { alertasProximas, listarSucursales, listarUsuarios, notificacionesRecientes, rangoMes, rankingVentas } from '@/lib/datos';
import { mesClave, nombreMes } from '@/lib/fechas';
import { calcularRanking } from '@/lib/ranking';
import { exigirRol } from '@/lib/sesion';
import type { Sector } from '@/lib/tipos';
import { Inicio } from './inicio';

export default async function InicioPage() {
  const { usuario } = await exigirRol(['vendedor']);
  const mes = mesClave();
  const [agenda, avisos, ventas, usuarios, sucursales] = await Promise.all([
    alertasProximas(usuario.id),
    notificacionesRecientes(usuario.id),
    rankingVentas(rangoMes(mes)),
    listarUsuarios(),
    listarSucursales(),
  ]);
  const top = (sector: Sector) => calcularRanking(ventas, usuarios, sucursales, sector).slice(0, 3);

  return (
    <Inicio
      mes={nombreMes(mes, false)}
      agenda={agenda}
      avisos={avisos.slice(0, 8)}
      rankingConv={top('convencional')}
      rankingPlan={top('plan_ahorro')}
    />
  );
}
