// Respuesta que escribió la IA
const texto = String($('AI Agent').first().json.output || '');
const lead = $('Guardar mensaje en CRM').first().json.lead;
const lead_id = lead.lead_id;

// El saludo lo pone el flujo (no la IA), solo en la primera respuesta de la conversación
const SALUDO = '¡Hola! Soy parte del equipo comercial de Akar Automotores Chevrolet, gracias por escribirnos.';

// Cada bloque separado por [NM] es un mensaje aparte
let partes = texto
  .split(/\s*\[NM\]\s*/i)
  .map(p => p.replace(/\\n/g, '\n').trim())
  .filter(Boolean);

// Si la IA escribió la lista en un solo renglón ("…: - Montana: … - S10: …"), cada opción va en su renglón
partes = partes.map(p => {
  const i = p.search(/:\s+-\s+\S/);
  if (i === -1) return p;
  return p.slice(0, i + 1) + p.slice(i + 1).replace(/\s+-\s+(?=\S)/g, '\n- ');
});

// Si la IA igual escribió un saludo, se saca: el único saludo es el del flujo
const saludoIA = /^¡?hola!?[^\n]*?gracias por (?:escribirnos|ponerte en contacto con nosotros)[.!]?\s*/i;
partes = partes.map(p => p.replace(saludoIA, '').trim()).filter(Boolean);
if (lead.bot_ya_respondio === false) partes.unshift(SALUDO);

// Si un mensaje trae una lista, la pregunta final va en un mensaje aparte
partes = partes.flatMap(p => {
  if (!/\n\s*[-•]/.test(p)) return [p];
  const m = p.match(/^([\s\S]*[.!:\n])\s*(¿[^?¿]*\?)\s*$/);
  return m ? [m[1].trim(), m[2].trim()] : [p];
});

// Una URL sola de imagen o PDF se guarda como archivo; el resto, como texto
return partes.map(p => {
  let tipo = 'texto';
  if (/^https?:\/\/\S+$/i.test(p)) {
    const limpio = p.split('?')[0].toLowerCase();
    if (/\.(jpe?g|png|webp|gif)$/.test(limpio)) tipo = 'imagen';
    else if (/\.pdf$/.test(limpio)) tipo = 'documento';
  }
  return { json: {
    lead_id,
    tipo,
    contenido: tipo === 'texto' ? p : '',
    media_url: tipo === 'texto' ? '' : p,
  } };
});
