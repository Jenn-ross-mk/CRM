// Arma un envío a WhatsApp por cada mensaje que escribió el bot, en el mismo orden.
// Se responde desde el mismo número de WhatsApp al que escribió el cliente (lo informa Meta en el mensaje).
const NUMERO_ID = String($('WhatsApp Trigger').first().json.metadata?.phone_number_id || '');
if (!NUMERO_ID) throw new Error('El mensaje de WhatsApp no trae el número que lo recibió (metadata.phone_number_id).');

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
