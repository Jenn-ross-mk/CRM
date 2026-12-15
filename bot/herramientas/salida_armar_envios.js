// Arma un envío a WhatsApp por cada mensaje que escribió el bot, en el mismo orden.
// ID del número de WhatsApp que envía (hoy, el número de prueba de Meta).
const NUMERO_ID = '1473438572522803';

const partes = $('Separar mensajes').all();
const guardados = $input.all();
const canal_id = String($('Ordenar datos').first().json.canal_id || '');
// Meta manda los celulares de Argentina como 549 + área + número; para enviar se usa 54 + área + número
const para = /^549\d{10}$/.test(canal_id) ? '54' + canal_id.slice(3) : canal_id;

return partes.map((p, i) => {
  const d = p.json;
  let cuerpo;
  if (d.tipo === 'imagen') {
    cuerpo = { type: 'image', image: { link: d.media_url } };
  } else if (d.tipo === 'documento') {
    const nombre = decodeURIComponent(String(d.media_url).split('?')[0].split('/').pop() || '') || 'archivo.pdf';
    cuerpo = { type: 'document', document: { link: d.media_url, filename: nombre } };
  } else {
    cuerpo = { type: 'text', text: { body: d.contenido, preview_url: true } };
  }
  return { json: {
    mensaje_id: guardados[i]?.json?.mensaje_id ?? null,
    url: `https://graph.facebook.com/v25.0/${NUMERO_ID}/messages`,
    cuerpo: { messaging_product: 'whatsapp', recipient_type: 'individual', to: para, ...cuerpo },
  } };
});
