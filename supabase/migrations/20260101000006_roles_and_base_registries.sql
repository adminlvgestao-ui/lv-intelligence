-- LV Intelligence — 0006: papéis por módulo e cadastros-base
-- Aditiva: preserva organizações, perfis, dados e políticas de aal2.

drop index public.profiles_one_active_owner_per_org;
alter table public.profiles alter column role drop default;
alter table public.profiles alter column role type text using role::text;
alter table public.profiles alter column role set default 'funcionario';
create unique index profiles_one_active_owner_per_org
  on public.profiles (organization_id)
  where role = 'owner' and is_active and deleted_at is null;
alter table public.profiles
  add constraint profiles_role_check
  check (role in ('owner', 'central', 'ronda', 'financeiro', 'rh', 'funcionario'));

alter table public.properties add column characteristics text;
alter table public.properties add column photo_path text;

create table public.workers (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  full_name       text not null check (length(btrim(full_name)) > 0),
  email           text not null check (length(btrim(email)) > 0),
  phone           text,
  tax_id          text,
  employment_type text not null check (employment_type in ('clt', 'cnpj_mei')),
  job_title       text,
  is_active       boolean not null default true,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz,
  unique (id, organization_id)
);

create index workers_org_idx on public.workers (organization_id);
create index workers_email_org_idx on public.workers (organization_id, lower(email))
  where deleted_at is null;

select private.apply_standard_triggers('workers', array['organization_id','employment_type','is_active','deleted_at']);

revoke all on table public.workers from public, anon, authenticated;
grant select, insert, update on table public.workers to authenticated;

create or replace function private.user_org_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select p.organization_id
  from public.profiles p
  where p.id = (select auth.uid())
    and p.is_active
    and p.deleted_at is null
    and coalesce((select auth.jwt()) ->> 'aal', '') = 'aal2'
$$;

create function private.has_module(p_module text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = (select auth.uid())
      and p.is_active
      and p.deleted_at is null
      and coalesce((select auth.jwt()) ->> 'aal', '') = 'aal2'
      and (p.role = 'owner' or p.role = p_module)
  )
$$;
revoke all on function private.has_module(text) from public, anon, authenticated;
grant execute on function private.has_module(text) to authenticated;

create function public.admin_create_invited_worker(
  p_user_id uuid,
  p_organization_id uuid,
  p_email text,
  p_full_name text,
  p_role text,
  p_phone text,
  p_tax_id text,
  p_employment_type text,
  p_job_title text
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Acesso não autorizado' using errcode = '42501';
  end if;

  insert into public.profiles (id, organization_id, email, full_name, role, is_active)
  values (p_user_id, p_organization_id, lower(p_email), p_full_name, p_role, true);

  insert into public.workers (
    organization_id, full_name, email, phone, tax_id, employment_type, job_title
  ) values (
    p_organization_id, p_full_name, lower(p_email), p_phone, p_tax_id, p_employment_type, p_job_title
  );
end
$$;
revoke all on function public.admin_create_invited_worker(uuid, uuid, text, text, text, text, text, text, text)
  from public, anon, authenticated;
grant execute on function public.admin_create_invited_worker(uuid, uuid, text, text, text, text, text, text, text)
  to service_role;

create function public.create_customer_with_property(
  p_organization_id uuid,
  p_client_name text,
  p_document text,
  p_contact_name text,
  p_email text,
  p_phone text,
  p_property_name text,
  p_property_type text,
  p_city text,
  p_state text,
  p_characteristics text
) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  v_client_id uuid;
  v_property_id uuid;
begin
  insert into public.clients (organization_id, name, document, contact_name, email, phone)
  values (p_organization_id, p_client_name, p_document, p_contact_name, p_email, p_phone)
  returning id into v_client_id;

  insert into public.properties (
    organization_id, client_id, name, property_type, city, state, characteristics
  ) values (
    p_organization_id, v_client_id, p_property_name, p_property_type, p_city, p_state, p_characteristics
  )
  returning id into v_property_id;

  return jsonb_build_object('client_id', v_client_id, 'property_id', v_property_id);
end
$$;
revoke all on function public.create_customer_with_property(uuid, text, text, text, text, text, text, text, text, text, text)
  from public, anon;
grant execute on function public.create_customer_with_property(uuid, text, text, text, text, text, text, text, text, text, text)
  to authenticated;

drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (id = (select auth.uid()) or (select private.has_module('owner')))
  );

drop policy if exists clients_select on public.clients;
drop policy if exists clients_insert on public.clients;
drop policy if exists clients_update on public.clients;
create policy clients_select on public.clients
  for select to authenticated
  using (organization_id = (select private.user_org_id()) and (select private.has_module('central')));
create policy clients_insert on public.clients
  for insert to authenticated
  with check (organization_id = (select private.user_org_id()) and (select private.has_module('central')));
create policy clients_update on public.clients
  for update to authenticated
  using (organization_id = (select private.user_org_id()) and (select private.has_module('central')))
  with check (organization_id = (select private.user_org_id()) and (select private.has_module('central')));

drop policy if exists properties_select on public.properties;
drop policy if exists properties_insert on public.properties;
drop policy if exists properties_update on public.properties;
create policy properties_select on public.properties
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and ((select private.has_module('central')) or (select private.has_module('ronda')))
  );
create policy properties_insert on public.properties
  for insert to authenticated
  with check (
    organization_id = (select private.user_org_id())
    and ((select private.has_module('central')) or (select private.has_module('ronda')))
  );
create policy properties_update on public.properties
  for update to authenticated
  using (
    organization_id = (select private.user_org_id())
    and ((select private.has_module('central')) or (select private.has_module('ronda')))
  )
  with check (
    organization_id = (select private.user_org_id())
    and ((select private.has_module('central')) or (select private.has_module('ronda')))
  );

drop policy if exists projects_select on public.projects;
drop policy if exists projects_insert on public.projects;
drop policy if exists projects_update on public.projects;
create policy projects_select on public.projects
  for select to authenticated
  using (organization_id = (select private.user_org_id()) and (select private.has_module('owner')));
create policy projects_insert on public.projects
  for insert to authenticated
  with check (organization_id = (select private.user_org_id()) and (select private.has_module('owner')));
create policy projects_update on public.projects
  for update to authenticated
  using (organization_id = (select private.user_org_id()) and (select private.has_module('owner')))
  with check (organization_id = (select private.user_org_id()) and (select private.has_module('owner')));

drop policy if exists inspections_select on public.inspections;
drop policy if exists inspections_insert on public.inspections;
drop policy if exists inspections_update on public.inspections;
create policy inspections_select on public.inspections
  for select to authenticated
  using (organization_id = (select private.user_org_id()) and (select private.has_module('owner')));
create policy inspections_insert on public.inspections
  for insert to authenticated
  with check (organization_id = (select private.user_org_id()) and (select private.has_module('owner')));
create policy inspections_update on public.inspections
  for update to authenticated
  using (organization_id = (select private.user_org_id()) and (select private.has_module('owner')))
  with check (organization_id = (select private.user_org_id()) and (select private.has_module('owner')));

drop policy if exists files_select on public.files;
drop policy if exists files_insert on public.files;
drop policy if exists files_update on public.files;
create policy files_select on public.files
  for select to authenticated
  using (organization_id = (select private.user_org_id()) and (select private.has_module('owner')));
create policy files_insert on public.files
  for insert to authenticated
  with check (organization_id = (select private.user_org_id()) and (select private.has_module('owner')));
create policy files_update on public.files
  for update to authenticated
  using (organization_id = (select private.user_org_id()) and (select private.has_module('owner')))
  with check (organization_id = (select private.user_org_id()) and (select private.has_module('owner')));

drop policy if exists audit_log_select on public.audit_log;
create policy audit_log_select on public.audit_log
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (select private.has_module('owner'))
  );

alter table public.workers enable row level security;
create policy workers_select on public.workers
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (
      (select private.has_module('rh'))
      or (
        (select private.has_module('funcionario'))
        and lower(email) = lower((select auth.jwt()) ->> 'email')
      )
    )
  );
create policy workers_insert on public.workers
  for insert to authenticated
  with check (
    organization_id = (select private.user_org_id())
    and (select private.has_module('rh'))
  );
create policy workers_update on public.workers
  for update to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (select private.has_module('rh'))
  )
  with check (
    organization_id = (select private.user_org_id())
    and (select private.has_module('rh'))
  );

create or replace function public.dashboard_summary() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'clients', case when (select private.has_module('central'))
      then (select count(*) from public.clients where deleted_at is null) else 0 end,
    'properties', case when (select private.has_module('central')) or (select private.has_module('ronda'))
      then (select count(*) from public.properties where deleted_at is null) else 0 end,
    'projects_total', case when (select private.has_module('owner'))
      then (select count(*) from public.projects where deleted_at is null) else 0 end,
    'projects_active', case when (select private.has_module('owner'))
      then (select count(*) from public.projects where deleted_at is null and status = 'em_andamento') else 0 end,
    'inspections', case when (select private.has_module('owner'))
      then (select count(*) from public.inspections where deleted_at is null) else 0 end,
    'files', case when (select private.has_module('owner'))
      then (select count(*) from public.files where deleted_at is null) else 0 end,
    'workers', case when (select private.has_module('rh'))
      then (select count(*) from public.workers where deleted_at is null) else 0 end
  )
$$;

drop policy if exists project_files_select on storage.objects;
drop policy if exists project_files_insert on storage.objects;
drop policy if exists project_files_update on storage.objects;
create policy project_files_select on storage.objects
  for select to authenticated
  using (
    bucket_id = 'project-files'
    and (storage.foldername(name))[1] = (select private.user_org_id())::text
    and (
      (select private.has_module('owner'))
      or
      ((storage.foldername(name))[2] = 'clients' and (select private.has_module('central')))
      or
      ((storage.foldername(name))[2] = 'properties'
        and ((select private.has_module('central')) or (select private.has_module('ronda'))))
    )
  );
create policy project_files_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'project-files'
    and (storage.foldername(name))[1] = (select private.user_org_id())::text
    and (
      (select private.has_module('owner'))
      or
      ((storage.foldername(name))[2] = 'clients' and (select private.has_module('central')))
      or
      ((storage.foldername(name))[2] = 'properties'
        and ((select private.has_module('central')) or (select private.has_module('ronda'))))
    )
  );
create policy project_files_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'project-files'
    and (storage.foldername(name))[1] = (select private.user_org_id())::text
    and (
      (select private.has_module('owner'))
      or
      ((storage.foldername(name))[2] = 'clients' and (select private.has_module('central')))
      or
      ((storage.foldername(name))[2] = 'properties'
        and ((select private.has_module('central')) or (select private.has_module('ronda'))))
    )
  )
  with check (
    bucket_id = 'project-files'
    and (storage.foldername(name))[1] = (select private.user_org_id())::text
    and (
      ((storage.foldername(name))[2] = 'clients' and (select private.has_module('central')))
      or
      ((storage.foldername(name))[2] <> 'clients'
        and ((select private.has_module('central')) or (select private.has_module('ronda'))))
    )
  );
