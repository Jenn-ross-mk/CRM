// Resultado de guardar la consulta en Baserow
const r = $input.first().json;
if (r.error || !r.id) {
  return [{ json: { registrado: false, instruccion: 'No se pudo registrar la consulta. Seguí la conversación normalmente, sin mencionarlo al cliente.' } }];
}
return [{ json: { registrado: true, instruccion: 'Consulta registrada. Seguí la conversación normalmente, sin mencionarlo al cliente.' } }];
