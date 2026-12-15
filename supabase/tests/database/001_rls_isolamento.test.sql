-- Testes de isolamento de dados, permissões e preservação de dados.
-- ATENÇÃO: aqui o 2FA é SIMULADO — o claim "aal" do JWT é injetado manualmente (set_config).
-- Isto prova que as políticas RLS exigem aal2; NÃO prova o fluxo real de MFA do Supabase.
-- O fluxo real (login, cadastro do TOTP, verificação, token aal2 emitido pelo GoTrue) é
-- testado em scripts/test-mfa-real.mjs.
begin;
create extension if not exists pgtap with schema extensions;
select plan(27);

-- ===== Fixtures (como postgres) =====
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'a@teste.local'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'b@teste.local'),
  ('cccccccc-cccc-cccc-cccc-cccccccccccc', 'inativo@teste.local'),
  ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee', 'segundo-admin@teste.local');
insert into public.organizations (id, name) values
  ('11111111-1111-1111-1111-111111111111', 'Org A'),
  ('22222222-2222-2222-2222-222222222222', 'Org B');
insert into public.profiles (id, organization_id, email, role, is_active) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111', 'a@teste.local', 'owner', true),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '22222222-2222-2222-2222-222222222222', 'b@teste.local', 'owner', true),
  ('cccccccc-cccc-cccc-cccc-cccccccccccc', '11111111-1111-1111-1111-111111111111', 'inativo@teste.local', 'owner', false);
insert into public.clients (id, organization_id, name) values
  ('a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1', '11111111-1111-1111-1111-111111111111', 'Cliente A'),
  ('b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1', '22222222-2222-2222-2222-222222222222', 'Cliente B');

-- ===== Visitante anônimo =====
set local role anon;
select throws_ok($$select * from public.clients$$, '42501', null, '1. anon não lê clients');
select throws_ok($$select * from public.audit_log$$, '42501', null, '2. anon não lê audit_log');
select throws_ok($$select * from public.profiles$$, '42501', null, '3. anon não lê profiles');
reset role;

-- ===== Usuário A com 2FA (aal2) — claim SIMULADO =====
do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated","aal":"aal2"}', true); end $$;
set local role authenticated;

select is((select count(*)::int from public.clients), 1, '4. A vê apenas 1 cliente (o da sua organização)');
select is((select name from public.clients), 'Cliente A', '5. o cliente visível é o de A');
select is((select count(*)::int from public.organizations), 1, '6. A vê apenas a própria organização');
select is((select count(*)::int from public.profiles where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'), 0, '7. A não vê o perfil de B');
select lives_ok($$insert into public.clients (id, organization_id, name) values ('a2a2a2a2-a2a2-a2a2-a2a2-a2a2a2a2a2a2', '11111111-1111-1111-1111-111111111111', 'Cliente A2')$$, '8. A cria cliente na própria organização');
select is((public.dashboard_summary() ->> 'clients')::int, 2, '9. dashboard_summary conta só a organização de A');
select throws_ok($$insert into public.clients (organization_id, name) values ('22222222-2222-2222-2222-222222222222', 'Invasor')$$, '42501', null, '10. A não cria cliente na organização de B');
select lives_ok($$update public.clients set name = 'Hackeado' where id = 'b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1'$$, '11. update no cliente de B não gera erro (afeta 0 linhas; verificado adiante)');
select throws_ok($$update public.clients set organization_id = '22222222-2222-2222-2222-222222222222' where id = 'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1'$$, '42501', null, '12. A não move cliente para outra organização');
select throws_ok($$delete from public.clients where id = 'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1'$$, '42501', null, '13. usuário não tem permissão de DELETE');
select throws_ok($$update public.profiles set role = 'owner' where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'$$, '42501', null, '14. usuário não altera o próprio papel');
select lives_ok($$update public.profiles set full_name = 'Nome A' where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'$$, '15. usuário altera o próprio nome');
select throws_ok($$insert into public.profiles (id, organization_id, email) values ('dddddddd-dddd-dddd-dddd-dddddddddddd', '11111111-1111-1111-1111-111111111111', 'x@teste.local')$$, '42501', null, '16. usuário não cria perfis');
reset role;

-- ===== Usuário A SEM 2FA (aal1) — claim SIMULADO =====
do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated","aal":"aal1"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.clients), 0, '17. [JWT SIMULADO] token aal1 (sem 2FA): o banco não entrega nenhum dado');
reset role;

-- ===== Usuário inativo =====
do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"cccccccc-cccc-cccc-cccc-cccccccccccc","role":"authenticated","aal":"aal2"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.clients), 0, '18. usuário inativo não enxerga dados');
reset role;

-- ===== Verificações como postgres =====
select is((select name from public.clients where id = 'b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1'), 'Cliente B', '19. cliente de B permaneceu intacto');
select throws_ok($$delete from public.clients where id = 'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1'$$, 'P0001', null, '20. exclusão física bloqueada até para o dono do banco');
select throws_ok($$truncate public.audit_log$$, 'P0001', null, '21. TRUNCATE bloqueado');
select throws_ok($$insert into public.properties (organization_id, client_id, name, property_type) values ('11111111-1111-1111-1111-111111111111', 'b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1', 'Imóvel cruzado', 'condominio')$$, '23503', null, '22. FK composta impede ligar registro de uma organização a pai de outra');
select lives_ok($$insert into public.properties (organization_id, client_id, name, property_type) values ('11111111-1111-1111-1111-111111111111', 'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1', 'Imóvel A', 'condominio')$$, '23. controle: empreendimento válido é aceito');
select is((select count(*)::int from pg_tables where schemaname = 'public' and not rowsecurity), 0, '24. todas as tabelas de public têm RLS ativado');
select is((select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace cross join lateral aclexplode(c.relacl) a join pg_roles r on r.oid = a.grantee where n.nspname = 'public' and c.relkind = 'r' and r.rolname = 'anon'), 0, '25. anon não tem nenhum privilégio em tabelas de public');
select is(has_function_privilege('anon', 'public.dashboard_summary()', 'execute'), false, '26. anon não executa dashboard_summary');
select throws_ok($$insert into public.profiles (id, organization_id, email, role) values ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee', '11111111-1111-1111-1111-111111111111', 'segundo-admin@teste.local', 'owner')$$, '23505', null, '27. índice único: só um administrador ativo por organização');

select * from finish();
rollback;
