-- LV Intelligence — 0002: entidades centrais (estrutura inicial)
-- Clientes, empreendimentos, projetos, vistorias e arquivos. Migração ADITIVA.
-- As telas e regras de negócio destes módulos entram na Fase 2.

create table public.clients (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  name            text not null check (length(btrim(name)) > 0),
  document        text,
  contact_name    text,
  email           text,
  phone           text,
  notes           text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz,
  unique (id, organization_id)
);

create table public.properties (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  client_id       uuid not null,
  name            text not null check (length(btrim(name)) > 0),
  property_type   text not null check (property_type in ('condominio','industria','empresa','comercio','residencia','obra')),
  street          text,
  number          text,
  district        text,
  city            text,
  state           text,
  zip_code        text,
  notes           text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz,
  unique (id, organization_id),
  foreign key (organization_id) references public.organizations (id) on delete restrict,
  foreign key (client_id, organization_id) references public.clients (id, organization_id) on delete restrict
);

create table public.projects (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id     uuid not null,
  name            text not null check (length(btrim(name)) > 0),
  status          text not null default 'rascunho' check (status in ('rascunho','em_andamento','concluido','arquivado')),
  notes           text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz,
  unique (id, organization_id),
  foreign key (organization_id) references public.organizations (id) on delete restrict,
  foreign key (property_id, organization_id) references public.properties (id, organization_id) on delete restrict
);

create table public.inspections (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  project_id      uuid not null,
  inspected_at    timestamptz,
  status          text not null default 'rascunho' check (status in ('rascunho','em_andamento','concluida')),
  summary         text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz,
  foreign key (organization_id) references public.organizations (id) on delete restrict,
  foreign key (project_id, organization_id) references public.projects (id, organization_id) on delete restrict
);

create table public.files (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  project_id      uuid,
  storage_path    text not null unique,
  original_name   text not null,
  mime_type       text,
  size_bytes      bigint check (size_bytes is null or size_bytes >= 0),
  kind            text not null default 'outro' check (kind in ('foto','video','planta','documento','outro')),
  uploaded_by     uuid references auth.users (id) on delete restrict,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz,
  foreign key (organization_id) references public.organizations (id) on delete restrict,
  foreign key (project_id, organization_id) references public.projects (id, organization_id) on delete restrict
);

create index properties_client_idx  on public.properties (client_id);
create index projects_property_idx  on public.projects (property_id);
create index inspections_project_idx on public.inspections (project_id);
create index files_project_idx      on public.files (project_id);

-- Auditoria: apenas colunas NÃO pessoais (nomes, e-mails, telefones, documentos, endereços,
-- anotações e nomes/caminhos de arquivos NUNCA entram no histórico — só o nome da coluna alterada).
select private.apply_standard_triggers('clients',     array['organization_id','deleted_at']);
select private.apply_standard_triggers('properties',  array['organization_id','client_id','property_type','deleted_at']);
select private.apply_standard_triggers('projects',    array['organization_id','property_id','status','deleted_at']);
select private.apply_standard_triggers('inspections', array['organization_id','project_id','status','inspected_at','deleted_at']);
select private.apply_standard_triggers('files',       array['organization_id','project_id','kind','size_bytes','deleted_at']);

do $$
declare t text;
begin
  foreach t in array array['clients','properties','projects','inspections','files'] loop
    perform private.apply_org_rls(t);
  end loop;
end $$;

-- Resumo do painel: security invoker, portanto respeita RLS (só enxerga a própria organização).
create function public.dashboard_summary() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'clients',         (select count(*) from public.clients     where deleted_at is null),
    'properties',      (select count(*) from public.properties  where deleted_at is null),
    'projects_total',  (select count(*) from public.projects    where deleted_at is null),
    'projects_active', (select count(*) from public.projects    where deleted_at is null and status = 'em_andamento'),
    'inspections',     (select count(*) from public.inspections where deleted_at is null),
    'files',           (select count(*) from public.files       where deleted_at is null)
  )
$$;
revoke all on function public.dashboard_summary() from public, anon;
grant execute on function public.dashboard_summary() to authenticated;
