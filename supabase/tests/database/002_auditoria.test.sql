-- Testes do histórico de auditoria: registro automático, MINIMIZAÇÃO DE DADOS (LGPD),
-- isolamento e imutabilidade. (Claims de JWT SIMULADOS; ver 001 para a ressalva.)
begin;
create extension if not exists pgtap with schema extensions;
select plan(21);

-- ===== Fixtures (como postgres) =====
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'pessoa.a@teste.local'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'b@teste.local');
insert into public.organizations (id, name) values
  ('11111111-1111-1111-1111-111111111111', 'Org A'),
  ('22222222-2222-2222-2222-222222222222', 'Org B');
insert into public.profiles (id, organization_id, email, full_name, role) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111', 'pessoa.a@teste.local', 'Pessoa Sigilosa A', 'owner'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '22222222-2222-2222-2222-222222222222', 'b@teste.local', null, 'owner');
insert into public.clients (id, organization_id, name) values
  ('b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1', '22222222-2222-2222-2222-222222222222', 'Cliente B');
insert into public.clients (id, organization_id, name, document, email, phone, notes) values
  ('a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1', '11111111-1111-1111-1111-111111111111', 'Cliente Sigiloso', '123.456.789-09', 'cliente@sigiloso.test', '+55 41 99999-0000', 'anotação confidencial');
insert into public.properties (id, organization_id, client_id, name, property_type) values
  ('d1d1d1d1-d1d1-d1d1-d1d1-d1d1d1d1d1d1', '11111111-1111-1111-1111-111111111111', 'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1', 'Imóvel Sigiloso', 'condominio');
insert into public.projects (id, organization_id, property_id, name, status) values
  ('e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1e1', '11111111-1111-1111-1111-111111111111', 'd1d1d1d1-d1d1-d1d1-d1d1-d1d1d1d1d1d1', 'Projeto X', 'rascunho');

-- ===== Registro automático =====
do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated","aal":"aal2"}', true); end $$;
set local role authenticated;
select lives_ok($$insert into public.clients (id, organization_id, name) values ('a2a2a2a2-a2a2-a2a2-a2a2-a2a2a2a2a2a2', '11111111-1111-1111-1111-111111111111', 'Cliente A2')$$, '1. A cria cliente');
update public.clients set name = 'Nome Novo Sigiloso' where id = 'a2a2a2a2-a2a2-a2a2-a2a2-a2a2a2a2a2a2';
update public.projects set status = 'em_andamento' where id = 'e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1e1';
reset role;

select is((select count(*)::int from public.audit_log where table_name = 'clients' and record_id = 'a2a2a2a2-a2a2-a2a2-a2a2-a2a2a2a2a2a2' and action = 'insert'), 1, '2. criação foi registrada');
select is((select actor_id from public.audit_log where table_name = 'clients' and record_id = 'a2a2a2a2-a2a2-a2a2-a2a2-a2a2a2a2a2a2' and action = 'insert'), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'::uuid, '3. autor registrado corretamente');
select is((select organization_id from public.audit_log where table_name = 'clients' and record_id = 'a2a2a2a2-a2a2-a2a2-a2a2-a2a2a2a2a2a2' and action = 'insert'), '11111111-1111-1111-1111-111111111111'::uuid, '4. organização registrada corretamente');
select is((select changed_fields from public.audit_log where table_name = 'clients' and action = 'update' and record_id = 'a2a2a2a2-a2a2-a2a2-a2a2-a2a2a2a2a2a2'), array['name'], '5. alteração de dado pessoal registra SÓ o nome da coluna');
select is((select (old_data ->> 'status') || '>' || (new_data ->> 'status') from public.audit_log where table_name = 'projects' and action = 'update'), 'rascunho>em_andamento', '6. alteração de coluna não pessoal registra valor antigo e novo');
select ok(exists (select 1 from public.audit_log where table_name = 'profiles' and action = 'insert' and record_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' and actor_id is null), '7. criação de perfil pelo sistema foi auditada (autor nulo)');

-- ===== Minimização de dados pessoais (LGPD) =====
select is((select count(*)::int from public.audit_log a where to_jsonb(a)::text ~* '(Sigiloso|123\.456\.789|99999-0000|anotação confidencial|pessoa\.a@|Cliente A2)'), 0, '8. nenhum nome, e-mail, telefone, documento ou anotação aparece em NENHUMA coluna do audit_log');
select ok(not exists (select 1 from public.audit_log where table_name = 'clients' and (new_data ? 'name' or new_data ? 'document' or new_data ? 'email' or new_data ? 'phone' or new_data ? 'notes')), '9. new_data de clients não contém colunas pessoais');
select ok(not exists (select 1 from public.audit_log where table_name = 'profiles' and (new_data ? 'email' or new_data ? 'full_name')), '10. new_data de profiles não contém e-mail nem nome');

-- ===== Isolamento e leitura =====
set local role authenticated;
select is((select count(*)::int from public.audit_log where organization_id = '22222222-2222-2222-2222-222222222222'), 0, '11. A não enxerga auditoria da organização B');
select ok((select count(*) from public.audit_log) > 0, '12. A enxerga a auditoria da própria organização');
select throws_ok($$insert into public.audit_log (action) values ('forjado')$$, '42501', null, '13. usuário não grava no audit_log');
select throws_ok($$update public.audit_log set action = 'x'$$, '42501', null, '14. usuário não altera o audit_log');
select throws_ok($$delete from public.audit_log$$, '42501', null, '15. usuário não apaga o audit_log');
reset role;

-- ===== Imutabilidade =====
select throws_ok($$update public.audit_log set action = 'x'$$, 'P0001', null, '16. nem o dono do banco altera o audit_log');
select throws_ok($$delete from public.audit_log$$, 'P0001', null, '17. nem o dono do banco apaga o audit_log');
select throws_ok($$truncate public.audit_log$$, 'P0001', null, '18. TRUNCATE do audit_log bloqueado');
set local role service_role;
select throws_ok($$update public.audit_log set action = 'x'$$, '42501', null, '19. service_role não pode alterar audit_log sem privilégio');
reset role;
select ok(exists (select 1 from pg_trigger where tgrelid = 'public.audit_log'::regclass and tgname = 'audit_log_no_update_delete'), '20. gatilho de imutabilidade existe');
select ok(exists (select 1 from pg_trigger where tgrelid = 'public.audit_log'::regclass and tgname = 'audit_log_no_truncate'), '21. gatilho anti-TRUNCATE existe');

select * from finish();
rollback;
