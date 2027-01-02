-- LV Intelligence — 0007: organização operacional, extras e ponto
-- Aditiva: mantém aal2, cadastro por convite e isolamento por organização.

alter table public.clients
  add column services text[] not null default array['posto_fixo']::text[],
  add constraint clients_services_check check (
    cardinality(services) between 1 and 6
    and services <@ array[
      'ronda', 'monitoramento', 'escolta',
      'posto_fixo', 'evento_extra', 'projeto_seguranca'
    ]::text[]
  );
create index clients_services_gin_idx on public.clients using gin (services);
drop trigger clients_audit on public.clients;
create trigger clients_audit
  after insert or update or delete on public.clients
  for each row execute function private.audit_row('organization_id','deleted_at','services');

alter table public.properties
  add column camera_integration_status text not null default 'not_configured'
    check (camera_integration_status in ('not_configured', 'ready')),
  add column ai_analysis_enabled boolean not null default false,
  add constraint properties_id_client_org_unique unique (id, client_id, organization_id);

create function private.current_worker_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select w.id
  from public.workers w
  where w.organization_id = (select private.user_org_id())
    and lower(w.email) = lower(coalesce((select auth.jwt()) ->> 'email', ''))
    and w.is_active
    and w.deleted_at is null
  limit 1
$$;
revoke all on function private.current_worker_id() from public, anon, authenticated;
grant execute on function private.current_worker_id() to authenticated;

create table public.property_workers (
  organization_id uuid not null references public.organizations (id) on delete restrict,
  property_id uuid not null,
  worker_id uuid not null,
  assigned_at timestamptz not null default now(),
  is_active boolean not null default true,
  updated_at timestamptz not null default now(),
  primary key (property_id, worker_id),
  foreign key (property_id, organization_id)
    references public.properties (id, organization_id) on delete restrict,
  foreign key (worker_id, organization_id)
    references public.workers (id, organization_id) on delete restrict
);
create index property_workers_worker_idx on public.property_workers (worker_id, organization_id);
create function private.worker_assigned_to_property(p_property_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.property_workers pw
    where pw.organization_id = (select private.user_org_id())
      and pw.property_id = p_property_id
      and pw.worker_id = (select private.current_worker_id())
      and pw.is_active
  )
$$;
revoke all on function private.worker_assigned_to_property(uuid) from public, anon;
grant execute on function private.worker_assigned_to_property(uuid) to authenticated;
create function private.property_has_service(p_property_id text, p_organization_id uuid, p_service text)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.properties p
    join public.clients c on c.id = p.client_id and c.organization_id = p.organization_id
    where p.id::text = p_property_id
      and p.organization_id = p_organization_id
      and p.organization_id = (select private.user_org_id())
      and p.deleted_at is null
      and c.deleted_at is null
      and c.services @> array[p_service]::text[]
  )
$$;
revoke all on function private.property_has_service(text, uuid, text) from public, anon;
grant execute on function private.property_has_service(text, uuid, text) to authenticated;
create function private.worker_assigned_to_client(p_client_id uuid, p_organization_id uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.properties p
    join public.property_workers pw
      on pw.property_id = p.id and pw.organization_id = p.organization_id
    where p.client_id = p_client_id
      and p.organization_id = p_organization_id
      and p.organization_id = (select private.user_org_id())
      and p.deleted_at is null
      and pw.worker_id = (select private.current_worker_id())
      and pw.is_active
  )
$$;
revoke all on function private.worker_assigned_to_client(uuid, uuid) from public, anon;
grant execute on function private.worker_assigned_to_client(uuid, uuid) to authenticated;
select private.apply_standard_triggers(
  'property_workers',
  array['organization_id','property_id','worker_id','is_active']
);
alter table public.property_workers enable row level security;
revoke all on table public.property_workers from public, anon, authenticated;
grant select, insert, update on table public.property_workers to authenticated;
create policy property_workers_select on public.property_workers
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (
      (select private.has_module('owner'))
      or (
        worker_id = (select private.current_worker_id())
        and is_active
      )
    )
  );
create policy property_workers_insert on public.property_workers
  for insert to authenticated
  with check (
    organization_id = (select private.user_org_id())
    and (select private.has_module('owner'))
  );
create policy property_workers_update on public.property_workers
  for update to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (select private.has_module('owner'))
  )
  with check (
    organization_id = (select private.user_org_id())
    and (select private.has_module('owner'))
  );

create table public.service_extras (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  client_id uuid not null,
  property_id uuid not null,
  service_date date not null,
  start_time time not null,
  end_time time not null,
  notes text,
  status text not null default 'agendado'
    check (status in ('agendado', 'concluido', 'cancelado')),
  created_by uuid not null references auth.users (id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  check (end_time > start_time),
  unique (id, organization_id),
  foreign key (client_id, organization_id)
    references public.clients (id, organization_id) on delete restrict,
  foreign key (property_id, client_id, organization_id)
    references public.properties (id, client_id, organization_id) on delete restrict,
  foreign key (property_id, organization_id)
    references public.properties (id, organization_id) on delete restrict
);
create index service_extras_schedule_idx
  on public.service_extras (organization_id, service_date, start_time)
  where deleted_at is null and status = 'agendado';
select private.apply_standard_triggers(
  'service_extras',
  array['organization_id','client_id','property_id','service_date','status','deleted_at']
);
alter table public.service_extras enable row level security;
revoke all on table public.service_extras from public, anon, authenticated;
grant select, insert, update on table public.service_extras to authenticated;
create table public.extra_assignments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  extra_id uuid not null,
  worker_id uuid not null,
  assigned_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (extra_id, worker_id),
  unique (id, organization_id),
  foreign key (extra_id, organization_id)
    references public.service_extras (id, organization_id) on delete restrict,
  foreign key (worker_id, organization_id)
    references public.workers (id, organization_id) on delete restrict
);
create index extra_assignments_worker_idx
  on public.extra_assignments (worker_id, organization_id);
select private.apply_standard_triggers(
  'extra_assignments',
  array['organization_id','extra_id','worker_id']
);
alter table public.extra_assignments enable row level security;
revoke all on table public.extra_assignments from public, anon, authenticated;
grant select, insert on table public.extra_assignments to authenticated;
create policy extra_assignments_select on public.extra_assignments
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (
      (select private.has_module('owner'))
      or (select private.has_module('central'))
      or worker_id = (select private.current_worker_id())
    )
  );
create policy extra_assignments_insert on public.extra_assignments
  for insert to authenticated
  with check (
    organization_id = (select private.user_org_id())
    and (select private.has_module('owner'))
  );
create table public.worker_notifications (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  worker_id uuid not null,
  extra_assignment_id uuid not null,
  message text not null default 'Você foi escalado para um evento/extra.',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  read_at timestamptz,
  unique (extra_assignment_id),
  foreign key (worker_id, organization_id)
    references public.workers (id, organization_id) on delete restrict,
  foreign key (extra_assignment_id, organization_id)
    references public.extra_assignments (id, organization_id) on delete restrict
);
select private.apply_standard_triggers(
  'worker_notifications',
  array['organization_id','worker_id','extra_assignment_id','read_at']
);
alter table public.worker_notifications enable row level security;
revoke all on table public.worker_notifications from public, anon, authenticated;
grant select on table public.worker_notifications to authenticated;
grant update (read_at) on table public.worker_notifications to authenticated;
create policy worker_notifications_select on public.worker_notifications
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (
      worker_id = (select private.current_worker_id())
      or (select private.has_module('owner'))
      or (select private.has_module('rh'))
    )
  );
create policy worker_notifications_update on public.worker_notifications
  for update to authenticated
  using (
    organization_id = (select private.user_org_id())
    and worker_id = (select private.current_worker_id())
  )
  with check (
    organization_id = (select private.user_org_id())
    and worker_id = (select private.current_worker_id())
  );

create function private.notify_extra_assignment() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.worker_notifications (organization_id, worker_id, extra_assignment_id)
  values (new.organization_id, new.worker_id, new.id);
  return new;
end
$$;
create trigger extra_assignment_notification
  after insert on public.extra_assignments
  for each row execute function private.notify_extra_assignment();
revoke all on function private.notify_extra_assignment() from public, anon, authenticated;

create policy service_extras_select on public.service_extras
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and deleted_at is null
    and (
      (select private.has_module('owner'))
      or (select private.has_module('central'))
      or exists (
        select 1
        from public.extra_assignments ea
        where ea.extra_id = service_extras.id
          and ea.organization_id = service_extras.organization_id
          and ea.worker_id = (select private.current_worker_id())
      )
    )
  );
create policy service_extras_insert on public.service_extras
  for insert to authenticated
  with check (
    organization_id = (select private.user_org_id())
    and (select private.has_module('owner'))
  );
create policy service_extras_update on public.service_extras
  for update to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (select private.has_module('owner'))
  )
  with check (
    organization_id = (select private.user_org_id())
    and (select private.has_module('owner'))
  );

create function public.schedule_service_extra(
  p_client_id uuid,
  p_property_id uuid,
  p_service_date date,
  p_start_time time,
  p_end_time time,
  p_notes text,
  p_worker_ids uuid[]
) returns uuid
language plpgsql security invoker set search_path = '' as $$
declare
  v_org_id uuid := (select private.user_org_id());
  v_extra_id uuid;
  v_worker_id uuid;
begin
  if v_org_id is null or not (select private.has_module('owner')) then
    raise exception 'Acesso não autorizado' using errcode = '42501';
  end if;
  if not exists (
    select 1
    from public.clients c
    join public.properties p
      on p.client_id = c.id and p.organization_id = c.organization_id
    where c.id = p_client_id
      and p.id = p_property_id
      and c.organization_id = v_org_id
      and c.deleted_at is null
      and p.deleted_at is null
      and c.services @> array['evento_extra']::text[]
  ) then
    raise exception 'Cliente, posto ou serviço inválido' using errcode = '23514';
  end if;
  if coalesce(cardinality(p_worker_ids), 0) = 0 then
    raise exception 'Selecione ao menos um funcionário' using errcode = '23514';
  end if;

  insert into public.service_extras (
    organization_id, client_id, property_id, service_date, start_time, end_time, notes, created_by
  ) values (
    v_org_id, p_client_id, p_property_id, p_service_date, p_start_time, p_end_time, p_notes, auth.uid()
  ) returning id into v_extra_id;

  for v_worker_id in
    select distinct worker_id from unnest(p_worker_ids) worker_id
  loop
    if not exists (
      select 1 from public.workers w
      where w.id = v_worker_id and w.organization_id = v_org_id
        and w.is_active and w.deleted_at is null
    ) then
      raise exception 'Funcionário indisponível' using errcode = '23503';
    end if;
    insert into public.extra_assignments (organization_id, extra_id, worker_id)
    values (v_org_id, v_extra_id, v_worker_id);
  end loop;

  return v_extra_id;
end
$$;
revoke all on function public.schedule_service_extra(uuid, uuid, date, time, time, text, uuid[])
  from public, anon;
grant execute on function public.schedule_service_extra(uuid, uuid, date, time, time, text, uuid[])
  to authenticated;

create table public.post_occurrences (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  property_id uuid not null,
  created_by uuid not null references auth.users (id) on delete restrict,
  title text not null check (length(btrim(title)) > 0),
  details text not null check (length(btrim(details)) > 0),
  occurred_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  foreign key (property_id, organization_id)
    references public.properties (id, organization_id) on delete restrict
);
create index post_occurrences_property_idx
  on public.post_occurrences (property_id, occurred_at desc)
  where deleted_at is null;
select private.apply_standard_triggers(
  'post_occurrences',
  array['organization_id','property_id','created_by','deleted_at']
);
alter table public.post_occurrences enable row level security;
revoke all on table public.post_occurrences from public, anon, authenticated;
grant select, insert on table public.post_occurrences to authenticated;
create policy post_occurrences_select on public.post_occurrences
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and deleted_at is null
    and (
      (select private.has_module('owner'))
      or (select private.has_module('central'))
      or (
        (select private.has_module('ronda'))
        and (select private.property_has_service(property_id::text, organization_id, 'ronda'))
      )
      or (select private.worker_assigned_to_property(property_id))
    )
  );
create policy post_occurrences_insert on public.post_occurrences
  for insert to authenticated
  with check (
    organization_id = (select private.user_org_id())
    and created_by = (select auth.uid())
    and (
      (select private.has_module('owner'))
      or (select private.has_module('central'))
      or (select private.worker_assigned_to_property(property_id))
    )
  );

create table public.attendance_entries (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  worker_id uuid not null,
  clock_in_at timestamptz not null default now(),
  clock_in_photo_path text not null,
  clock_in_latitude double precision,
  clock_in_longitude double precision,
  clock_out_at timestamptz,
  clock_out_photo_path text,
  clock_out_latitude double precision,
  clock_out_longitude double precision,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (worker_id, organization_id)
    references public.workers (id, organization_id) on delete restrict,
  check ((clock_in_latitude is null) = (clock_in_longitude is null)),
  check ((clock_out_latitude is null) = (clock_out_longitude is null)),
  check ((clock_out_at is null) = (clock_out_photo_path is null))
);
create unique index attendance_one_open_shift_per_worker
  on public.attendance_entries (worker_id)
  where clock_out_at is null;
create index attendance_worker_history_idx
  on public.attendance_entries (organization_id, worker_id, clock_in_at desc);
select private.apply_standard_triggers(
  'attendance_entries',
  array['organization_id','worker_id','clock_out_at']
);
alter table public.attendance_entries enable row level security;
revoke all on table public.attendance_entries from public, anon, authenticated;
grant select on table public.attendance_entries to authenticated;
create policy attendance_entries_select on public.attendance_entries
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (
      worker_id = (select private.current_worker_id())
      or (select private.has_module('owner'))
      or (select private.has_module('rh'))
    )
  );

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'attendance-proof',
  'attendance-proof',
  false,
  8388608,
  array['image/jpeg','image/png','image/webp']::text[]
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create policy attendance_proof_select on storage.objects
  for select to authenticated
  using (
    bucket_id = 'attendance-proof'
    and (storage.foldername(name))[1] = (select private.user_org_id())::text
    and (storage.foldername(name))[2] = 'attendance'
    and (
      (select private.has_module('owner'))
      or (select private.has_module('rh'))
      or (storage.foldername(name))[3] = (select private.current_worker_id())::text
    )
  );
create policy attendance_proof_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'attendance-proof'
    and (storage.foldername(name))[1] = (select private.user_org_id())::text
    and (storage.foldername(name))[2] = 'attendance'
    and (storage.foldername(name))[3] = (select private.current_worker_id())::text
  );

create function public.punch_worker(
  p_photo_path text,
  p_latitude double precision default null,
  p_longitude double precision default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_worker_id uuid := (select private.current_worker_id());
  v_org_id uuid := (select private.user_org_id());
  v_open_id uuid;
  v_prefix text;
  v_result public.attendance_entries;
begin
  if auth.uid() is null or v_worker_id is null or v_org_id is null then
    raise exception 'Acesso não autorizado' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = auth.uid()
      and p.organization_id = v_org_id
      and p.role = 'funcionario'
      and p.is_active
      and p.deleted_at is null
  ) then
    raise exception 'Somente funcionário ativo pode bater ponto' using errcode = '42501';
  end if;
  if p_latitude is distinct from null and (p_latitude < -90 or p_latitude > 90) then
    raise exception 'Localização inválida' using errcode = '22023';
  end if;
  if p_longitude is distinct from null and (p_longitude < -180 or p_longitude > 180) then
    raise exception 'Localização inválida' using errcode = '22023';
  end if;
  v_prefix := v_org_id::text || '/attendance/' || v_worker_id::text || '/';
  if p_photo_path is null or left(p_photo_path, length(v_prefix)) <> v_prefix then
    raise exception 'Comprovante inválido' using errcode = '22023';
  end if;
  if not exists (
    select 1 from storage.objects o
    where o.bucket_id = 'attendance-proof'
      and o.name = p_photo_path
      and o.owner_id = auth.uid()::text
  ) then
    raise exception 'Comprovante não encontrado' using errcode = '22023';
  end if;

  select id into v_open_id from public.attendance_entries
  where worker_id = v_worker_id and organization_id = v_org_id and clock_out_at is null
  for update;

  if v_open_id is null then
    insert into public.attendance_entries (
      organization_id, worker_id, clock_in_photo_path, clock_in_latitude, clock_in_longitude
    ) values (
      v_org_id, v_worker_id, p_photo_path, p_latitude, p_longitude
    ) returning * into v_result;
  else
    update public.attendance_entries
    set clock_out_at = now(),
        clock_out_photo_path = p_photo_path,
        clock_out_latitude = p_latitude,
        clock_out_longitude = p_longitude
    where id = v_open_id
    returning * into v_result;
  end if;
  return jsonb_build_object(
    'id', v_result.id,
    'clock_in_at', v_result.clock_in_at,
    'clock_out_at', v_result.clock_out_at
  );
end
$$;
revoke all on function public.punch_worker(text, double precision, double precision)
  from public, anon;
grant execute on function public.punch_worker(text, double precision, double precision)
  to authenticated;

drop policy if exists clients_select on public.clients;
drop policy if exists clients_insert on public.clients;
drop policy if exists clients_update on public.clients;
create policy clients_select on public.clients
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (
      (select private.has_module('owner'))
      or (select private.has_module('central'))
      or (
        (select private.has_module('ronda'))
        and services @> array['ronda']::text[]
      )
      or (
        (select private.has_module('funcionario'))
        and (select private.worker_assigned_to_client(id, organization_id))
      )
    )
  );
create policy clients_insert on public.clients
  for insert to authenticated
  with check (
    organization_id = (select private.user_org_id())
    and ((select private.has_module('owner')) or (select private.has_module('central')))
  );
create policy clients_update on public.clients
  for update to authenticated
  using (
    organization_id = (select private.user_org_id())
    and ((select private.has_module('owner')) or (select private.has_module('central')))
  )
  with check (
    organization_id = (select private.user_org_id())
    and ((select private.has_module('owner')) or (select private.has_module('central')))
  );

drop policy if exists properties_select on public.properties;
drop policy if exists properties_insert on public.properties;
drop policy if exists properties_update on public.properties;
create policy properties_select on public.properties
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (
      (select private.has_module('owner'))
      or (select private.has_module('central'))
      or (
        (select private.has_module('ronda'))
        and (select private.property_has_service(id::text, organization_id, 'ronda'))
      )
      or (select private.worker_assigned_to_property(id))
    )
  );
create policy properties_insert on public.properties
  for insert to authenticated
  with check (
    organization_id = (select private.user_org_id())
    and (
      (select private.has_module('owner'))
      or (select private.has_module('central'))
      or (
        (select private.has_module('ronda'))
        and (select private.property_has_service(id::text, organization_id, 'ronda'))
      )
    )
  );
create policy properties_update on public.properties
  for update to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (
      (select private.has_module('owner'))
      or (select private.has_module('central'))
      or (
        (select private.has_module('ronda'))
        and (select private.property_has_service(id::text, organization_id, 'ronda'))
      )
    )
  )
  with check (
    organization_id = (select private.user_org_id())
    and (
      (select private.has_module('owner'))
      or (select private.has_module('central'))
      or (
        (select private.has_module('ronda'))
        and (select private.property_has_service(id::text, organization_id, 'ronda'))
      )
    )
  );

create policy workers_owner_select on public.workers
  for select to authenticated
  using (
    organization_id = (select private.user_org_id())
    and (select private.has_module('owner'))
  );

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
      or ((storage.foldername(name))[2] = 'clients' and (select private.has_module('central')))
      or ((storage.foldername(name))[2] = 'properties' and (
        (select private.has_module('central'))
        or (
          (select private.has_module('ronda'))
          and (select private.property_has_service((storage.foldername(name))[3], (select private.user_org_id()), 'ronda'))
        )
        or (select private.worker_assigned_to_property((storage.foldername(name))[3]::uuid))
      ))
      or ((storage.foldername(name))[2] = 'attendance' and (
        (select private.has_module('owner'))
        or (select private.has_module('rh'))
        or (storage.foldername(name))[3] = (select private.current_worker_id())::text
      ))
    )
  );
create policy project_files_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'project-files'
    and (storage.foldername(name))[1] = (select private.user_org_id())::text
    and (
      (select private.has_module('owner'))
      or ((storage.foldername(name))[2] = 'clients' and (select private.has_module('central')))
      or ((storage.foldername(name))[2] = 'properties'
        and ((select private.has_module('central')) or (select private.has_module('ronda'))))
      or ((storage.foldername(name))[2] = 'attendance'
        and (storage.foldername(name))[3] = (select private.current_worker_id())::text)
    )
  );
create policy project_files_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'project-files'
    and (storage.foldername(name))[1] = (select private.user_org_id())::text
    and (select private.has_module('owner'))
  )
  with check (
    bucket_id = 'project-files'
    and (storage.foldername(name))[1] = (select private.user_org_id())::text
    and (select private.has_module('owner'))
  );

create or replace function public.dashboard_summary() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'clients', case when (select private.has_module('central'))
      then (select count(*) from public.clients where deleted_at is null) else 0 end,
    'properties', case when (select private.has_module('central')) or (select private.has_module('ronda'))
        or (select private.has_module('owner'))
      then (select count(*) from public.properties where deleted_at is null) else 0 end,
    'projects_total', case when (select private.has_module('owner'))
      then (select count(*) from public.projects where deleted_at is null) else 0 end,
    'projects_active', case when (select private.has_module('owner'))
      then (select count(*) from public.projects where deleted_at is null and status = 'em_andamento') else 0 end,
    'inspections', case when (select private.has_module('owner'))
      then (select count(*) from public.inspections where deleted_at is null) else 0 end,
    'files', case when (select private.has_module('owner'))
      then (select count(*) from public.files where deleted_at is null) else 0 end,
    'workers', case when (select private.has_module('rh')) or (select private.has_module('owner'))
      then (select count(*) from public.workers where deleted_at is null) else 0 end,
    'services', case when (select private.has_module('owner')) then (
      select coalesce(jsonb_object_agg(service, amount), '{}'::jsonb)
      from (
        select service, count(*) as amount
        from public.clients c cross join lateral unnest(c.services) service
        where c.deleted_at is null
        group by service
      ) counts
    ) else '{}'::jsonb end
  )
$$;

create function public.create_customer_with_services(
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
  p_characteristics text,
  p_services text[]
) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  v_client_id uuid;
  v_property_id uuid;
  v_allowed_services constant text[] := array[
    'ronda', 'monitoramento', 'escolta',
    'posto_fixo', 'evento_extra', 'projeto_seguranca'
  ];
begin
  if p_services is null or cardinality(p_services) < 1
     or cardinality(p_services) > 6 or not (p_services <@ v_allowed_services) then
    raise exception 'Selecione ao menos um serviço válido' using errcode = '23514';
  end if;
  insert into public.clients (
    organization_id, name, document, contact_name, email, phone, services
  ) values (
    p_organization_id, p_client_name, p_document, p_contact_name, p_email, p_phone, p_services
  )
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
revoke all on function public.create_customer_with_services(
  uuid, text, text, text, text, text, text, text, text, text, text, text[]
) from public, anon;
grant execute on function public.create_customer_with_services(
  uuid, text, text, text, text, text, text, text, text, text, text, text[]
) to authenticated;

alter default privileges for role postgres in schema public
  grant select, insert, update on tables to service_role;
