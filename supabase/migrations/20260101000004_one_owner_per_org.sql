-- LV Intelligence — 0004: um único administrador ativo por organização (fase atual)
-- Defesa em profundidade contra provisionamentos concorrentes ou repetidos.
-- Migração ADITIVA (somente cria índice). Quando houver mais usuários por organização,
-- uma nova migração poderá substituir esta regra; nenhum dado é apagado.
create unique index profiles_one_active_owner_per_org
  on public.profiles (organization_id)
  where role = 'owner' and is_active and deleted_at is null;
