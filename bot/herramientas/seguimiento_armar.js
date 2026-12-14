// Arma el texto del seguimiento. Usa solo el nombre que el cliente dio en la charla (primera palabra);
// si no lo dio, el mensaje sale sin nombre.
const base = 'quedo a tu disposición por si querés avanzar. Si preferís, te paso con un asesor para que te ayude con lo que necesites.';

return $input.all().map(item => {
  const d = item.json;
  const primero = String(d.nombre || '').trim().split(/\s+/)[0] || '';
  const nombre = primero ? primero.charAt(0).toUpperCase() + primero.slice(1).toLowerCase() : '';
  const texto = nombre ? `${nombre}, ${base}` : base.charAt(0).toUpperCase() + base.slice(1);
  return { json: { lead_id: d.lead_id, seguimiento: d.seguimiento, canal: d.canal, canal_id: d.canal_id, es_prueba: d.es_prueba, texto } };
});
