-- LV Intelligence — 0003: armazenamento privado de arquivos
-- Bucket privado; caminho obrigatório: <organization_id>/<projeto>/<arquivo>.
-- Sem política de DELETE: usuários não apagam arquivos (preservação de dados).

insert into storage.buckets (id, name, public)
values ('project-files', 'project-files', false)
on conflict (id) do nothing;

create policy project_files_select on storage.objects
  for select to authenticated
  using (bucket_id = 'project-files' and (storage.foldername(name))[1] = (select private.user_org_id())::text);

create policy project_files_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'project-files' and (storage.foldername(name))[1] = (select private.user_org_id())::text);

create policy project_files_update on storage.objects
  for update to authenticated
  using (bucket_id = 'project-files' and (storage.foldername(name))[1] = (select private.user_org_id())::text)
  with check (bucket_id = 'project-files' and (storage.foldername(name))[1] = (select private.user_org_id())::text);
