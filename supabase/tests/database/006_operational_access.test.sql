-- Serviços por cliente, escopo de posto, extras e ponto sob RLS + aal2.
begin;
create extension if not exists pgtap with schema extensions;
select plan(46);

insert into auth.users (id, email) values
  ('a5000000-0000-0000-0000-000000000001', 'owner.ops@test.local'),
  ('a5000000-0000-0000-0000-000000000002', 'central.ops@test.local'),
  ('a5000000-0000-0000-0000-000000000003', 'ronda.ops@test.local'),
  ('a5000000-0000-0000-0000-000000000004', 'finance.ops@test.local'),
  ('a5000000-0000-0000-0000-000000000005', 'rh.ops@test.local'),
  ('a5000000-0000-0000-0000-000000000006', 'employee.ops@test.local'),
  ('a5000000-0000-0000-0000-000000000007', 'employee.other@test.local'),
  ('a5000000-0000-0000-0000-000000000008', 'owner.other@test.local');
insert into public.organizations (id, name) values
  ('b5000000-0000-0000-0000-000000000001', 'Operação A'),
  ('b5000000-0000-0000-0000-000000000002', 'Operação B');
insert into public.profiles (id, organization_id, email, role) values
  ('a5000000-0000-0000-0000-000000000001', 'b5000000-0000-0000-0000-000000000001', 'owner.ops@test.local', 'owner'),
  ('a5000000-0000-0000-0000-000000000002', 'b5000000-0000-0000-0000-000000000001', 'central.ops@test.local', 'central'),
  ('a5000000-0000-0000-0000-000000000003', 'b5000000-0000-0000-0000-000000000001', 'ronda.ops@test.local', 'ronda'),
  ('a5000000-0000-0000-0000-000000000004', 'b5000000-0000-0000-0000-000000000001', 'finance.ops@test.local', 'financeiro'),
  ('a5000000-0000-0000-0000-000000000005', 'b5000000-0000-0000-0000-000000000001', 'rh.ops@test.local', 'rh'),
  ('a5000000-0000-0000-0000-000000000006', 'b5000000-0000-0000-0000-000000000001', 'employee.ops@test.local', 'funcionario'),
  ('a5000000-0000-0000-0000-000000000007', 'b5000000-0000-0000-0000-000000000001', 'employee.other@test.local', 'funcionario'),
  ('a5000000-0000-0000-0000-000000000008', 'b5000000-0000-0000-0000-000000000002', 'owner.other@test.local', 'owner');
insert into public.clients (id, organization_id, name, services) values
  ('c5000000-0000-0000-0000-000000000001', 'b5000000-0000-0000-0000-000000000001', 'Cliente ronda', array['ronda']),
  ('c5000000-0000-0000-0000-000000000002', 'b5000000-0000-0000-0000-000000000001', 'Cliente fixo', array['posto_fixo']),
  ('c5000000-0000-0000-0000-000000000003', 'b5000000-0000-0000-0000-000000000001', 'Cliente extra', array['evento_extra']),
  ('c5000000-0000-0000-0000-000000000004', 'b5000000-0000-0000-0000-000000000002', 'Cliente externo', array['ronda']);
insert into public.properties (id, organization_id, client_id, name, property_type) values
  ('d5000000-0000-0000-0000-000000000001', 'b5000000-0000-0000-0000-000000000001', 'c5000000-0000-0000-0000-000000000001', 'Posto ronda', 'empresa'),
  ('d5000000-0000-0000-0000-000000000002', 'b5000000-0000-0000-0000-000000000001', 'c5000000-0000-0000-0000-000000000002', 'Posto fixo', 'empresa'),
  ('d5000000-0000-0000-0000-000000000003', 'b5000000-0000-0000-0000-000000000001', 'c5000000-0000-0000-0000-000000000003', 'Posto extra', 'empresa'),
  ('d5000000-0000-0000-0000-000000000004', 'b5000000-0000-0000-0000-000000000002', 'c5000000-0000-0000-0000-000000000004', 'Posto externo', 'empresa');
insert into public.workers (id, organization_id, full_name, email, employment_type) values
  ('f5000000-0000-0000-0000-000000000001', 'b5000000-0000-0000-0000-000000000001', 'Vigilante A', 'employee.ops@test.local', 'clt'),
  ('f5000000-0000-0000-0000-000000000002', 'b5000000-0000-0000-0000-000000000001', 'Vigilante B', 'employee.other@test.local', 'clt'),
  ('f5000000-0000-0000-0000-000000000003', 'b5000000-0000-0000-0000-000000000002', 'Vigilante externo', 'employee.other@test.local', 'clt'),
  ('f5000000-0000-0000-0000-000000000004', 'b5000000-0000-0000-0000-000000000001', 'Dono fora do ponto', 'owner.ops@test.local', 'clt');
insert into public.property_workers (organization_id, property_id, worker_id) values
  ('b5000000-0000-0000-0000-000000000001', 'd5000000-0000-0000-0000-000000000002', 'f5000000-0000-0000-0000-000000000001'),
  ('b5000000-0000-0000-0000-000000000001', 'd5000000-0000-0000-0000-000000000001', 'f5000000-0000-0000-0000-000000000002');
insert into public.post_occurrences (organization_id, property_id, created_by, title, details)
values ('b5000000-0000-0000-0000-000000000001', 'd5000000-0000-0000-0000-000000000002', 'a5000000-0000-0000-0000-000000000001', 'Alerta posto fixo', 'Registro de teste');
insert into storage.objects (bucket_id, name, owner_id) values
  ('attendance-proof', 'b5000000-0000-0000-0000-000000000001/attendance/f5000000-0000-0000-0000-000000000001/entrada.png', 'a5000000-0000-0000-0000-000000000006'),
  ('attendance-proof', 'b5000000-0000-0000-0000-000000000001/attendance/f5000000-0000-0000-0000-000000000001/saida.png', 'a5000000-0000-0000-0000-000000000006');

select throws_ok(
  $$insert into public.clients (organization_id, name, services) values ('b5000000-0000-0000-0000-000000000001', 'Serviço inválido', array['drone'])$$,
  '23514', null, '1. serviço fora da lista é recusado'
);

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2","email":"central.ops@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.clients), 3, '2. central vê todos os clientes da própria empresa');
select is((select count(*)::int from public.clients where organization_id = 'b5000000-0000-0000-0000-000000000002'), 0, '3. central não vê outra empresa');
select is((select count(*)::int from public.properties), 3, '4. central vê os postos da própria empresa');
select throws_ok($$insert into public.property_workers (organization_id, property_id, worker_id) values ('b5000000-0000-0000-0000-000000000001', 'd5000000-0000-0000-0000-000000000001', 'f5000000-0000-0000-0000-000000000002')$$, '42501', null, '5. central não altera escala de funcionários');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2","email":"ronda.ops@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.clients), 1, '6. ronda vê clientes marcados somente com ronda');
select is((select name from public.clients), 'Cliente ronda', '7. a linha da ronda corresponde ao serviço autorizado');
select is((select count(*)::int from public.properties), 1, '8. ronda vê somente postos de clientes com serviço ronda');
select is((select count(*)::int from public.service_extras), 0, '9. ronda não vê a agenda privada de equipe');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000004","role":"authenticated","aal":"aal2","email":"finance.ops@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.clients), 0, '10. financeiro não vê clientes');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000005","role":"authenticated","aal":"aal2","email":"rh.ops@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.clients), 0, '11. RH não vê clientes');
select is((select count(*)::int from public.attendance_entries), 0, '12. RH só vê ponto após existir registro');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000006","role":"authenticated","aal":"aal2","email":"employee.ops@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.properties), 1, '13. funcionário vê somente o posto vinculado');
select is((select name from public.properties), 'Posto fixo', '14. funcionário não vê posto não vinculado');
select is((select count(*)::int from public.clients), 1, '15. funcionário vê o cliente do próprio posto');
select is((select name from public.clients), 'Cliente fixo', '16. funcionário não vê clientes de outros postos');
select is((select count(*)::int from public.post_occurrences), 1, '17. funcionário vê ocorrências do seu posto');
select lives_ok(
  $$insert into public.post_occurrences (organization_id, property_id, created_by, title, details) values ('b5000000-0000-0000-0000-000000000001', 'd5000000-0000-0000-0000-000000000002', 'a5000000-0000-0000-0000-000000000006', 'Alerta funcionário', 'Observação de teste')$$,
  '18. funcionário registra alerta apenas no posto vinculado'
);
select throws_ok(
  $$insert into public.post_occurrences (organization_id, property_id, created_by, title, details) values ('b5000000-0000-0000-0000-000000000001', 'd5000000-0000-0000-0000-000000000001', 'a5000000-0000-0000-0000-000000000006', 'Alerta externo', 'Posto não vinculado')$$,
  '42501', null, '19. funcionário não registra alerta em posto alheio'
);
select lives_ok(
  $$select public.punch_worker('b5000000-0000-0000-0000-000000000001/attendance/f5000000-0000-0000-0000-000000000001/entrada.png', -23.55, -46.63)$$,
  '20. funcionário registra entrada com foto e localização'
);
select is((select count(*)::int from public.attendance_entries), 1, '21. entrada criou um registro de ponto');
select is((select clock_in_latitude from public.attendance_entries), -23.55::double precision, '22. localização da entrada foi guardada');
select lives_ok(
  $$select public.punch_worker('b5000000-0000-0000-0000-000000000001/attendance/f5000000-0000-0000-0000-000000000001/saida.png', null, null)$$,
  '23. funcionário registra saída com selfie e sem localização disponível'
);
select is((select count(*)::int from public.attendance_entries where clock_out_at is not null), 1, '24. saída concluiu o mesmo registro');
select is((select count(*)::int from storage.objects where bucket_id = 'attendance-proof'), 2, '25. funcionário lê somente as próprias fotos de ponto');
select throws_ok(
  $$select public.punch_worker('b5000000-0000-0000-0000-000000000001/attendance/f5000000-0000-0000-0000-000000000002/falsa.png', null, null)$$,
  '22023', 'Comprovante inválido', '26. comprovante fora da pasta do funcionário é recusado'
);
select throws_ok(
  $$insert into public.attendance_entries (organization_id, worker_id, clock_in_photo_path) values ('b5000000-0000-0000-0000-000000000001', 'f5000000-0000-0000-0000-000000000001', 'b5000000-0000-0000-0000-000000000001/attendance/f5000000-0000-0000-0000-000000000001/falsa.png')$$,
  '42501', null, '36. funcionário só registra ponto pelo fluxo validado'
);
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000007","role":"authenticated","aal":"aal2","email":"employee.other@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.properties), 1, '27. outro funcionário vê apenas seu próprio posto');
select is((select name from public.properties), 'Posto ronda', '28. isolamento entre funcionários do mesmo cliente/organização');
select is((select count(*)::int from public.attendance_entries), 0, '29. funcionário não vê o ponto do colega');
select is((select count(*)::int from storage.objects where bucket_id = 'attendance-proof'), 0, '30. funcionário não vê a selfie do colega');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2","email":"owner.ops@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.clients), 3, '31. dono vê todos os serviços da própria empresa');
select is((select count(*)::int from public.workers), 3, '32. dono vê todos os funcionários da própria empresa');
select lives_ok(
  $$select public.schedule_service_extra('c5000000-0000-0000-0000-000000000003', 'd5000000-0000-0000-0000-000000000003', current_date + 1, '18:00', '22:00', null, array['f5000000-0000-0000-0000-000000000001']::uuid[])$$,
  '33. dono agenda extra e escala funcionário na mesma transação'
);
select is((select count(*)::int from public.worker_notifications), 1, '34. escala gera notificação interna');
select is((select count(*)::int from public.service_extras where status = 'agendado'), 1, '35. agenda do dono exibe o próximo extra');
select is((select count(*)::int from public.attendance_entries), 1, '40. dono consulta registros de ponto da empresa');
select is((select count(*)::int from storage.objects where bucket_id = 'attendance-proof'), 2, '41. dono pode ver comprovantes privados de ponto');
select throws_ok(
  $$select public.punch_worker('b5000000-0000-0000-0000-000000000001/attendance/f5000000-0000-0000-0000-000000000004/falsa.png', null, null)$$,
  '42501', 'Somente funcionário ativo pode bater ponto', '46. papel de dono não pode usar o ponto de funcionário'
);
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000006","role":"authenticated","aal":"aal2","email":"employee.ops@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.service_extras), 1, '37. funcionário escalado vê o evento/extra');
select is((select count(*)::int from public.worker_notifications where read_at is null), 1, '38. funcionário recebe notificação interna da escala');
select is((select count(*)::int from public.extra_assignments), 1, '39. funcionário vê somente sua própria escala');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000005","role":"authenticated","aal":"aal2","email":"rh.ops@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.attendance_entries), 1, '42. RH consulta registros de ponto da empresa');
select is((select count(*)::int from storage.objects where bucket_id = 'attendance-proof'), 2, '43. RH pode ver comprovantes privados de ponto');
reset role;

do $$ begin perform set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000006","role":"authenticated","aal":"aal1","email":"employee.ops@test.local"}', true); end $$;
set local role authenticated;
select is((select count(*)::int from public.properties), 0, '44. aal1 não libera postos nem no papel funcionário');
select is((select count(*)::int from public.attendance_entries), 0, '45. aal1 não libera registros de ponto');
reset role;

select * from finish();
rollback;
