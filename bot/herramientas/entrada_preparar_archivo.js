// Junta el archivo descargado de WhatsApp con los datos del mensaje
const d = $('Datos de WhatsApp').item.json;
const archivo = $input.item.binary.data0;
const tipo = String(d.media_tipo || archivo.mimeType || '').split(';')[0].trim();
const extensiones = {
  'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp',
  'audio/ogg': 'ogg', 'audio/mpeg': 'mp3', 'audio/mp4': 'm4a', 'audio/aac': 'aac', 'audio/amr': 'amr',
  'application/pdf': 'pdf',
};
const extension = extensiones[tipo] || 'bin';
archivo.mimeType = tipo;
archivo.fileExtension = extension;
archivo.fileName = d.media_nombre || `archivo.${extension}`;
return { json: d, binary: { data0: archivo } };
