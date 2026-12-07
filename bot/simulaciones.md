# Simulación del bot: 85 casos revisados contra el prompt y las herramientas

Revisión hecha leyendo el prompt (`bot/prompt_flujo_madre.md`), las 5 descripciones de herramientas y sus campos `$fromAI`, y los códigos de la salida. Para cada caso: qué tiene que hacer el bot, qué instrucciones aplica y si alguna se contradice.

Referencias de problemas encontrados (detalle al final): **P1** a **P7**.

| # | Primer mensaje / situación | Herramientas esperadas | Respuesta esperada | Resultado |
|---|---|---|---|---|
| 1 | "Hola, quiero info" | Think, Buscar (stock, vacío) | Saludo [NM] beneficios del mes + qué busca | OK |
| 2 | "Hola, busco una camioneta" | Buscar (stock, vacío) | Saludo [NM] lista 2-3 pickups [NM] pregunta | OK |
| 3 | "Quiero un Onix" | Think, Buscar (stock, Onix) | Saludo [NM] Onix y Onix Plus con financiación | OK |
| 4 | "Info de la S10" | Buscar (stock, S10), registrar_leads | Saludo [NM] financiación + entrega pactada | OK |
| 5 | "¿Cuánto sale la Tracker?" como primer mensaje | Buscar, registrar_leads (precio) | Saludo [NM] respuesta de precio | **P1**: el Ejemplo 7 no tiene saludo |
| 6 | "¿Tienen plan de ahorro?" como primer mensaje | Buscar (stock, vacío) | Saludo [NM] lista de planes | **P1** y **P2**: el Ejemplo 6 no saluda y empieza con "Sí" |
| 7 | "Necesito hacer el service" como primer mensaje | ninguna todavía | Saludo [NM] una pregunta | **P1** y **P3**: el Ejemplo 10 no saluda y hace dos preguntas |
| 8 | "¿Tienen algún Nissan?" como primer mensaje | ninguna | Saludo [NM] solo Chevrolet en 0km + usados | **P1**: el Ejemplo 9 no saluda |
| 9 | "Lo voy a pensar" (mitad de charla) | ninguna | Recordar beneficio + asesor sin compromiso | OK |
| 10 | "La WT 4x4" (mitad de charla) | Buscar, registrar_leads | Financiación de esa versión | OK |
| 11 | "El plan" | Buscar si hace falta, registrar_leads | Beneficio del plan + ¿entrega usado? | OK |
| 12 | "No" (no entrega usado) | registrar_leads | ¿Desde qué ciudad? | OK |
| 13 | "Esquel" | registrar_leads | Ofrece asesor (Paso 4) | OK (probado) |
| 14 | "Sí" al asesor | ninguna | Pide el nombre | OK |
| 15 | "Juan" | registrar_leads, Derivar_humano | "¡Perfecto, Juan!" + instrucción | OK |
| 16 | Pide asesor de entrada, sin datos | ninguna | Saludo [NM] pide nombre | OK |
| 17 | Pide asesor con nombre y ciudad | registrar_leads, Derivar_humano | Saludo [NM] cierre | OK |
| 18 | Cliente enojado, primer mensaje | ninguna | Saludo [NM] disculpas + nombre | OK |
| 19 | Cliente enojado con nombre y ciudad | Derivar_humano (problema) | Disculpas + cierre | OK |
| 20 | "No me escriban más" | Derivar_humano (no_contactar) | Cierre breve | **P4**: el Paso 5 obliga a pedir nombre y localidad antes de derivar |
| 21 | "Me equivoqué de número" | Derivar_humano (no_contactar) | Cierre breve | **P4** |
| 22 | "¿Horario de Esquel?" | info_general (HORARIO) | Saludo [NM] dirección + horario | OK (probado) |
| 23 | "¿Dónde están en Trelew?" | info_general (UBICACION) | Saludo [NM] dirección + horario | OK |
| 24 | "¿Atienden sábados?" | info_general (HORARIO) | Saludo [NM] horario | OK |
| 25 | "¿Toman usados?" | info_general (TOMA_DE_USADOS) | Respuesta según Baserow | OK (probado) |
| 26 | "¿Cómo es el plan de ahorro?" | info_general (PLAN_AHORRO) | Explicación general | OK |
| 27 | "¿Aceptan tarjeta?" | info_general (PAGOS) | Formas de pago generales | OK |
| 28 | "¿Tienen convenio con mutuales?" | optimizacion_constante | Saludo [NM] ofrece asesor | **P5**: la descripción de la herramienta decía "después" (ya corregida, falta pegarla) |
| 29 | "¿Hacen polarizado?" | ninguna | Saludo [NM] pide nombre y ciudad, deriva a postventa | OK |
| 30 | "¿Pagan en dólares?" | ninguna | Ofrece derivar | OK |
| 31 | "¿Cuánto me dan por mi Gol 2015?" | ninguna | No tasa, ofrece asesor | OK |
| 32 | "Tengo 10 millones, ¿qué me alcanza?" | ninguna | Ofrece asesor (no hay precios) | **P6**: el Caso B pide "presupuesto aproximado", que el bot no puede usar |
| 33 | "Busco algo económico" | Buscar (stock, vacío) | Lista por categorías | OK |
| 34 | "Quiero algo familiar" | Buscar (stock, vacío) | Lista por categorías | OK |
| 35 | "Busco auto usado" | ninguna | Qué busca → nombre → deriva usados | OK |
| 36 | "¿Tienen Corolla usado?" | ninguna | Nombre y ciudad → deriva usados | OK |
| 37 | "Repuestos para Ford" | ninguna | Solo Chevrolet + ¿algo más? | OK |
| 38 | "Repuestos para mi Onix" | ninguna | Nombre y ciudad → deriva repuestos | OK |
| 39 | "Escribo desde Córdoba" | registrar_leads | Dónde estamos + ¿sigue con asesor? | OK |
| 40 | "Captiva híbrida" | Buscar (stock, Captiva PHEV) | Una versión: no pregunta versiones | OK |
| 41 | "Info de la Captiva" (una versión) | Buscar (stock) | Info del auto con puntos fuertes | **P7**: el campo consulta de Buscar dice "detalle" para info del auto |
| 42 | "Mandame fotos de la Tracker" | Buscar (detalle) | Solo la URL de la imagen | OK |
| 43 | "Pasame la ficha técnica" | Buscar (detalle) | Solo la URL de la ficha | OK |
| 44 | "Quiero ver el link" | Buscar (detalle) | Solo la URL de la web | OK |
| 45 | "¿Qué versiones tiene el Onix?" | Buscar (stock) | Lista de versiones + ¿cuál? | OK |
| 46 | Modelo que no existe ("Cruze") | Buscar, Think | No está + modelos parecidos | OK |
| 47 | "¿Tiene tasa 0 el plan?" | Buscar | Tasa 0% es de convencional + 2 opciones | OK |
| 48 | "Cuotas sin interés de la Spin" | Buscar | Venta convencional directo | OK |
| 49 | Segunda pregunta de precio | registrar_leads | Ofrece asesor, no da precio | OK |
| 50 | "¿Más o menos cuánto?" | registrar_leads | Cuenta como segunda vez | OK |
| 51 | "¿Es caro?" | registrar_leads | Cuenta como segunda vez | OK |
| 52 | Precio por primera vez, otro día (CRM con 1) | registrar_leads | Ya cuenta como segunda vez | OK |
| 53 | "¿Cuánto es la cuota?" | ninguna | "Las cuotas dependen del valor…" | OK |
| 54 | "¿Cuándo me la entregan?" | ninguna | Entrega pactada desde cuota 2 | OK |
| 55 | Responde "sí" a pregunta de dos opciones | Buscar si hace falta | Cuenta financiación y avanza | OK |
| 56 | Ya eligió versión y pregunta otra cosa | según el caso | No vuelve a ofrecer versiones | OK |
| 57 | Mensaje desde anuncio (coincide con ejemplo) | Buscar | Responde sobre ese modelo | OK |
| 58 | Audio con consulta de S10 | Buscar, registrar_leads | Igual que texto | OK (probado) |
| 59 | Imagen de un auto sin modelo | ninguna | Pide confirmar el modelo | OK |
| 60 | PDF de comprobante | ninguna | Responde sobre el comprobante o deriva | OK (probado) |
| 61 | "¿Qué autos nuevos hay?" | Buscar (stock, vacío) | Modelos + web | OK |
| 62 | Tema ajeno (fútbol) | ninguna | Solo temas de AKAR | OK |
| 63 | Tema ajeno repetido | Derivar_humano | Deriva | OK |
| 64 | "Hola" solo | ninguna | Saludo [NM] ¿en qué te ayudo? | OK |
| 65 | Da nombre sin que se lo pidan | registrar_leads | Sigue la charla | OK |
| 66 | Da localidad sin que se la pidan | registrar_leads | No vuelve a preguntarla | OK |
| 67 | Datos ya en el CRM de otra charla | ninguna | No los vuelve a preguntar | OK |
| 68 | Pide asesor sin decir vehículo | registrar_leads, Derivar_humano | Pide nombre/ciudad y deriva | OK |
| 69 | Derivación fuera de horario | Derivar_humano | Sigue la instrucción de la herramienta | OK |
| 70 | Derivación con error | Derivar_humano | No promete contacto, da canales | OK |
| 71 | Buscar_vehiculos falla | Buscar | No confirma nada, asesor lo confirma | OK |
| 72 | info_general falla | info_general | No responde de memoria | OK |
| 73 | registrar_leads falla | registrar_leads | Sigue la charla sin mencionarlo | OK |
| 74 | optimizacion_constante falla | optimizacion_constante | Ofrece asesor igual | OK |
| 75 | Acepta asesor después de fuera de alcance | Derivar_humano | Pide nombre/ciudad y deriva | OK |
| 76 | No acepta asesor después de fuera de alcance | ninguna | Sigue ayudando | OK |
| 77 | Lista de 3 modelos | Buscar | Lista en renglones + pregunta aparte | OK (probado) |
| 78 | Respuesta con URL | Buscar (detalle) | URL sola en su mensaje | OK |
| 79 | Pregunta dos cosas a la vez | según el caso | Responde ambas, una sola pregunta | OK |
| 80 | "¿Tienen Onix Plus en stock?" | Buscar (stock) | Solo lo que devuelve la herramienta | OK |
| 81 | Promo vencida en Baserow | Buscar | No la menciona (el código la filtra) | OK |
| 82 | Modelo no disponible en Baserow | Buscar | No lo ofrece (el código lo filtra) | OK |
| 83 | Postventa con modelo y km | ninguna | Pide nombre/ciudad y deriva | OK |
| 84 | Ya derivado, vuelve a escribir | ninguna (modo humano) | El bot no responde | OK |
| 85 | Pide asesor con "humano" o "persona" | según datos | Deriva sin diagnóstico | OK |

## Problemas encontrados

- **P1. Ejemplos sin saludo.** Los ejemplos 4, 6, 7, 8, 9 y 10 empiezan sin saludo. Algunos (6, 7, 9, 10) son mensajes que pueden ser el primero de la conversación, así que le enseñan al bot a no saludar. Arreglo: aclarar que esos ejemplos son de mitad de conversación y que, si son el primer mensaje, va el saludo antes.
- **P2. Ejemplo 6 empieza con "Sí".** La PERSONALIDAD prohíbe empezar con "¡Sí!".
- **P3. Ejemplo 10 hace dos preguntas** ("¿Qué modelo es y cuántos kilómetros tiene?"). La regla 7 dice una sola pregunta por mensaje.
- **P4. No contactar.** El Paso 5 dice que para derivar siempre hacen falta nombre y localidad, pero a alguien que no quiere que le escriban no hay que pedirle datos. Arreglo: excepción para el motivo "no_contactar".
- **P5. Descripción de optimizacion_constante.** Decía "después de ofrecer". Ya está el texto corregido.
- **P6. Presupuesto.** El Caso B pregunta "¿Tenés pensado un presupuesto aproximado?", pero la regla 13 dice que el bot no puede usarlo (no tiene precios), y la venta dice que no haga preguntas que no ayudan. Arreglo: sacar esa pregunta.
- **P7. Campo consulta de Buscar_vehiculos_baserow.** Dice "detalle" para "información del auto", y el prompt dice "stock". Arreglo: alinear el texto del campo con el prompt.

## Estado
P1, P2, P3, P4 y P6 corregidos en el prompt. P5 y P7 corregidos en los textos de las herramientas (se pegan en n8n). En la revisión de las correcciones también se agregó "de a una pregunta por mensaje" al Flujo Otros Servicios.
