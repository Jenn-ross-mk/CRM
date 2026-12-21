# Workflows de n8n (copia de respaldo)

Copia exacta de los 8 workflows "V1 · " del n8n propio (akar-n8n.concesionariaakar.shop), bajada el 21/12/2026.
No tiene claves: cada nodo guarda solo el **nombre** de su credencial.

| Archivo | Workflow en n8n | ID en el n8n actual | Estado |
|---|---|---|---|
| bot_v1.json | V1 · bot V1 | 3jAlgC3TouOSYQ7i | Publicado |
| enviar_mensajes_del_crm.json | V1 · Enviar mensajes del CRM | XW8a3Tf72mI2awhW | Publicado |
| 02_optimizacion_constante.json | V1 · 02. optimizacion_constante | sVihS09TR8EQ439M | Publicado |
| 04_registrar_leads.json | V1 · 04. registrar_leads | MXwSRGkiI65QQN0M | Publicado |
| 05_buscar_vehiculos_baserow.json | V1 · 05. Buscar_vehiculos_baserow | wp2jgbb43hZl1mtm | Publicado |
| 08_derivar_a_humano.json | V1 · 08. Derivar_a_humano | CCMC2vh7JT9ktpXO | Publicado |
| 10_info_general.json | V1 · 10. info_general | 6PiSB3h5FzOBvu5J | Publicado |
| herramienta_meta.json | V1 · Herramienta Meta | n7oJoxabABHj8Sky | Sin publicar (se ejecuta a mano) |

## Cómo importarlos en un n8n nuevo

1. Crear primero las 6 credenciales con estos nombres exactos: V1 · CRM prueba (Postgres), V1 · Supabase,
   V1 · Baserow, V1 · OpenAI, V1 · WhatsApp bot V1 (WhatsApp API), V1 · WhatsApp OAuth (WhatsApp OAuth API).
2. Importar los 5 subflujos (02, 04, 05, 08, 10) con menú → Import from file, y publicarlos.
3. Importar enviar_mensajes_del_crm.json y herramienta_meta.json.
4. Importar bot_v1.json. En cada herramienta del AI Agent (Buscar_vehiculos_baserow, Derivar_humano, info_general,
   registrar_leads, optimizacion_constante) volver a elegir el subflujo de la lista: los IDs guardados son los del
   n8n actual y en uno nuevo cambian.
5. Abrir cada nodo con credencial y confirmar que quedó elegida la del mismo nombre.
6. Publicar. Nunca tocar Execute en el WhatsApp Trigger.

El paso a paso completo está en el manual (capítulo 14).

## Mantenerla al día

Si se cambia un workflow en n8n, hay que volver a bajarlo y reemplazar su archivo acá, para que la copia no quede vieja.
