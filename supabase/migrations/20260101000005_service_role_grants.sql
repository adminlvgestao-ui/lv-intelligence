-- LV Intelligence — 0005: permissões explícitas da service_role
-- A chave secreta é exclusiva do servidor/terminal administrativo e ignora RLS,
-- mas ainda precisa de privilégios SQL nas tabelas. Não concede acesso a anon
-- nem amplia o acesso de authenticated. Sem DELETE: exclusão é lógica.
-- Migração ADITIVA: não apaga nem altera dados existentes.

grant usage on schema public to service_role;

grant select, insert, update on table
  public.organizations,
  public.profiles,
  public.clients,
  public.properties,
  public.projects,
  public.inspections,
  public.files
to service_role;

-- Auditoria continua imutável: leitura administrativa, sem escrita direta.
grant select on table public.audit_log to service_role;

-- Tabelas futuras criadas pelo papel postgres recebem o mesmo padrão mínimo.
alter default privileges for role postgres in schema public
  grant select, insert, update on tables to service_role;
alter default privileges for role postgres in schema public
  grant usage, select on sequences to service_role;
