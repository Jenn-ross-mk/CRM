-- Pruebas de la Parte 17 (saludo). Corren dentro de una transacción y al final se deshace todo.
begin;
create function pg_temp.ok(cond boolean, msg text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FALLA: %', msg; end if; raise notice 'OK  %', msg; end $$;

create temp table r as select bot_registrar_entrante('whatsapp', 'p17', 'Ana', null, 'texto', 'Hola', null, 'p17.1', true) as v;
select pg_temp.ok((v->>'bot_ya_respondio')::boolean = false, 'cliente nuevo: el bot todavía no respondió (va el saludo)') from r;
select bot_registrar_saliente((v->>'lead_id')::bigint, 'texto', 'Respuesta', null, null) from r;
select pg_temp.ok((bot_registrar_entrante('whatsapp', 'p17', 'Ana', null, 'texto', 'Otra', null, 'p17.2', true)->>'bot_ya_respondio')::boolean,
  'segundo mensaje: el bot ya respondió (sin saludo)');
rollback;
