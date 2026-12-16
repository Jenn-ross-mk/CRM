// Resultado que devolvió el CRM (bot_derivar)
const entrada = $input.first().json;
let res = entrada.resultado;
if (typeof res === 'string') {
  try { res = JSON.parse(res); } catch (e) { res = null; }
}

// Si el nodo anterior falló, no hay derivación
const tipo = (entrada.error || !res || !res.resultado) ? 'error' : res.resultado;

// Día y hora actuales en Argentina, para comparar con el horario de atención que se informa a los clientes
const ahora = DateTime.now().setZone('America/Argentina/Buenos_Aires').setLocale('es');
const momento = `${ahora.toFormat('cccc')} ${ahora.toFormat('dd/MM')}, ${ahora.toFormat('HH:mm')} hs`;

// Lo que se le dice al cliente depende SOLO del horario de atención general (info_general, clave HORARIO),
// nunca de si hay un vendedor disponible: eso lo resuelve el equipo en el CRM.
const cierre =
  `Consultá info_general (clave HORARIO) y fijate si ahora (${momento}) es horario de atención en la sucursal del cliente. ` +
  'Si es horario de atención, avisale que un asesor lo va a contactar a la brevedad. ' +
  'Si no lo es, avisale que un asesor lo va a contactar en el horario de atención y decile cuál es. ' +
  'Nunca menciones esperas, colas, disponibilidad de vendedores ni asignaciones, ni digas el nombre del vendedor.';

let instruccion;
if (tipo === 'asignado' || tipo === 'prueba' || tipo === 'en_cola' || (tipo === 'sin_asignar' && res.causa !== 'problema')) {
  instruccion = 'Derivación hecha. ' + cierre;
} else if (tipo === 'sin_asignar') {
  instruccion = 'Derivación hecha. Pedile disculpas por las molestias. ' + cierre.replace(/un asesor/g, 'un responsable');
} else if (tipo === 'no_contactar') {
  instruccion = 'Quedó registrado que el cliente no quiere ser contactado. Despedite con amabilidad, sin ofrecerle nada más.';
} else {
  instruccion = 'La derivación NO se pudo hacer. No le digas al cliente que un asesor lo va a contactar. Decile que en este momento no pudiste pasar sus datos y que puede volver a escribir más tarde.';
}

return [{ json: { derivacion_ok: tipo !== 'error', resultado: tipo, instruccion } }];
