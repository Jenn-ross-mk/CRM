# Bot de Akar en n8n — cómo seguir (traspaso entre sesiones)

Este documento resume una sesión de trabajo con Claude para reconstruir el bot de WhatsApp/Instagram/Messenger
de Akar en n8n, conectado a este CRM. **Una sesión nueva debe leer esto antes de hacer nada.**

## Cómo trabajar con la usuaria (muy importante)

- **Ella arma el bot con sus manos en n8n.** Claude NO arma archivos para importar: la guía clic por clic, un paso por mensaje, y espera que ella le diga que lo hizo.
- **Todo código (SQL, expresiones, etc.) se pega completo en el chat.** Nunca mandarla a copiar archivos de GitHub ni de otro lado.
- Ella **no es técnica**. Explicar todo en palabras simples, **de a un paso**, y esperar su respuesta.
- **No decidir nada por cuenta propia** ni crear, subir o borrar cosas sin explicar antes y tener su OK.
- **No inventar.** Si algo no se puede comprobar o no funciona, decirlo claramente en vez de emparchar.
- **Mantener la estructura original** de los workflows: corregir solo lo necesario.
- Hay **fecha límite**: priorizar construir el bot. Los nombres (por ejemplo el path del webhook, "bot V1") se definen después.
- Las credenciales (claves de Meta, OpenAI, n8n, Supabase) **se cargan al final**.
- Las versiones de prueba viejas (BT_flujo_madre, BT_get_cars, BT_derivar_humano) **no se usan ni como referencia**.

## Dónde se arma

En una cuenta **nueva** de n8n Cloud (botakar.app.n8n.cloud), vacía. Se empieza desde cero: no se reutilizan webhooks, credenciales ni nada del n8n viejo (akar-n8n…), que queda como está.

## Los workflows originales

Son 28 workflows exportados de n8n que la usuaria pegó en el chat (no están en el repositorio).
Siguen en el historial de la sesión original. En una sesión nueva, **pedirle que los vuelva a pegar**, empezando por "01. Flujo madre".
Dos de ellos tenían claves escritas dentro: hay que borrarlas antes de pegarlos.
- *BT_derivar_humano*: token de Meta en el nodo `register_number_meta`. Este workflow no se usa.
- *Workflows_backups*: API key de n8n en el nodo `Return N8N Workflows`.

Carpetas en n8n:
- **Sistema…:** 01. Flujo madre, 02. Optimizacion_constante, 04. registrar_leads, 05. Buscar_vehiculos_baserow,
  08. Derivar_a_humano, 10. info_general, Notificador_errores, Dasboard_update_messenger_instagram,
  update_dashboard_center, registra_leads_recuperar_baserrow, Workflows_backups.
- **Seguimi…:** Control de Seguimientos, Seguimiento 1 Lead Tibio/Caliente, Seguimiento 2 Lead Tibio/Caliente,
  Seguimiento 1 a Leads Frios, aviso_vendedor, S1 - Lead Frio, S1 Lead Tibio/Caliente, S2 Lead Tibio/Caliente,
  RG, RP1, RP2, IC1, IC2.
- **back_tes…:** BT_flujo_madre, BT_derivar_humano, BT_get_cars, recuperar_reagsignar_leads.

Vista del bot original para revisarlo nodo por nodo (artifact privado de la usuaria):
https://claude.ai/artifact/NvxiC3qC3ysyLCL98LiBZV

## Reglas decididas

1. **Canales:** Chatwoot se elimina. Meta (WhatsApp, Instagram, Messenger) le manda los mensajes directo a n8n.
   - En Instagram y Messenger el cliente se identifica por canal + el número que asigna Meta (`contactos.canal_id`).
   - El bot no pide el teléfono en Instagram ni Messenger: lo pide el vendedor después.
2. **Baserow se mantiene** para el stock 0km (tabla 11), la información general (16), los ejemplos de anuncios (18) y las consultas sin respuesta (4).
   - La ficha del cliente pasa al CRM.
   - Ya no hay base de usados: la tabla 12 no se usa.
3. **Qué hace el bot según lo que busca el cliente:**
   - 0km (convencional / plan de ahorro): conversa completo, califica, muestra stock, pide nombre y localidad, y deriva.
   - Usados: pregunta qué busca; cuando pregunta por un vehículo, pide nombre y localidad y deriva a Usados.
   - Postventa y repuestos: pregunta la consulta, el nombre y la localidad, y deriva al área.
   - Los mensajes predeterminados los escribe la usuaria.
4. **Reparto al derivar:** sucursal (según la localidad) → sector → vendedores dentro de su horario → el que menos leads tiene en el día.
   - La cuenta vuelve a cero cada mañana.
   - Usados, postventa y repuestos van solo a vendedores de esa área.
5. **Fuera de horario:** el bot conversa igual. Antes de derivar le recuerda el horario y le avisa que un asesor lo contacta en esa franja.
   - El lead queda en cola y se asigna cuando entra el primer vendedor de su turno (`procesar_cola`).
6. **Otras zonas:** el bot avisa dónde está Akar (sucursales en Comodoro, Madryn, Trelew y Esquel; también atiende localidades de Santa Cruz y Río Negro) y pregunta si quiere seguir.
   - Si acepta, queda sin vendedor ("Sin asignar" en Mensajes) para los administradores.
   - La lista de zonas cercanas se arma más adelante.
   - La pantalla de Mensajes del CRM queda como está.
7. **Etiqueta "humano":** al ponerla, el bot se calla. Al sacarla, el bot vuelve solo si el lead no tiene vendedor.
8. **Seguimientos:** 2, iguales para todos, a los **30 minutos** y a las **2 horas** sin respuesta del cliente.
   - Se mandan como texto común, solo de 7 a 22 h. Fuera de esa franja el bot igual contesta si el cliente escribe.
   - Solo para clientes que atiende el bot.
   - Los textos los escribe la usuaria.
   - Reemplazan a Control de Seguimientos y a los tres workflows "Seguimiento".
9. **Plantillas nuevas de Meta** para retomar conversaciones después de las 24 h. Reemplazan a S1, S2, RG, RP1, RP2, IC1 e IC2.
10. **Pruebas** con el chat de prueba de n8n.
    - Se guardan de forma temporal (contactos `es_prueba`, se borran con `bot_borrar_pruebas`) y se pueden ver en el CRM mientras existen.
    - En prueba no se asignan vendedores reales, no se mandan mails ni se envía nada a Meta.
11. **Para más adelante:**
    - Cambiar todas las claves.
    - Armar la lista de zonas.
    - Decidir sobre las métricas (update_dashboard_center, Dasboard_update…), aviso_vendedor, registra_leads_recuperar, recuperar_reagsignar_leads y Notificador_errores (la casilla de mail).

## Confirmado por la usuaria

1. **Al derivar, el bot deja de responder siempre.** Antes avisa que deriva y, si es fuera de horario, informa el horario de atención.
2. **Los 2 seguimientos son 2 en total por cliente** (no se reinician).
3. **Cliente enojado o que pide un responsable** (motivo "problema"): va a "Sin asignar" con la etiqueta **"urgente"** (roja), que pone el bot.

## Lo que ya está hecho

- `supabase/migrations/20261001000000_parte9_bot.sql` (Parte 9). Funciones que llama n8n:
  - `bot_registrar_entrante`, `bot_registrar_saliente`, `bot_actualizar_ficha`, `bot_derivar`;
  - `bot_leads_para_seguimiento` y `bot_registrar_seguimiento`;
  - `bot_borrar_pruebas`;
  - las etiquetas "humano" (con su trigger) y "urgente", y `contactos.es_prueba`.
  - **Ya se ejecutó en el Supabase del CRM de prueba (1/10/2026, "Success").** No volver a ejecutarla.
- `supabase/tests/parte9_bot_test.sql`: 35 pruebas. Todas pasan en una copia local del CRM (Postgres 16 con las migraciones 1 a 9).

- `supabase/migrations/20261002000000_parte10_archivos.sql` (Parte 10): carpeta privada "mensajes" en Supabase Storage para las fotos, audios y PDF de los clientes. Cada usuario abre solo los archivos de los mensajes que puede ver. n8n sube con service_role y guarda la ruta en `mensajes.media_url`. Prueba: `supabase/tests/parte10_archivos_test.sql`. **Ya se ejecutó en el Supabase del CRM de prueba ("Success").**
  - Mensajes del CRM ya muestra esos archivos (foto en miniatura, audio para escuchar, documento con enlace) con un enlace temporal. Publicado.

- `supabase/migrations/20261003000000_parte11_juntar_mensajes.sql` (Parte 11): **Redis no se usa**. Decisión de la usuaria: el bot junta los mensajes seguidos usando el CRM. Después de esperar 30 s, `bot_mensajes_pendientes(lead, mensaje)` dice si es el último mensaje del cliente y devuelve todos los mensajes sin contestar juntos (y el modo, por si lo derivaron durante la espera). `bot_guardar_transcripcion` guarda la descripción de fotos / transcripción de audios en la tabla `mensaje_transcripciones`, **solo para el bot** (decisión de la usuaria: los vendedores no la ven). Prueba: `supabase/tests/parte11_juntar_mensajes_test.sql`. **Ya se ejecutó en Supabase ("Success").**

- `supabase/migrations/20261004000000_parte12_memoria_bot.sql` (Parte 12): tabla `n8n_chat_histories` (memoria de la IA, clave `canal:canal_id`) creada de antemano con seguridad activada y sin acceso desde el CRM; `bot_borrar_pruebas` también borra la memoria de las pruebas. Prueba: `supabase/tests/parte12_memoria_bot_test.sql`. **Ya se ejecutó en Supabase ("Success").**
- **Baserow:** se usa el mismo del bot viejo (`https://akar-baserow.concesionariaakar.shop`), credencial "Baserow Akar" en n8n. Base 2; tablas 11 (stock 0km), 16 (info general), 18 (ejemplos de anuncios), 4 (consultas sin respuesta).
- **n8n (bot V1) hecho hasta "Variables":** chat de prueba → Ordenar datos → ¿Tiene archivo? → (Subir archivo) → Guardar mensaje en CRM → ¿Humano o no? → ¿Audio, Texto o Imagen? → [Texto] Esperar Último Input (30 s) → Obtener Inputs → ¿Es el último? → resp_marketing_ads → mensaje y respuesta → Aggregate → Variables. Faltan: ramas Imagen/pdf/Audio, AI Agent y lo que sigue.

- `supabase/migrations/20261005000000_parte13_seguimientos.sql` (Parte 13): el seguimiento 2 espera además 90 min desde el último mensaje del bot (no salen los dos pegados a la mañana); ningún seguimiento pasadas 23 h del último mensaje del cliente (regla de 24 h de Meta); `bot_enviar_seguimiento(lead, n, texto)` reemplaza a `bot_registrar_seguimiento`: guarda el mensaje (pendiente), el número, el historial y la memoria de la IA (formato de n8n verificado con una fila real), y devuelve enviar=false si ya no corresponde. Prueba: `supabase/tests/parte13_seguimientos_test.sql` (24 OK). **Ya se ejecutó en Supabase ("Success").**

- Partes 14 y 15 (decisión 14/12/2026, para gastar pocas ejecuciones): **un solo seguimiento, a las 2 h** sin respuesta, revisando **cada 1 hora de 7 a 22 h** (~450 ejecuciones/mes). Texto: "{nombre}, quedo a tu disposición por si querés avanzar. Si preferís, te paso con un asesor para que te ayude con lo que necesites." Nombre: solo el que el cliente dio en la charla (nunca el del perfil); si no hay, sin nombre. Prueba: `supabase/tests/parte15_seguimiento_test.sql` (20 OK).

- Parte 16 (notificaciones del CRM): tabla `notificaciones` (cada uno ve/marca solo las suyas; Realtime). Aviso al vendedor en cada asignación (trigger en `asignaciones`; no avisa si se lo asignó él mismo; columna nueva `asignaciones.asignado_por`). Si en **30 min** el vendedor no le escribió al cliente, alerta a los supervisores de la sucursal (o a los admins si no hay) con `alertar_leads_no_atendidos()`, que corre cada 5 min con pg_cron (Parte 16b). Campana en la barra superior + aviso emergente (`src/components/notificaciones.tsx`). Prueba: `supabase/tests/parte16_notificaciones_test.sql` (15 OK). **Orden:** primero el SQL en Supabase, después publicar el CRM.

- 15/12/2026: **registrar_leads** usa un campo por dato (nombre, localidad, tipo, sector, vehiculo_interes, marca, modelo_anio, forma_pago, entrega_usado, pregunto_precio, resumen) en lugar de un JSON en texto (la IA a veces mandaba los datos sueltos y n8n lo rechazaba). Probado: ficha completa. **Saludo** (Parte 17): lo agrega "Separar mensajes" cuando `lead.bot_ya_respondio` es false; la IA nunca saluda (prompt actualizado). Probado.

- **Modelo de la IA:** decisión de la usuaria: **Google Gemini** (gemini-2.5-flash, estable, temperatura 0) en lugar de OpenAI gpt-4.1. Si responde mal en las pruebas, se cambia el nodo por OpenAI o un Gemini "pro". Prompt adaptado: `bot/prompt_flujo_madre.md`.

- **Baserow nuevo (decisión de la usuaria):** espacio de trabajo "Bot Akar", base "Bot Akar", tabla **Vehiculos_0km** con columnas: modelo, puntos_fuertes, disponible, version, segmento, transmision, combustible, **financiamiento**, promocion, promo_desde, promo_hasta, foto, ficha_tecnica, link_web. 28 versiones cargadas (datos de la tabla vieja corregidos). IDs (base 3): Vehiculos_0km = tabla 19, Informacion_General = 20 (clave, contenido; claves EMPRESA, SERVICIOS, COBERTURA, UBICACION, HORARIO, PAGOS, CONTACTO, REDES_SOCIALES, PLAN_AHORRO, CONVENCIONAL, TOMA_DE_USADOS), Ejemplos_Anuncios = 21 (mensaje_anuncio, respuesta_agente; 7 ejemplos), Consultas_Sin_Respuesta = 22 (consulta, nombre, canal, lead_id, fecha). Pendiente de la usuaria: fotos y fichas técnicas en Vehiculos_0km. Las Heras: por ahora sin sucursal propia en el CRM (la atiende Comodoro). El bot viejo sigue con su Baserow sin cambios.
- **Prompt:** tono de vendedora entusiasta con "Conversación de venta (corta)" (pedido de la usuaria).

## Estado al 10/10/2026 (n8n, cuenta botakar)

- **Flujo madre "bot V1" (publicado):** entrada completa con ramas Texto, Imagen (OpenAI Analyze Image), pdf (Extract From PDF, limpia caracteres de control) y Audio (OpenAI Transcribe, idioma es); las descripciones van a `bot_guardar_transcripcion`. AI Agent con **OpenAI** (Gemini daba 429), Postgres Chat Memory, Think (descripción suavizada) y Max Iterations 20.
- **05. Buscar_vehiculos_baserow (publicado V2):** Gatillo (modelo, consulta) → obtener_nuevos (Baserow 3/19, Return All, Always Output Data) → armar_respuesta (código en `bot/herramientas/05_armar_respuesta.js`): solo filas disponibles, promo solo dentro de fechas, "Onix" trae Onix y Onix Plus, sin precios, columna nueva **categorias** (Long text). La columna en Baserow se llama "Financiamiento" (con mayúscula); el código la lee igual. segmento/transmision/combustible están vacías.
- **Prompt:** tono neutro (no femenino), sin emojis ni exageraciones, arranque natural ("Te comento…"), primera respuesta = promoción del mes sin lista de versiones, mensaje corto al pedir info del auto, números técnicos solo si están en puntos_fuertes, asumir 0km.
- **Falta en el flujo madre:** herramientas Derivar_humano (08), info_general (10), optimizacion_constante (02) y registrar_leads (04); la salida (cortar [NM], guardar la respuesta con `bot_registrar_saliente`, esperas entre mensajes, Evaluador de Omisión). Seguimientos: la usuaria los quiere dentro del flujo. Después Meta y credenciales.
- **Pendiente de la usuaria en Baserow:** puntos_fuertes distintos por versión (y datos como autonomía), promociones con fechas, fotos y fichas, segmento/transmision/combustible, Spark baúl.

- **Decisión 13/10/2026 (avisos):** no se envían avisos a vendedores por WhatsApp (riesgo con Meta). Los avisos van solo como **notificaciones dentro del CRM**; el CRM todavía no tiene notificaciones: hay que armarlas. El bot nuevo **no usa** las plantillas del bot viejo (S1, S2, RG, RP1, RP2, IC1, IC2, alerta1, alerta2, lead_no_atendido): se crean plantillas nuevas. En el bot viejo no se toca nada. Todas las instrucciones de la usuaria son siempre para el bot nuevo.

## Próximos pasos (en orden)

1. Flujo madre en n8n, respetando su estructura. Cambios:
   - entrada del chat de prueba;
   - guardar los mensajes en el CRM con `bot_registrar_entrante`;
   - "¿Humano o no?" usa `leads.modo`;
   - Redis y la memoria con clave por canal + id;
   - el envío queda preparado para Meta.
2. Herramientas: 05 (solo 0km), 10, 02, 08 (con `bot_derivar`) y 04 (con `bot_actualizar_ficha`).
3. Workflow de los 2 seguimientos.
4. Envío a Meta, incluidos los mensajes que escriben los vendedores en el CRM (hoy quedan "pendiente").
5. Al final: credenciales, ejecutar la Parte 9 en Supabase, conectar el webhook de Meta y probar.

Errores del 05 viejo que se corrigen al rearmarlo: le pasaba el **precio** a la IA (contradice "sin precios"); la marca salía como objeto; si el modelo no existía en Baserow el flujo se cortaba sin respuesta (falta "Always Output Data"); la descripción de `consulta` contradecía al prompt (pedía 'detalle' sin confirmar versión). Usados y "update_dashboard_center" se quitan.

Errores del bot viejo que hay que evitar (detalle en la conversación original):
- clientes de IG/Messenger mezclados por usar el teléfono como identificador;
- deduplicación que no se usaba;
- "Seguimiento 2" con nodos desactivados;
- aviso_vendedor que leía `vendedor_respondio` en lugar de `hub_respuesta`;
- la marca guardada como una sola letra (`Marca[0]`);
- motivo de derivación inválido que dejaba al lead sin derivar;
- prompt con instrucciones contradictorias.

## Actualización: info_general (10) funcionando
- 10_armar_respuesta.js versión V3 publicada: UBICACION y HORARIO se devuelven siempre juntos; la clave coincide con o sin S final (la fila de Baserow se llama HORARIOS).
- Regla 17 del prompt ("Consultá en el momento") pegada en bot V1.
- Prueba OK: "¿qué horario tiene la sucursal de Esquel?" → dirección + horario, sin "ahora consulto".
- Pendiente: que la usuaria confirme que el horario coincide con Baserow y revisar la fila TOMA_DE_USADOS.

## Actualización: registrar_leads (04) y Mensajes
- Workflow 04. registrar_leads: Gatillo (lead_id, datos) → preparar_datos (04_preparar_datos.js) → actualizar_ficha (Postgres `bot_actualizar_ficha($1::bigint, $2::jsonb)`, On Error Continue) → armar_respuesta (04_armar_respuesta.js). Publicado V1, conectado al AI Agent como herramienta registrar_leads. Prompt con regla 18. Prueba OK: la ficha del CRM se completó.
- CRM (PR #6 y #7): Mensajes con pestañas Mías / Sin asignar / No leídos; datos del lead contraíbles.
- Siguiente: optimizacion_constante (02, Baserow tabla 22).

## Actualización 16/12: el bot V1 corre en el n8n propio (akar-n8n)
- Motivo: la prueba de n8n Cloud (botakar) llegó a 50/50 ejecuciones. El bot V1 de botakar quedó **apagado**.
- En akar-n8n.concesionariaakar.shop (n8n 2.8.3) están, encendidos: "V1 · bot V1", "V1 · 02. optimizacion_constante", "V1 · 04. registrar_leads", "V1 · 05. Buscar_vehiculos_baserow", "V1 · 08. Derivar_a_humano", "V1 · 10. info_general". "V1 · Herramienta Meta" apagado (se ejecuta a mano). Los 29 flujos del bot viejo no se tocaron.
- Copiados por la API con `bot/herramientas/migracion_n8n_viejo.py`; las herramientas del agente apuntan a las copias "V1 · ".
- Versiones de nodos bajadas a lo que entiende 2.8.3 (httpRequest 4.4, postgres 2.6, baserow 1, set 3.4, scheduleTrigger 1.3, executeWorkflowTrigger 1.1, chatTrigger 1.4, memoryPostgresChat 1.3, openAi 2.1). Se revisó en el código de cada nodo que en lo que usa el bot el comportamiento es el mismo.
- Credenciales, todas nuevas y solo del V1: "V1 · CRM prueba" (Postgres), "V1 · Supabase", "V1 · WhatsApp bot V1" (token permanente nuevo de "bot n8n"), "V1 · WhatsApp OAuth", "V1 · Baserow", "V1 · OpenAI". Se reasignan con `bot/herramientas/migracion_credenciales.py`.
- Se cambió la contraseña de la base de Supabase: la credencial "CRM prueba" de botakar ya no conecta.
- Probado desde el celular: responde. Se borraron las conversaciones de prueba.
- Pendiente: confirmar la Parte 19 (bandeja en vivo) en Supabase; enviar por WhatsApp los seguimientos y los mensajes de vendedores; nunca usar Execute en "V1 · bot V1" (borra el webhook de Meta; se arregla apagando y encendiendo).

## 16/12 · Borrar usuarios y correo de recuperación
- `supabase/migrations/20261216000000_parte20_borrar_usuarios.sql` (Parte 20): borrado definitivo de usuarios desde Gestión → Vendedores ("Eliminar definitivamente"). Decisión de la usuaria: lo que estaba a su nombre queda guardado **sin vendedor**; sus leads abiertos pasan a asignación manual; sus alertas, notificaciones, horarios y sucursales a cargo se borran con él. Las ventas sin vendedor no suman en el ranking (no hay a quién). Prueba: `supabase/tests/parte20_borrar_usuarios_test.sql` (13 OK en Postgres 16 local). **Pendiente de ejecutar en Supabase.**
- Login: si el correo de recuperación no sale, ahora se muestra el motivo (antes decía siempre "te enviamos un enlace").

## 17/12 · Bot V1 pasa al número real +54 9 280 503-7602
- Cuenta de WhatsApp "Akar Automotores" (WABA 2024088231900423), número con identificador 1449359114936680. La app Bot Akar V1 está suscripta a esa cuenta y el usuario del sistema "bot n8n" tiene acceso a ella. El bot viejo usa otro número (1114935751693664) y no se tocó.
- "V1 · bot V1" → nodo "Armar envíos": responde desde el número que recibió el mensaje (`metadata.phone_number_id` del WhatsApp Trigger), ya no desde el número de prueba fijo.
- "V1 · Herramienta Meta" apunta a la cuenta Akar Automotores (2024088231900423).

## 17/12 — Arreglos graves de la revisión del CRM (Parte 21)

- **Base (Parte 21, `supabase/migrations/20261217000000_parte21_arreglos_graves.sql`):**
  - `procesar_cola()` corre cada 5 minutos con pg_cron (`procesar-cola-leads`). Un lead sin sucursal o sector pasa a asignación manual en vez de frenar la cola.
  - Asignación: "Desconectado" no recibe; "Ocupado" recibe solo si no hay nadie "Activo". Al entrar al CRM el vendedor queda "Activo"; al salir, "Desconectado". Al pasar a Activo u Ocupado se procesa la cola en el momento.
  - `cambiar_etapa_lead()`: etapa y venta en una sola operación. El supervisor puede borrar la venta generada desde un lead de sus sucursales.
  - Envío de mensajes del vendedor: estado nuevo `enviando`, columna `envio_tomado_en`, `crm_tomar_envios()`, `numero_whatsapp()`. `bot_marcar_envio()` acepta `pendiente` o `enviando`.
  - Prueba: `supabase/tests/parte21_arreglos_graves_test.sql` (21 OK en local).
- **n8n:** workflow nuevo "V1 · Enviar mensajes del CRM" (`XW8a3Tf72mI2awhW`, copia en `bot/herramientas/crm_enviar_mensajes.json`). Lo dispara el CRM (webhook `bb156182-…`) y además revisa pendientes cada 5 minutos.
- **Meta:** hace falta la plantilla `seguimiento_akar` (Marketing, Español ARG), con el texto idéntico a `PLANTILLA_SEGUIMIENTO` del CRM.
- **CRM:** el chat solo deja texto libre dentro de las 24 h del último mensaje del cliente; si no, botón "Enviar plantilla". Contraseñas: el admin puede poner una nueva desde Gestión → Vendedores, y cada usuario cambia la suya en "Mi cuenta" (tocando su círculo arriba a la derecha).
