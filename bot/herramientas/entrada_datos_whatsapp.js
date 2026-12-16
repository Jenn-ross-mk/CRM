// Convierte lo que manda Meta (WhatsApp) al mismo formato que el chat de prueba.
// Ignora los avisos de estado (enviado, entregado, leído) y las reacciones.
const salida = [];

for (const item of $input.all()) {
  const j = item.json;
  // n8n puede entregar el "value" de Meta directo o el cuerpo completo (entry → changes → value)
  const valores = j.entry
    ? j.entry.flatMap(e => (e.changes || []).map(c => c.value || {}))
    : [j];

  for (const v of valores) {
    const contactos = v.contacts || [];
    for (const m of v.messages || []) {
      const contacto = contactos.find(c => c.wa_id === m.from) || contactos[0] || {};
      const nombre = contacto.profile?.name || '';
      let texto = '';
      let media = null;

      switch (m.type) {
        case 'text': texto = m.text?.body || ''; break;
        case 'image': media = m.image; texto = m.image?.caption || ''; break;
        case 'sticker': media = m.sticker; break;
        case 'audio': media = m.audio; break;
        case 'document': media = m.document; texto = m.document?.caption || ''; break;
        case 'button': texto = m.button?.text || ''; break;
        case 'interactive':
          texto = m.interactive?.button_reply?.title || m.interactive?.list_reply?.title || ''; break;
        case 'location':
          texto = `[El cliente envió una ubicación: ${[m.location?.name, m.location?.address].filter(Boolean).join(', ') || `${m.location?.latitude}, ${m.location?.longitude}`}]`; break;
        case 'video': texto = m.video?.caption || '[El cliente envió un video]'; break;
        case 'reaction': continue;
        default: texto = '[El cliente envió un mensaje que no se puede leer]';
      }

      if (!media && !texto.trim()) continue;

      salida.push({ json: {
        canal: 'whatsapp',
        sessionId: m.from,
        chatInput: texto,
        nombre,
        telefono: '+' + m.from,
        mensaje_id: m.id,
        es_prueba: false,
        media_id: media?.id || '',
        media_tipo: media?.mime_type || '',
        media_nombre: m.document?.filename || '',
      } });
    }
  }
}

return salida;
