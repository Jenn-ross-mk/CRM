-- =============================================================
-- Parte 16b — Revisar cada 5 minutos los leads no atendidos
-- =============================================================
-- Usa pg_cron, el programador de tareas que trae Supabase (no gasta ejecuciones de n8n).
-- Se puede volver a ejecutar sin problema: reemplaza la tarea si ya existe.
--
-- Resultado esperado: una fila con un número (el id de la tarea).

create extension if not exists pg_cron with schema pg_catalog;

select cron.schedule('alertar-leads-no-atendidos', '*/5 * * * *', 'select public.alertar_leads_no_atendidos()');
