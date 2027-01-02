import { NextResponse } from "next/server";
import { z } from "zod";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import { createSupabaseServerClient } from "@/lib/supabase/server";

const inviteSchema = z.object({
  email: z.string().trim().email().max(254),
  fullName: z.string().trim().min(1).max(160),
  role: z.enum(["central", "ronda", "financeiro", "rh", "funcionario"]),
  phone: z.string().trim().max(40).optional().default(""),
  taxId: z.string().trim().max(32).optional().default(""),
  employmentType: z.enum(["clt", "cnpj_mei"]),
  jobTitle: z.string().trim().max(100).optional().default(""),
});

export async function POST(request: Request) {
  let payload: unknown;
  try {
    payload = await request.json();
  } catch {
    return NextResponse.json({ error: "Dados inválidos." }, { status: 400 });
  }

  const input = inviteSchema.safeParse(payload);
  if (!input.success) return NextResponse.json({ error: "Confira os dados do convite." }, { status: 400 });

  const sessionClient = await createSupabaseServerClient();
  const { data: userData, error: userError } = await sessionClient.auth.getUser();
  if (userError || !userData.user) return NextResponse.json({ error: "Sessão inválida." }, { status: 401 });

  const { data: assurance, error: assuranceError } = await sessionClient.auth.mfa.getAuthenticatorAssuranceLevel();
  if (assuranceError || assurance.currentLevel !== "aal2") {
    return NextResponse.json({ error: "Confirme a autenticação de dois fatores." }, { status: 403 });
  }

  const { data: profile, error: profileError } = await sessionClient
    .from("profiles")
    .select("organization_id,role,is_active,deleted_at")
    .eq("id", userData.user.id)
    .maybeSingle();
  if (profileError || !profile || profile.role !== "owner" || !profile.is_active || profile.deleted_at) {
    return NextResponse.json({ error: "Somente o dono ativo pode convidar pessoas." }, { status: 403 });
  }

  let admin;
  try {
    admin = createSupabaseAdminClient();
  } catch {
    return NextResponse.json({ error: "Convites administrativos ainda não estão configurados no servidor." }, { status: 503 });
  }

  const siteUrl = process.env.NEXT_PUBLIC_SITE_URL || "https://lv-intelligence.vercel.app";
  const email = input.data.email.toLowerCase();
  for (let page = 1; page <= 50; page++) {
    const { data: users, error: usersError } = await admin.auth.admin.listUsers({ page, perPage: 200 });
    if (usersError) {
      return NextResponse.json({ error: "Não foi possível verificar o endereço para convite." }, { status: 503 });
    }
    if (users.users.some((user) => user.email?.toLowerCase() === email)) {
      return NextResponse.json(
        { error: "Esse endereço já tem uma conta ou convite. Peça ao administrador para revisar o acesso existente." },
        { status: 409 },
      );
    }
    if (users.users.length < 200) break;
  }

  const { data: invitation, error: invitationError } = await admin.auth.admin.inviteUserByEmail(email, {
    redirectTo: `${siteUrl}/auth/callback?next=/reset-password`,
    data: { full_name: input.data.fullName },
  });
  if (invitationError || !invitation.user) {
    return NextResponse.json({ error: "Não foi possível enviar o convite. Confira o endereço e tente novamente." }, { status: 400 });
  }

  const { error: profileInsertError } = await admin.rpc("admin_create_invited_worker", {
    p_user_id: invitation.user.id,
    p_organization_id: profile.organization_id,
    p_email: email,
    p_full_name: input.data.fullName,
    p_role: input.data.role,
    p_phone: input.data.phone || null,
    p_tax_id: input.data.taxId || null,
    p_employment_type: input.data.employmentType,
    p_job_title: input.data.jobTitle || null,
  });
  if (profileInsertError) {
    const { error: cleanupError } = await admin.auth.admin.deleteUser(invitation.user.id);
    if (cleanupError) {
      return NextResponse.json({ error: "O convite foi criado, mas o cadastro não foi concluído. Solicite revisão ao administrador." }, { status: 500 });
    }
    return NextResponse.json({ error: "Não foi possível concluir o cadastro. Nenhum convite permaneceu ativo." }, { status: 400 });
  }

  return NextResponse.json({ message: "Convite enviado. A pessoa definirá a senha e ativará o TOTP no primeiro acesso." }, { status: 201 });
}
