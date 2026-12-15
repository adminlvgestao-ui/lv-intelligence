-- LV Intelligence — 0001: fundação
-- Organização, perfis, auditoria imutável e helpers de segurança.
-- Migração ADITIVA: não apaga nem altera dados existentes.

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create type public.app_role as enum ('owner');

-- ---------------------------------------------------------------------------
-- Funções utilitárias (schema private: nunca expostas pela API)
-- ---------------------------------------------------------------------------
create function private.set_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- Impede exclusão física (preservação de dados). Usar exclusão lógica (deleted_at).
create function private.prevent_hard_delete() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'Exclusão física proibida em %. Use exclusão lógica (deleted_at).', tg_table_name
    using errcode = 'P0001';
end $$;

-- Bloqueia qualquer alteração/exclusão do histórico de auditoria.
create function private.block_audit_mutation() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'audit_log é imutável: operação % não permitida.', tg_op
    using errcode = 'P0001';
end $$;

-- ---------------------------------------------------------------------------
-- Organização e perfis
-- ---------------------------------------------------------------------------
create table public.organizations (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (length(btrim(name)) > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table public.profiles (
  id              uuid primary key references auth.users (id) on delete restrict,
  organization_id uuid not null references public.organizations (id) on delete restrict,
  email           text not null check (length(btrim(email)) > 0),
  full_name       text,
  role            public.app_role not null default 'owner',
  is_active       boolean not null default true,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz
);
create unique index profiles_email_key on public.profiles (lower(email)) where deleted_at is null;
create index profiles_org_idx on public.profiles (organization_id);

-- ---------------------------------------------------------------------------
-- Helper central de autorização.
-- Devolve a organização do usuário SOMENTE se: perfil ativo, papel owner e sessão com 2FA (aal2).
-- Qualquer outra situação devolve NULL, e NULL nunca satisfaz as políticas RLS.
-- ---------------------------------------------------------------------------
create function private.user_org_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select p.organization_id
  from public.profiles p
  where p.id = (select auth.uid())
    and p.is_active
    and p.deleted_at is null
    and p.role = 'owner'
    and coalesce((select auth.jwt()) ->> 'aal', '') = 'aal2'
$$;
revoke all on function private.user_org_id() from public, anon;
grant execute on function private.user_org_id() to authenticated;

-- ---------------------------------------------------------------------------
-- Auditoria
-- ---------------------------------------------------------------------------
create table public.audit_log (
  id              bigint generated always as identity primary key,
  occurred_at     timestamptz not null default now(),
  organization_id uuid,
  actor_id        uuid,
  actor_role      text,
  action          text not null,
  table_name      text,
  record_id       text,
  old_data        jsonb,
  new_data        jsonb,           -- somente colunas NÃO pessoais autorizadas por gatilho (minimização/LGPD)
  changed_fields  text[],          -- nomes das colunas alteradas (sem valores)
  metadata        jsonb not null default '{}'::jsonb
);
create index audit_log_org_time_idx on public.audit_log (organization_id, occurred_at desc);
create index audit_log_table_record_idx on public.audit_log (table_name, record_id);

create trigger audit_log_no_update_delete
  before update or delete on public.audit_log
  for each row execute function private.block_audit_mutation();
create trigger audit_log_no_truncate
  before truncate on public.audit_log
  for each statement execute function private.block_audit_mutation();

-- Auditoria com MINIMIZAÇÃO DE DADOS (LGPD, art. 6º, III):
--  * NÃO grava a linha inteira. Grava apenas as colunas listadas nos argumentos do gatilho
--    (identificadores, status, tipo, papel, datas — nunca nome, e-mail, telefone, documento,
--    endereço, anotações ou nomes/caminhos de arquivos).
--  * Para as demais colunas registra só o NOME da coluna alterada (changed_fields), sem valores.
create function private.audit_row() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_old_full jsonb;
  v_new_full jsonb;
  v_old      jsonb;
  v_new      jsonb;
  v_changed  text[];
  v_org      uuid;
  v_id       text;
  v_claims   jsonb;
begin
  if tg_op in ('UPDATE', 'DELETE') then v_old_full := to_jsonb(old); end if;
  if tg_op in ('INSERT', 'UPDATE') then v_new_full := to_jsonb(new); end if;

  if tg_op = 'UPDATE' then
    select array_agg(n.key order by n.key) into v_changed
    from jsonb_each(v_new_full) n
    where n.key <> 'updated_at' and n.value is distinct from (v_old_full -> n.key);
    if v_changed is null then
      return null;  -- só updated_at mudou
    end if;
  end if;

  if v_old_full is not null then
    select coalesce(jsonb_object_agg(o.key, o.value), '{}'::jsonb) into v_old
    from jsonb_each(v_old_full) o where o.key = any (tg_argv);
  end if;
  if v_new_full is not null then
    select coalesce(jsonb_object_agg(n.key, n.value), '{}'::jsonb) into v_new
    from jsonb_each(v_new_full) n where n.key = any (tg_argv);
  end if;

  if tg_table_name = 'organizations' then
    v_org := coalesce(v_new_full ->> 'id', v_old_full ->> 'id')::uuid;
  else
    v_org := coalesce(v_new_full ->> 'organization_id', v_old_full ->> 'organization_id')::uuid;
  end if;
  v_id := coalesce(v_new_full ->> 'id', v_old_full ->> 'id');
  v_claims := nullif(current_setting('request.jwt.claims', true), '')::jsonb;

  insert into public.audit_log (organization_id, actor_id, actor_role, action, table_name, record_id, old_data, new_data, changed_fields)
  values (v_org, (select auth.uid()), coalesce(v_claims ->> 'role', current_user), lower(tg_op), tg_table_name, v_id, v_old, v_new, v_changed);

  return null;
end $$;

-- ---------------------------------------------------------------------------
-- Funções de aplicação padronizada (usadas aqui e nas migrações seguintes)
-- ---------------------------------------------------------------------------
create function private.apply_standard_triggers(p_table text, p_audit_columns text[]) returns void
language plpgsql set search_path = '' as $$
declare
  v_args text := coalesce((select string_agg(quote_literal(c), ', ') from unnest(p_audit_columns) c), '');
begin
  execute format('create trigger %I before update on public.%I for each row execute function private.set_updated_at()', p_table || '_set_updated_at', p_table);
  execute format('create trigger %I after insert or update or delete on public.%I for each row execute function private.audit_row(%s)', p_table || '_audit', p_table, v_args);
  execute format('create trigger %I before delete on public.%I for each row execute function private.prevent_hard_delete()', p_table || '_no_delete', p_table);
  execute format('create trigger %I before truncate on public.%I for each statement execute function private.prevent_hard_delete()', p_table || '_no_truncate', p_table);
end $$;

create function private.apply_org_rls(p_table text) returns void
language plpgsql set search_path = '' as $$
begin
  execute format('alter table public.%I enable row level security', p_table);
  execute format('revoke all on table public.%I from anon, authenticated', p_table);
  execute format('grant select, insert, update on table public.%I to authenticated', p_table);
  execute format('create policy %I on public.%I for select to authenticated using (organization_id = (select private.user_org_id()))', p_table || '_select', p_table);
  execute format('create policy %I on public.%I for insert to authenticated with check (organization_id = (select private.user_org_id()))', p_table || '_insert', p_table);
  execute format('create policy %I on public.%I for update to authenticated using (organization_id = (select private.user_org_id())) with check (organization_id = (select private.user_org_id()))', p_table || '_update', p_table);
end $$;

revoke all on function private.set_updated_at(), private.prevent_hard_delete(), private.block_audit_mutation(),
  private.audit_row(), private.apply_standard_triggers(text, text[]), private.apply_org_rls(text) from public, anon, authenticated;

select private.apply_standard_triggers('organizations', array['deleted_at']);
select private.apply_standard_triggers('profiles', array['organization_id','role','is_active','deleted_at']);

-- ---------------------------------------------------------------------------
-- RLS e permissões
-- ---------------------------------------------------------------------------
alter table public.organizations enable row level security;
revoke all on table public.organizations from anon, authenticated;
grant select on table public.organizations to authenticated;
create policy organizations_select on public.organizations
  for select to authenticated using (id = (select private.user_org_id()));

alter table public.profiles enable row level security;
revoke all on table public.profiles from anon, authenticated;
grant select on table public.profiles to authenticated;
grant update (full_name) on table public.profiles to authenticated;  -- papel, e-mail e org não são editáveis pelo usuário
create policy profiles_select on public.profiles
  for select to authenticated using (organization_id = (select private.user_org_id()));
create policy profiles_update_self on public.profiles
  for update to authenticated
  using (id = (select auth.uid()) and organization_id = (select private.user_org_id()))
  with check (id = (select auth.uid()) and organization_id = (select private.user_org_id()));

alter table public.audit_log enable row level security;
revoke all on table public.audit_log from anon, authenticated;
grant select on table public.audit_log to authenticated;  -- sem INSERT/UPDATE/DELETE: só triggers gravam
create policy audit_log_select on public.audit_log
  for select to authenticated using (organization_id = (select private.user_org_id()));
