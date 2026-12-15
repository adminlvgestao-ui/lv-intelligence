-- Testes do armazenamento privado e do resumo do painel (claims de JWT SIMULADOS).
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'a@teste.local');
insert into public.organizations (id, name) values
  ('11111111-1111-1111-1111-111111111111', 'Org A'),
  ('22222222-2222-2222-2222-222222222222', 'Org B');
insert into public.profiles (id, organization_id, email, role) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111', 'a@teste.local', 'owner');
insert into storage.objects (bucket_id, name) values
  ('project-files', '22222222-2222-2222-2222-222222222222/proj/b.jpg');

select is((select public from storage.buckets where id = 'project-files'), false, '1. bucket project-files é privado');

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated","aal":"aal2"}', true); end $$;
set local role authenticated;

select lives_ok($$insert into storage.objects (bucket_id, name) values ('project-files', '11111111-1111-1111-1111-111111111111/proj/a.jpg')$$, '2. A grava arquivo na pasta da própria organização');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('project-files', '22222222-2222-2222-2222-222222222222/proj/invasor.jpg')$$, '42501', null, '3. A não grava na pasta de B');
select is((select count(*)::int from storage.objects where bucket_id = 'project-files'), 1, '4. A enxerga somente os próprios arquivos');
select throws_ok($$update storage.objects set name = '22222222-2222-2222-2222-222222222222/proj/a.jpg' where name = '11111111-1111-1111-1111-111111111111/proj/a.jpg'$$, '42501', null, '5. A não move arquivo para a pasta de B');
-- A proteção nativa do Storage rejeita exclusão direta; arquivos devem ser removidos via Storage API.
select throws_ok($$delete from storage.objects where name = '11111111-1111-1111-1111-111111111111/proj/a.jpg'$$, '42501', null, '6. exclusão direta bloqueada pelo Storage');
select is((public.dashboard_summary() ->> 'clients')::int, 0, '7. dashboard_summary executa para o usuário autenticado com 2FA');
reset role;

select is((select count(*)::int from storage.objects where name = '11111111-1111-1111-1111-111111111111/proj/a.jpg'), 1, '8. arquivo de A não foi apagado');

set local role anon;
select is((select count(*)::int from storage.objects where bucket_id = 'project-files'), 0, '9. anon não enxerga arquivos');
select throws_ok($$select public.dashboard_summary()$$, '42501', null, '10. anon não executa dashboard_summary');
reset role;

select * from finish();
rollback;
