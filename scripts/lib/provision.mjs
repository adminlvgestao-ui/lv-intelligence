// Lógica do provisionamento do primeiro administrador (separada do CLI para ser testável).
// ORDEM SEGURA: todas as verificações que podem RECUSAR o provisionamento acontecem ANTES de
// qualquer efeito colateral (convite por e-mail, criação de conta). Se algo falhar depois de a
// conta ter sido criada NESTA execução, a conta recém-criada (sem nenhum dado) é desfeita.

export class ProvisionError extends Error {}

async function findUserByEmail(admin, email) {
  for (let page = 1; page <= 50; page++) {
    const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 200 });
    if (error) throw new ProvisionError(`Falha ao listar usuários: ${error.message}`);
    const hit = data.users.find((u) => (u.email || "").toLowerCase() === email);
    if (hit) return hit;
    if (data.users.length < 200) return null;
  }
  return null;
}

export async function provision({ admin, email, orgName = "LV Intelligence", siteUrl = "http://localhost:3000", log = () => {} }) {
  // ---- 1) Verificações prévias (sem efeitos colaterais) ----
  const { data: orgs, error: orgErr } = await admin.from("organizations").select("id").is("deleted_at", null).limit(2);
  if (orgErr) throw new ProvisionError(`Falha ao consultar organizações: ${orgErr.message}`);
  if (orgs.length > 1) throw new ProvisionError("Há mais de uma organização; provisionamento interrompido por segurança.");

  const { data: owners, error: ownErr } = await admin.from("profiles").select("id,email").eq("role", "owner").is("deleted_at", null);
  if (ownErr) throw new ProvisionError(`Falha ao consultar administradores: ${ownErr.message}`);
  if (owners.some((o) => (o.email || "").toLowerCase() !== email)) {
    throw new ProvisionError("Já existe outro administrador. Nenhum convite foi enviado e nada foi alterado.");
  }

  let user = await findUserByEmail(admin, email);
  if (owners.length > 0 && !user) {
    throw new ProvisionError("Perfil de administrador existe sem conta de autenticação correspondente. Verificação manual necessária.");
  }
  if (owners.length > 0 && user && owners[0].id !== user.id) {
    throw new ProvisionError("O e-mail informado pertence a outra conta. Nada foi alterado.");
  }

  // ---- 2) Efeitos colaterais ----
  let createdUserId = null;
  try {
    if (!user) {
      const { data, error } = await admin.auth.admin.inviteUserByEmail(email, {
        redirectTo: `${siteUrl}/auth/callback?next=/reset-password`,
      });
      if (error) throw new ProvisionError(`Falha ao enviar o convite: ${error.message}`);
      user = data.user;
      createdUserId = user.id;
      log("Convite enviado por e-mail. O administrador definirá a própria senha pelo link recebido.");
    } else if (owners.length === 0) {
      log("Conta já existe (convite anterior pendente ou concluído); nenhum novo convite foi enviado.");
    }

    let orgId = orgs[0]?.id;
    if (!orgId) {
      const { data, error } = await admin.from("organizations").insert({ name: orgName }).select("id").single();
      if (error) throw new ProvisionError(`Falha ao criar a organização: ${error.message}`);
      orgId = data.id;
    }

    if (owners.length === 0) {
      const { error } = await admin.from("profiles").insert({ id: user.id, organization_id: orgId, email, role: "owner", is_active: true });
      if (error) throw new ProvisionError(`Falha ao criar o perfil: ${error.message}`);
    }

    const { data: check, error: chkErr } = await admin.from("profiles").select("id,role,is_active,organization_id").eq("id", user.id).single();
    if (chkErr || !check || check.role !== "owner" || !check.is_active || check.organization_id !== orgId) {
      throw new ProvisionError("Verificação final falhou: perfil do administrador inconsistente.");
    }
    return { userId: user.id, organizationId: orgId, invited: createdUserId !== null };
  } catch (err) {
    if (createdUserId) {
      // Desfaz SOMENTE a conta criada nesta execução (ainda sem perfil nem dados).
      const { error } = await admin.auth.admin.deleteUser(createdUserId);
      log(error ? `AVISO: não foi possível desfazer a conta convidada (${error.message}). Remova-a no painel.` : "Conta convidada nesta execução foi desfeita.");
    }
    throw err;
  }
}
