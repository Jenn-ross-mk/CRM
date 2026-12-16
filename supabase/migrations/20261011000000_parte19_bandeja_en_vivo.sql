-- Parte 19: la bandeja del CRM se actualiza en vivo.
-- Supabase Realtime avisa al navegador cuando cambian mensajes o leads (cada usuario recibe solo
-- los de los leads que puede ver, por las mismas reglas de seguridad de las tablas).
do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'mensajes') then
    alter publication supabase_realtime add table public.mensajes;
  end if;
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'leads') then
    alter publication supabase_realtime add table public.leads;
  end if;
end $$;
