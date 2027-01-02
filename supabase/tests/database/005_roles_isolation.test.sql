-- Acesso por papel/módulo, aal2 e isolamento entre organizações.
begin;
create extension if not exists pgtap with schema extensions;
select plan(41);

insert into auth.users (id, email) values
  ('a4000000-0000-0000-0000-000000000001', 'owner.a@test.local'),
  ('a4000000-0000-0000-0000-000000000002', 'central.a@test.local'),
  ('a4000000-0000-0000-0000-000000000003', 'ronda.a@test.local'),
  ('a4000000-0000-0000-0000-000000000004', 'finance.a@test.local'),
  ('a4000000-0000-0000-0000-000000000005', 'rh.a@test.local'),
  ('a4000000-0000-0000-0000-000000000006', 'employee.a@test.local'),
  ('a4000000-0000-0000-0000-000000000007', 'owner.b@test.local'),
  ('a4000000-0000-0000-0000-000000000008', 'invited.ronda@test.local');
insert into public.organizations (id, name) values
  ('b4000000-0000-0000-0000-000000000001', 'Empresa A'),
  ('b4000000-0000-0000-0000-000000000002', 'Empresa B');
insert into public.profiles (id, organization_id, email, role) values
  ('a4000000-0000-0000-0000-000000000001', 'b4000000-0000-0000-0000-000000000001', 'owner.a@test.local', 'owner'),
  ('a4000000-0000-0000-0000-000000000002', 'b4000000-0000-0000-0000-000000000001', 'central.a@test.local', 'central'),
  ('a4000000-0000-0000-0000-000000000003', 'b4000000-0000-0000-0000-000000000001', 'ronda.a@test.local', 'ronda'),
  ('a4000000-0000-0000-0000-000000000004', 'b4000000-0000-0000-0000-000000000001', 'finance.a@test.local', 'financeiro'),
  ('a4000000-0000-0000-0000-000000000005', 'b4000000-0000-0000-0000-000000000001', 'rh.a@test.local', 'rh'),
  ('a4000000-0000-0000-0000-000000000006', 'b4000000-0000-0000-0000-000000000001', 'employee.a@test.local', 'funcionario'),
  ('a4000000-0000-0000-0000-000000000007', 'b4000000-0000-0000-0000-000000000002', 'owner.b@test.local', 'owner');
insert into public.clients (id, organization_id, name) values
  ('c4000000-0000-0000-0000-000000000001', 'b4000000-0000-0000-0000-000000000001', 'Cliente A'),
  ('c4000000-0000-0000-0000-000000000002', 'b4000000-0000-0000-0000-000000000002', 'Cliente B');
insert into public.properties (id, organization_id, client_id, name, property_type) values
  ('d4000000-0000-0000-0000-000000000001', 'b4000000-0000-0000-0000-000000000001', 'c4000000-0000-0000-0000-000000000001', 'Posto A', 'empresa');
insert into public.projects (id, organization_id, property_id, name) values
  ('e4000000-0000-0000-0000-000000000001', 'b4000000-0000-0000-0000-000000000001', 'd4000000-0000-0000-0000-000000000001', 'Serviço A');
insert into public.inspections (organization_id, project_id, status) values
  ('b4000000-0000-0000-0000-000000000001', 'e4000000-0000-0000-0000-000000000001', 'rascunho');
insert into public.workers (organization_id, full_name, email, employment_type) values
  ('b4000000-0000-0000-0000-000000000001', 'Funcionário A', 'employee.a@test.local', 'clt'),
  ('b4000000-0000-0000-0000-000000000001', 'Funcionário B', 'employee.b@test.local', 'cnpj_mei'),
  ('b4000000-0000-0000-0000-000000000002', 'Funcionário externo', 'employee.b@test.local', 'clt');

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2","email":"central.a@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.clients), 1, '1. central vê clientes da própria empresa');
select is((select count(*)::int from public.properties), 1, '2. central vê postos da própria empresa');
select is((select count(*)::int from public.inspections), 0, '3. central não vê inspeções da ronda');
select is((select count(*)::int from public.workers), 0, '4. central não vê cadastros de RH');
select throws_ok($$insert into public.workers (organization_id, full_name, email, employment_type) values ('b4000000-0000-0000-0000-000000000001', 'Negado', 'negado@test.local', 'clt')$$, '42501', null, '5. central não grava no módulo RH');
select throws_ok($$select public.admin_create_invited_worker('a4000000-0000-0000-0000-000000000008', 'b4000000-0000-0000-0000-000000000001', 'invited.ronda@test.local', 'Convite Negado', 'ronda', null, null, 'clt', null)$$, '42501', null, '26. só serviço administrativo pode criar perfil por convite');
select throws_ok($$update public.profiles set role = 'owner' where id = 'a4000000-0000-0000-0000-000000000002'$$, '42501', null, '38. pessoa da Central não altera seu papel');
select throws_ok($$insert into public.profiles (id, organization_id, email, role) values ('a4000000-0000-0000-0000-000000000008', 'b4000000-0000-0000-0000-000000000001', 'invited.ronda@test.local', 'ronda')$$, '42501', null, '39. pessoa da Central não cria perfil de acesso');
select is((select count(*)::int from public.audit_log), 0, '25. central não acessa auditoria administrativa');
select lives_ok($$select public.create_customer_with_property('b4000000-0000-0000-0000-000000000001', 'Cliente Central', null, null, null, null, 'Imóvel Central', 'empresa', null, null, 'Acesso controlado')$$, '30. central cria cliente e imóvel em uma transação');
select is((select count(*)::int from public.clients), 2, '31. o cadastro integrado criou o cliente esperado');
select lives_ok($$insert into storage.objects (bucket_id, name) values ('project-files', 'b4000000-0000-0000-0000-000000000001/clients/foto.jpg')$$, '32. central armazena foto de cliente na própria empresa');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('project-files', 'b4000000-0000-0000-0000-000000000002/clients/invasao.jpg')$$, '42501', null, '33. central não armazena foto em outra empresa');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('project-files', 'b4000000-0000-0000-0000-000000000001/inspections/invasao.jpg')$$, '42501', null, '40. central não acessa arquivos fora dos cadastros-base');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2","email":"ronda.a@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.inspections), 0, '6. módulo operacional de ronda permanece fora desta etapa');
select is((select count(*)::int from public.clients), 0, '7. ronda não vê cadastros de clientes');
select is((select count(*)::int from public.workers), 0, '8. ronda não vê cadastros de RH');
select lives_ok($$insert into storage.objects (bucket_id, name) values ('project-files', 'b4000000-0000-0000-0000-000000000001/properties/posto.jpg')$$, '34. ronda pode anexar foto ao cadastro-base do posto');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('project-files', 'b4000000-0000-0000-0000-000000000001/clients/cliente.jpg')$$, '42501', null, '35. ronda não acessa arquivos do cadastro de clientes');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('project-files', 'b4000000-0000-0000-0000-000000000001/inspections/invasao.jpg')$$, '42501', null, '41. ronda não acessa arquivos fora dos cadastros-base');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000004","role":"authenticated","aal":"aal2","email":"finance.a@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.clients), 0, '9. financeiro não vê clientes nesta etapa');
select is((select count(*)::int from public.workers), 0, '10. financeiro não vê cadastros de RH');
select is((select count(*)::int from public.organizations), 1, '11. financeiro vê apenas o nome da própria empresa');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000005","role":"authenticated","aal":"aal2","email":"rh.a@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.workers), 2, '12. RH vê a equipe da própria empresa');
select is((select count(*)::int from public.clients), 0, '13. RH não vê cadastros de clientes');
select lives_ok($$insert into public.workers (organization_id, full_name, email, employment_type) values ('b4000000-0000-0000-0000-000000000001', 'Novo CLT', 'novo@test.local', 'clt')$$, '14. RH cadastra funcionário na própria empresa');
select throws_ok($$insert into public.workers (organization_id, full_name, email, employment_type) values ('b4000000-0000-0000-0000-000000000002', 'Externo', 'externo@test.local', 'clt')$$, '42501', null, '15. RH não cadastra em outra empresa');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000006","role":"authenticated","aal":"aal2","email":"employee.a@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.workers), 1, '16. funcionário vê somente o próprio cadastro');
select is((select email from public.workers), 'employee.a@test.local', '17. funcionário não vê colega da mesma empresa');
select is((select count(*)::int from public.clients), 0, '18. funcionário não vê cadastros de clientes');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2","email":"owner.a@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.clients), 2, '19. dono vê os clientes da própria empresa');
select is((select count(*)::int from public.workers), 3, '20. dono vê a equipe da própria empresa');
select is((select count(*)::int from public.inspections), 1, '21. dono vê dados do módulo ronda');
select is((select count(*)::int from public.clients where organization_id = 'b4000000-0000-0000-0000-000000000002'), 0, '22. dono não vê dados de outra empresa');
select lives_ok($$insert into public.clients (organization_id, name) values ('b4000000-0000-0000-0000-000000000001', 'Cliente criado pelo dono')$$, '23. dono cadastra na própria empresa');
select throws_ok($$insert into public.clients (organization_id, name) values ('b4000000-0000-0000-0000-000000000002', 'Tentativa externa')$$, '42501', null, '24. dono não grava em outra empresa');
reset role;

do $$ begin perform set_config('request.jwt.claims', '{"role":"service_role"}', true); end $$;
set local role service_role;
select lives_ok($$select public.admin_create_invited_worker('a4000000-0000-0000-0000-000000000008', 'b4000000-0000-0000-0000-000000000001', 'invited.ronda@test.local', 'Pessoa Convidada', 'ronda', null, null, 'cnpj_mei', null)$$, '27. service_role cria perfil e cadastro de pessoa de forma atômica');
reset role;
select is((select role from public.profiles where id = 'a4000000-0000-0000-0000-000000000008'), 'ronda', '28. convite grava o papel/setor atribuído');
select is((select employment_type from public.workers where email = 'invited.ronda@test.local'), 'cnpj_mei', '29. convite grava vínculo CNPJ/MEI');

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a4000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal1","email":"central.a@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.clients), 0, '26. papel central sem aal2 não lê dados');
select is((select count(*)::int from public.workers), 0, '36. papel central sem aal2 não lê dados de RH');
reset role;

select * from finish();
rollback;
