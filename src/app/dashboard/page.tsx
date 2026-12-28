import { redirect } from "next/navigation";
import { canEnterDashboard } from "@/lib/auth-flow";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import LogoutButton from "./logout-button";

export const dynamic = "force-dynamic";

export default async function Dashboard() {
  const supabase = await createSupabaseServerClient();
  const { data: userData, error: userError } = await supabase.auth.getUser();
  if (userError || !userData.user) redirect("/");

  const { data: assurance, error: assuranceError } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  if (assuranceError || !canEnterDashboard(userData.user.id, assurance.currentLevel)) redirect("/");

  const { data: profile, error: profileError } = await supabase
    .from("profiles")
    .select("full_name,email,organizations(name)")
    .eq("id", userData.user.id)
    .maybeSingle();

  if (profileError || !profile) {
    return (
      <main className="dashboard-shell">
        <section className="dashboard-card">
          <p className="eyebrow">LV INTELLIGENCE</p>
          <h1>Não foi possível carregar seu perfil</h1>
          <p className="muted">Sua sessão está autenticada, mas o perfil ativo não foi encontrado.</p>
          <LogoutButton />
        </section>
      </main>
    );
  }

  const organization = Array.isArray(profile.organizations) ? profile.organizations[0] : profile.organizations;
  return (
    <main className="dashboard-shell min-h-screen">
      <section className="dashboard-card">
        <div className="dashboard-heading">
          <div>
            <p className="eyebrow">LV INTELLIGENCE · ÁREA PRIVADA</p>
            <h1>Bem-vindo{profile.full_name ? `, ${profile.full_name}` : ""}</h1>
          </div>
          <LogoutButton />
        </div>
        <dl className="profile-details">
          <div><dt>Usuário</dt><dd>{profile.full_name || profile.email}</dd></div>
          <div><dt>Organização</dt><dd>{organization?.name || "Organização não disponível"}</dd></div>
          <div><dt>Autenticação</dt><dd>Dois fatores confirmados</dd></div>
        </dl>
        <p className="muted">Esta é sua área inicial privada. Os módulos serão adicionados em etapas futuras.</p>
      </section>
    </main>
  );
}
